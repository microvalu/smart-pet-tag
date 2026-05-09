#include <Arduino.h>
#include <string.h>
#include "rtc.h"
#include "config.h"
#include "globals.h"
#include "storage.h"
#include "imu.h"
#include "power.h"
#include "debug.h"

/* Monotonic unix: s_sync_unix_sec + (elapsed_ms × WALL_TIME_SPEEDUP) / 1000 */
static uint32_t s_sync_unix_sec = 0;

/* Set true atomically with s_sync_unix_sec inside rtc_record_sync_point()
 * (NOT rtc_set_time() — that path leaves s_sync_unix_sec stale, which
 * would make the bucket-writer guard pass while reading wrong wall time);
 * cleared by rtc_reset_for_factory_reset(). Hour-bucket writing
 * (rtc_check_and_write_hours) is gated on this so pre-sync activity goes
 * to the back-fill ring instead of being stamped 1970-01-01. The
 * rtc.year < 2020 check below is the legacy implicit guard for the same
 * condition; this flag makes the intent explicit. See issue #50. */
static bool s_time_synced = false;

/* Pre-sync hour-snapshot ring. While the tag is running unsynced (no phone
 * has set wall time yet), we capture a HourRecord at every elapsed hour
 * boundary into this buffer with placeholder year/month/day/hour fields.
 * On the first time-sync we fix up the timestamps from the freshly known
 * sync unix time and persist to /hours.bin. Cap at PRE_SYNC_BUFFER_HOURS
 * so a worst-case unsynced wear of >24 h doesn't blow RAM; newer entries
 * past the cap are dropped (older are kept since they're already
 * timestamped relative to `now`). See issue #50. */
#define PRE_SYNC_BUFFER_HOURS 24
static HourRecord s_pre_sync_buf[PRE_SYNC_BUFFER_HOURS];
static uint8_t s_pre_sync_count = 0;
/* millis() at the most recent buffered hour boundary (or at first tick if
 * no hours have crossed yet). 0 = uninitialized. */
static uint32_t s_pre_sync_last_ms = 0;

/* Forward declaration: rtc_record_sync_point() (defined early) calls
 * backfill_pre_sync_records (defined later) on the unsynced→synced edge. */
static void backfill_pre_sync_records(void);

/* ── Max hours to backfill per wake (avoid long blocks) ────────────── */
#define BACKFILL_MAX_HOURS 24

/* ── Calendar ────────────────────────────────────────────────────── */

static bool is_leap_year(uint16_t y) {
    return (y % 4 == 0 && y % 100 != 0) || (y % 400 == 0);
}

static uint8_t days_in_month(uint16_t y, uint8_t m) {
    static const uint8_t lut[] = {
        0, 31, 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31
    };
    if (m == 2) return is_leap_year(y) ? 29 : 28;
    return (m >= 1 && m <= 12) ? lut[m] : 31;
}

/* ── Unix timestamp (seconds since 1970-01-01 00:00 UTC) ───────────── */

static uint32_t rtc_to_unix_seconds(const RtcTime *t) {
    uint32_t days = 0;
    for (uint16_t y = 1970; y < t->year; y++) {
        days += is_leap_year(y) ? 366 : 365;
    }
    for (uint8_t m = 1; m < t->month; m++) {
        days += days_in_month(t->year, m);
    }
    days += (uint32_t)(t->day - 1);
    return days * 86400UL
           + (uint32_t)t->hour * 3600UL
           + (uint32_t)t->minute * 60UL
           + (uint32_t)t->second;
}

static void unix_seconds_to_rtc(uint32_t unix_sec, RtcTime *out) {
    uint32_t days = unix_sec / 86400UL;
    uint32_t rem = unix_sec % 86400UL;
    out->hour = (uint8_t)(rem / 3600UL);
    rem %= 3600UL;
    out->minute = (uint8_t)(rem / 60UL);
    out->second = (uint8_t)(rem % 60UL);

    uint16_t y = 1970;
    while (days >= (uint32_t)(is_leap_year(y) ? 366 : 365)) {
        days -= is_leap_year(y) ? 366 : 365;
        y++;
    }
    out->year = y;

    uint8_t m = 1;
    while (m <= 12 && days >= (uint32_t)days_in_month(y, m)) {
        days -= days_in_month(y, m);
        m++;
    }
    out->month = m;
    out->day = (uint8_t)(days + 1);
}

static uint32_t rtc_wall_unix_now(void) {
    if (rtc.year < 2020) return 0;
    uint32_t elapsed_ms = (uint32_t)(millis() - millisAtSync);
#if WALL_TIME_SPEEDUP == 1
    return s_sync_unix_sec + elapsed_ms / 1000UL;
#else
    uint64_t add = ((uint64_t)elapsed_ms * (uint64_t)WALL_TIME_SPEEDUP) / 1000ULL;
    uint64_t sum = (uint64_t)s_sync_unix_sec + add;
    if (sum > UINT32_MAX) return UINT32_MAX;
    return (uint32_t)sum;
#endif
}

uint32_t rtc_wall_unix_seconds(void) {
    return rtc_wall_unix_now();
}

void rtc_record_sync_point(void) {
    if (rtc.year < 2020) return;
    bool was_unsynced = !s_time_synced;
    millisAtSync = millis();
    s_sync_unix_sec = rtc_to_unix_seconds(&rtc);
    s_time_synced = true;
    /* Back-fill any pre-sync hour snapshots — must run AFTER s_sync_unix_sec
     * is populated. No-op when the buffer is empty (typical post-reboot
     * /last_sync.bin restore path). */
    if (was_unsynced) {
        backfill_pre_sync_records();
    }
}

static void advance_clock_hour(void) {
    rtc.hour++;
    if (rtc.hour >= HOURS_PER_DAY) {
        rtc.hour = 0;
        rtc.day++;
        if (rtc.day > days_in_month(rtc.year, rtc.month)) {
            rtc.day = 1;
            rtc.month++;
            if (rtc.month > MONTHS_PER_YEAR) {
                rtc.month = 1;
                rtc.year++;
            }
        }
    }
}

/* ── Pack helper (v4: MLP — active/rest/total + on-device index) ────
 *
 * ActivityState holds ms_active/ms_rest/ms_total: each IMU sample adds
 * wall-time ms = 1000/effective_hz (see imu_read_and_classify). Sums track
 * real elapsed time across normal vs cycle (low-power) modes.
 *
 * Export seconds as measured wall time: ms_cat / 1000 (truncated), no
 * scaling to fill a nominal hour or bucket. activity_index is the
 * canonical formula round(active_sec * 100 / total_sec), clamped 0..100.
 */

static uint8_t compute_activity_index(uint16_t active_sec, uint16_t total_sec) {
    if (total_sec == 0u) return 0u;
    uint32_t idx = ((uint32_t)active_sec * 100u + total_sec / 2u) / (uint32_t)total_sec;
    if (idx > 100u) idx = 100u;
    return (uint8_t)idx;
}

static void pack_hour_record_for_hour(HourRecord *rec,
                                      uint16_t year, uint8_t month, uint8_t day,
                                      uint8_t hour, bool use_activity) {
    rec->version = HOUR_RECORD_VERSION;
    rec->year    = year;
    rec->month   = month;
    rec->day     = day;
    rec->hour    = hour;

    if (use_activity && activity.ms_total > 0) {
        uint32_t a = (uint32_t)(activity.ms_active / 1000u);
        uint32_t r = (uint32_t)(activity.ms_rest / 1000u);
        uint32_t t = (uint32_t)(activity.ms_total / 1000u);
        if (a > 3600u) a = 3600u;
        if (r > 3600u) r = 3600u;
        if (t > 3600u) t = 3600u;
        rec->active_sec = (uint16_t)a;
        rec->rest_sec   = (uint16_t)r;
        rec->total_sec  = (uint16_t)t;
    } else {
        rec->active_sec = 0;
        rec->rest_sec   = 0;
        rec->total_sec  = 0;
    }

    rec->activity_index = compute_activity_index(rec->active_sec, rec->total_sec);
    rec->temperature    = imu_read_temperature();
    rec->battery        = battery_read_encoded();
}

static void pack_hour_record(HourRecord *rec) {
    pack_hour_record_for_hour(rec, rtc.year, rtc.month, rtc.day, rtc.hour, true);
}

static void clear_counters(void) {
    activity.ms_active = 0;
    activity.ms_rest   = 0;
    activity.ms_total  = 0;
}

/* ── Public API ──────────────────────────────────────────────────── */

void rtc_set_time(uint16_t year, uint8_t month, uint8_t day,
                  uint8_t hour, uint8_t minute, uint8_t second) {
    rtc.year   = year;
    rtc.month  = month;
    rtc.day    = day;
    rtc.hour   = hour;
    rtc.minute = minute;
    rtc.second = second;
    /* Note: s_time_synced is flipped in rtc_record_sync_point(), not here,
     * because the bucket-writer guard reads s_sync_unix_sec which is only
     * populated by rtc_record_sync_point. Flipping the flag here would
     * open a window of inconsistent state. */
    DBG_INFO("RTC: synced %02d/%02d/%04d %02d:%02d:%02d\n",
             day, month, year, hour, minute, second);
}

bool rtc_is_time_synced(void) {
    return s_time_synced;
}

void rtc_trigger_hour(void) {
    HourRecord rec;
    pack_hour_record(&rec);
    storage_append_hour(&rec);

    DBG_INFO("RTC: %04d-%02d-%02d %02d:00  A=%us R=%us (%us) idx=%u T=%d°C bat=%u\n",
             rec.year, rec.month, rec.day, rec.hour,
             rec.active_sec, rec.rest_sec, rec.total_sec,
             rec.activity_index, rec.temperature, rec.battery);

    clear_counters();
    advance_clock_hour();
}

void rtc_pack_current_hour(HourRecord *out) {
    uint32_t u = rtc_wall_unix_now();
    if (u == 0u) {
        /* Invalid wall time — do not use rtc struct (year 0 / midnight junk). */
        memset(out, 0, sizeof(*out));
        out->version = HOUR_RECORD_VERSION;
        return;
    }

    RtcTime ht;
    unix_seconds_to_rtc(u, &ht);
    pack_hour_record_for_hour(out, ht.year, ht.month, ht.day, ht.hour,
                              activity.ms_total > 0);
}

void rtc_reset_counters(void) {
    clear_counters();
}

void rtc_set_last_recorded_hour(uint16_t year, uint8_t month, uint8_t day,
                                uint8_t hour) {
    RtcTime t = { year, month, day, hour, 0, 0 };
    lastRecordedHourIndex = rtc_to_unix_seconds(&t) / STORE_BUCKET_SECONDS;
}

/* Hour slot index == unix hour count since epoch (for calendar decode). */
static uint32_t prod_slot_to_unix(uint32_t slot_hi) {
    return slot_hi * STORE_BUCKET_SECONDS;
}

/* Last index in the batch [from..to] takes RAM activity; earlier rows backfill. */
static bool flush_completed_hour_slots(uint32_t from, uint32_t to,
                                       uint32_t (*slot_to_unix)(uint32_t),
                                       uint32_t *progress_slot) {
    if (from > to) return true;

    uint32_t limit = to - from + 1u;
    if (limit > BACKFILL_MAX_HOURS) limit = BACKFILL_MAX_HOURS;
    to = from + limit - 1u;

    for (uint32_t hi = from; hi <= to; hi++) {
        uint32_t hour_unix = slot_to_unix(hi);
        RtcTime ht;
        unix_seconds_to_rtc(hour_unix, &ht);

        HourRecord rec;
        bool use_activity = (hi == to) && (activity.ms_total > 0u);
        pack_hour_record_for_hour(&rec, ht.year, ht.month, ht.day, ht.hour,
                                  use_activity);
        if (!storage_append_hour(&rec)) {
            return false;
        }

        DBG_INFO("RTC: %04d-%02d-%02d %02d:00  A=%us R=%us (%us) idx=%u "
                 "T=%d°C bat=%u%s\n",
                 rec.year, rec.month, rec.day, rec.hour,
                 rec.active_sec, rec.rest_sec, rec.total_sec,
                 rec.activity_index, rec.temperature, rec.battery,
                 use_activity ? "" : " (backfill)");

        *progress_slot = hi;
        if (use_activity) clear_counters();
    }
    return true;
}

/* ── Pre-sync hour-snapshot ring (issue #50, layer 3) ─────────────── */

static uint32_t pre_sync_hour_interval_ms(void) {
    /* Real-time ms between pre-sync hour boundaries. Mirrors the wall-time
     * STORE_BUCKET_SECONDS but compressed by WALL_TIME_SPEEDUP for bench. */
    return (uint32_t)STORE_BUCKET_SECONDS * 1000UL / (uint32_t)WALL_TIME_SPEEDUP;
}

static void pre_sync_tick(void) {
    /* Called every loop iteration while !s_time_synced. Snapshots the
     * accumulated activity into the ring at every elapsed-hour boundary
     * with placeholder ymdh; rtc_set_time() fixes them up post-sync. */
    uint32_t now = millis();
    if (s_pre_sync_last_ms == 0u) {
        s_pre_sync_last_ms = now;
        return;
    }
    uint32_t interval = pre_sync_hour_interval_ms();
    if (interval == 0u) interval = 1u;
    while (now - s_pre_sync_last_ms >= interval) {
        if (s_pre_sync_count < PRE_SYNC_BUFFER_HOURS) {
            HourRecord *rec = &s_pre_sync_buf[s_pre_sync_count++];
            pack_hour_record_for_hour(rec, 0, 0, 0, 0, true);
        }
        clear_counters();
        s_pre_sync_last_ms += interval;
    }
}

static void backfill_pre_sync_records(void) {
    /* Called by rtc_record_sync_point() on the unsynced→synced transition
     * (after s_sync_unix_sec is populated). Walks the ring; each entry
     * gets stamped at a wall-clock hour bucket relative to the sync
     * hour. We don't try to be ms-accurate about when the real-time
     * captures actually happened — count + sync time is sufficient. The
     * chart groups by hour anyway, so a bucket-aligned label is what the
     * UI wants. The first post-sync flush writes the bucket containing
     * the sync time itself, so we walk back from there. */
    if (s_pre_sync_count == 0u) return;
    if (!s_time_synced) return;
    if (s_sync_unix_sec == 0u) return;

    /* Bucket containing the sync moment, e.g. sync at 22:30 → 22:00 bucket. */
    uint32_t sync_bucket_start =
        s_sync_unix_sec - (s_sync_unix_sec % (uint32_t)STORE_BUCKET_SECONDS);

    for (uint8_t i = 0; i < s_pre_sync_count; i++) {
        uint32_t hours_before_sync = (uint32_t)(s_pre_sync_count - i);
        uint32_t offset_sec = hours_before_sync * (uint32_t)STORE_BUCKET_SECONDS;
        if (offset_sec >= sync_bucket_start) continue;     /* defensive */
        uint32_t hour_unix = sync_bucket_start - offset_sec;

        RtcTime ht;
        unix_seconds_to_rtc(hour_unix, &ht);
        if (ht.year < 2020) {
            DBG_WARN("RTC: backfill skipped i=%u (derived year %u < 2020)\n",
                     i, ht.year);
            continue;
        }

        s_pre_sync_buf[i].year  = ht.year;
        s_pre_sync_buf[i].month = ht.month;
        s_pre_sync_buf[i].day   = ht.day;
        s_pre_sync_buf[i].hour  = ht.hour;

        if (!storage_append_hour(&s_pre_sync_buf[i])) {
            DBG_WARN("RTC: backfill flash full at i=%u; %u entr%s lost\n",
                     i, (s_pre_sync_count - i),
                     (s_pre_sync_count - i) == 1 ? "y" : "ies");
            break;
        }
        DBG_INFO("RTC: backfill [%u] %04d-%02d-%02d %02d:00 A=%us R=%us idx=%u\n",
                 i, s_pre_sync_buf[i].year, s_pre_sync_buf[i].month,
                 s_pre_sync_buf[i].day, s_pre_sync_buf[i].hour,
                 s_pre_sync_buf[i].active_sec, s_pre_sync_buf[i].rest_sec,
                 s_pre_sync_buf[i].activity_index);
    }
    s_pre_sync_count = 0u;
    /* s_pre_sync_last_ms intentionally not touched — pre_sync_tick
     * early-returns once s_time_synced=true, so the value is moot. */
}

void rtc_check_and_write_hours(void) {
    if (syncState != SYNC_IDLE) return;

    /* Pre-sync: capture hour-boundary snapshots into the RAM ring instead
     * of writing 1970-stamped records. rtc_record_sync_point() will call
     * backfill_pre_sync_records() once wall time is known to fix up the
     * placeholder year/month/day/hour and persist them (issue #50, layer 3). */
    if (!s_time_synced) {
        pre_sync_tick();
        return;
    }

    uint32_t current_unix = rtc_wall_unix_now();
    if (current_unix == 0u) {
        return;
    }

    uint32_t current_hour_index = current_unix / STORE_BUCKET_SECONDS;

    if (lastRecordedHourIndex == 0) {
        lastRecordedHourIndex = current_hour_index;
        unix_seconds_to_rtc(current_unix, &rtc);
        return;
    }

    if (current_hour_index > 0u) {
        uint32_t from = lastRecordedHourIndex;
        uint32_t to = current_hour_index - 1u;
        if (from <= to) {
            if (flush_completed_hour_slots(from, to, prod_slot_to_unix,
                                           &lastRecordedHourIndex)) {
                lastRecordedHourIndex = current_hour_index;
            }
        }
    }

    current_unix = rtc_wall_unix_now();
    if (current_unix != 0u) {
        unix_seconds_to_rtc(current_unix, &rtc);
    }
}

void rtc_reset_for_factory_reset(void) {
    rtc.year = 0;
    rtc.month = 1;
    rtc.day = 1;
    rtc.hour = 0;
    rtc.minute = 0;
    rtc.second = 0;
    millisAtSync = millis();
    s_sync_unix_sec = 0;
    s_time_synced = false;
    s_pre_sync_count = 0u;
    s_pre_sync_last_ms = 0u;
    lastRecordedHourIndex = 0;
    DBG_INFO("RTC: reset after factory reset (wall clock invalid until next phone sync)\n");
}
