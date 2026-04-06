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

/* Elapsed tag-seconds from boot, scaled by WALL_TIME_SPEEDUP.
 * Used as autonomous fallback when no valid wall-clock sync exists yet. */
static uint32_t rtc_elapsed_tag_seconds_now(void) {
#if WALL_TIME_SPEEDUP == 1
    return (uint32_t)(millis() / 1000UL);
#else
    uint64_t scaled = ((uint64_t)millis() * (uint64_t)WALL_TIME_SPEEDUP) / 1000ULL;
    if (scaled > UINT32_MAX) return UINT32_MAX;
    return (uint32_t)scaled;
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

/* ── Pack helper (v3: seconds-based fields) ─────────────────────────
 *
 * ActivityState holds ms_sleep/ms_walk/ms_run/ms_total: each IMU sample adds
 * wall-time ms = 1000/effective_hz (see imu_read_and_classify). Sums track
 * real elapsed time across normal vs cycle (low-power) modes.
 *
 * Convert to seconds for this bucket: sec = ms_cat * bucket_sec / ms_total.
 */

static void pack_hour_record_for_hour(HourRecord *rec,
                                      uint16_t year, uint8_t month, uint8_t day,
                                      uint8_t hour, bool use_activity,
                                      uint32_t bucket_sec) {
    rec->version = HOUR_RECORD_VERSION;
    rec->year    = year;
    rec->month   = month;
    rec->day     = day;
    rec->hour    = hour;

    if (bucket_sec > 3600) bucket_sec = 3600;
    if (bucket_sec == 0) bucket_sec = 1;

    if (use_activity && activity.ms_total > 0) {
        uint64_t ct = (uint64_t)activity.ms_total;
        uint32_t s = (uint32_t)((uint64_t)activity.ms_sleep * bucket_sec / ct);
        uint32_t w = (uint32_t)((uint64_t)activity.ms_walk * bucket_sec / ct);
        uint32_t r = (uint32_t)((uint64_t)activity.ms_run * bucket_sec / ct);
        uint32_t sum = s + w + r;
        if (sum > bucket_sec) {
            uint32_t over = sum - bucket_sec;
            if (r >= over) {
                r -= over;
            } else {
                over -= r;
                r = 0;
                if (w >= over) {
                    w -= over;
                } else {
                    over -= w;
                    w = 0;
                    if (s >= over) s -= over;
                    else s = 0;
                }
            }
        } else if (sum < bucket_sec) {
            s += (bucket_sec - sum);
        }
        rec->sleep_sec = (uint16_t)(s > 3600 ? 3600 : s);
        rec->walk_sec  = (uint16_t)(w > 3600 ? 3600 : w);
        rec->run_sec   = (uint16_t)(r > 3600 ? 3600 : r);
        rec->total_sec = (uint16_t)bucket_sec;
    } else {
        rec->sleep_sec = 0;
        rec->walk_sec  = 0;
        rec->run_sec   = 0;
        rec->total_sec = 0;
    }

    rec->steps       = use_activity && activity.ms_total > 0
                           ? ((activity.cnt_steps > 65535) ? 65535 : (uint16_t)activity.cnt_steps)
                           : 0;
    rec->temperature = imu_read_temperature();
    rec->battery     = battery_read_encoded();
}

static void pack_hour_record(HourRecord *rec) {
    pack_hour_record_for_hour(rec, rtc.year, rtc.month, rtc.day, rtc.hour, true,
                              3600);
}

static void clear_counters(void) {
    activity.ms_sleep = 0;
    activity.ms_walk  = 0;
    activity.ms_run   = 0;
    activity.ms_total = 0;
    activity.cnt_turns = 0;
    activity.cnt_steps = 0;

    memset(activity.step_buf, 0, sizeof(activity.step_buf));
    activity.step_buf_idx        = 0;
    activity.step_buf_full       = false;
    activity.step_dyn_min        = 0.0f;
    activity.step_dyn_max        = 0.0f;
    activity.step_above_threshold = false;
    activity.step_debounce       = 0;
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
    DBG_INFO("RTC: synced %02d/%02d/%04d %02d:%02d:%02d\n",
             day, month, year, hour, minute, second);
}

void rtc_trigger_hour(void) {
    HourRecord rec;
    pack_hour_record(&rec);
    storage_append_hour(&rec);

    DBG_INFO("RTC: %04d-%02d-%02d %02d:00  S=%us W=%us R=%us (%us) steps=%u T=%d°C bat=%u\n",
             rec.year, rec.month, rec.day, rec.hour,
             rec.sleep_sec, rec.walk_sec, rec.run_sec, rec.total_sec,
             rec.steps, rec.temperature, rec.battery);

    clear_counters();
    advance_clock_hour();
}

void rtc_pack_current_hour(HourRecord *out) {
    uint32_t u = rtc_wall_unix_now();
    if (u == 0u) {
        pack_hour_record(out);
        return;
    }
    uint32_t hour_start = (u / 3600UL) * 3600UL;
    uint32_t elapsed = u - hour_start;
    if (elapsed == 0) elapsed = 1;
    if (elapsed > 3600) elapsed = 3600;

    RtcTime ht;
    unix_seconds_to_rtc(u, &ht);
    pack_hour_record_for_hour(out, ht.year, ht.month, ht.day, ht.hour,
                              activity.ms_total > 0, elapsed);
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

/* IMU loop does measure → classify → count. Hour rollover uses scaled wall unix
 * (`rtc_wall_unix_now`); for each fully completed hour-slot, append one row;
 * activity applies only to the newest closed slot; backfill slots get zeros.
 *
 * The open hour (current_hour_index) must never be flushed here: RAM counters
 * always belong to that hour. Including it caused gap backfills to pack the
 * partial hour into flash as a full hour and clear counters, so BLE sync then
 * skipped the partial notify (ms_total == 0). Activity is merged only on a
 * single-slot rollover: from == to == current_hour_index - 1. */
static bool flush_completed_hour_slots(uint32_t from, uint32_t to,
                                       uint32_t current_hour_index,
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
        bool use_activity = (hi == to) && (activity.ms_total > 0) &&
                              (from == to) && (current_hour_index > 0u) &&
                              (to == current_hour_index - 1u);
        pack_hour_record_for_hour(&rec, ht.year, ht.month, ht.day, ht.hour,
                                  use_activity, 3600);
        if (!storage_append_hour(&rec)) {
            return false;
        }

        DBG_INFO("RTC: %04d-%02d-%02d %02d:00  S=%us W=%us R=%us (%us) steps=%u "
                 "T=%d°C bat=%u%s\n",
                 rec.year, rec.month, rec.day, rec.hour,
                 rec.sleep_sec, rec.walk_sec, rec.run_sec, rec.total_sec,
                 rec.steps, rec.temperature, rec.battery,
                 use_activity ? "" : " (backfill)");

        *progress_slot = hi;
        if (use_activity) clear_counters();
    }
    return true;
}

void rtc_check_and_write_hours(void) {
    if (syncState != SYNC_IDLE) return;

    uint32_t current_hour_index;
    uint32_t current_unix = rtc_wall_unix_now();
    if (current_unix != 0) {
        /* Synced wall-clock path (production behaviour). */
        current_hour_index = current_unix / STORE_BUCKET_SECONDS;
    } else {
        /* Autonomous fallback: keep storing hourly buckets by elapsed time
         * even before phone time sync. */
        current_hour_index = rtc_elapsed_tag_seconds_now() / STORE_BUCKET_SECONDS;
    }

    if (lastRecordedHourIndex == 0) {
        lastRecordedHourIndex = current_hour_index;
        if (current_unix != 0) {
            unix_seconds_to_rtc(current_unix, &rtc);
        } else {
            uint32_t pseudo_unix = current_hour_index * STORE_BUCKET_SECONDS;
            unix_seconds_to_rtc(pseudo_unix, &rtc);
        }
        return;
    }

    /* Flush only completed hours [lastRecordedHourIndex .. current-1]. The
     * current open hour stays in RAM until BLE sync sends it via
     * rtc_pack_current_hour (partial) or the next rollover closes it. */
    if (current_hour_index > 0u) {
        uint32_t from = lastRecordedHourIndex;
        uint32_t to = current_hour_index - 1u;
        if (from <= to) {
            if (flush_completed_hour_slots(from, to, current_hour_index,
                                           prod_slot_to_unix,
                                           &lastRecordedHourIndex)) {
                lastRecordedHourIndex = current_hour_index;
            }
        }
    }

    current_unix = rtc_wall_unix_now();
    if (current_unix != 0) {
        unix_seconds_to_rtc(current_unix, &rtc);
    } else {
        uint32_t pseudo_unix = current_hour_index * STORE_BUCKET_SECONDS;
        unix_seconds_to_rtc(pseudo_unix, &rtc);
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
    lastRecordedHourIndex = 0;
    DBG_INFO("RTC: reset after factory reset (wall clock invalid until next phone sync)\n");
}
