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

/* Set true by rtc_set_time(); cleared by rtc_reset_for_factory_reset().
 * Hour-bucket writing (rtc_check_and_write_hours) is gated on this so
 * pre-sync activity is dropped instead of stamped 1970-01-01. The
 * rtc.year < 2020 check below is the legacy implicit guard for the
 * same condition; this flag makes the intent explicit. See issue #50. */
static bool s_time_synced = false;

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
    millisAtSync = millis();
    s_sync_unix_sec = rtc_to_unix_seconds(&rtc);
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
    s_time_synced = (year >= 2020);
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

void rtc_check_and_write_hours(void) {
    if (syncState != SYNC_IDLE) return;

    /* Drop activity that arrives before the phone has set wall time.
     * Pre-sync records would otherwise be stamped 1970-01-01 hour=N
     * (issue #50). Stale activity is lost on purpose — RAM-buffering
     * is wrong because the same brown-out paths that trigger this
     * code path also lose RAM. */
    if (!s_time_synced) return;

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
    lastRecordedHourIndex = 0;
    DBG_INFO("RTC: reset after factory reset (wall clock invalid until next phone sync)\n");
}
