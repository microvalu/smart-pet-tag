#include <Arduino.h>
#include "rtc.h"
#include "config.h"
#include "globals.h"
#include "storage.h"
#include "imu.h"
#include "power.h"
#include "debug.h"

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

/* ── Pack helper (v1: direct field assignment) ────────────────────── */

static void pack_hour_record(HourRecord *rec) {
    pack_hour_record_for_hour(rec, rtc.year, rtc.month, rtc.day, rtc.hour, true);
}

static void pack_hour_record_for_hour(HourRecord *rec,
                                      uint16_t year, uint8_t month, uint8_t day,
                                      uint8_t hour, bool use_activity) {
    rec->version = HOUR_RECORD_VERSION;
    rec->year    = year;
    rec->month   = month;
    rec->day     = day;
    rec->hour    = hour;

    if (use_activity && activity.cnt_total > 0) {
        rec->sleep_pct = (uint8_t)((activity.cnt_sleep * 100L) / activity.cnt_total);
        rec->walk_pct  = (uint8_t)((activity.cnt_walk  * 100L) / activity.cnt_total);
        rec->run_pct   = (uint8_t)((activity.cnt_run   * 100L) / activity.cnt_total);
    } else {
        rec->sleep_pct = 0;
        rec->walk_pct  = 0;
        rec->run_pct   = 0;
    }

    rec->steps       = use_activity && activity.cnt_total > 0
                           ? ((activity.cnt_steps > 65535) ? 65535 : (uint16_t)activity.cnt_steps)
                           : 0;
    rec->pos_changes = use_activity && activity.cnt_total > 0
                           ? ((activity.cnt_turns > 255) ? 255 : (uint8_t)activity.cnt_turns)
                           : 0;
    rec->temperature = imu_read_temperature();
    rec->battery     = battery_read_encoded();
}

static void clear_counters(void) {
    activity.cnt_sleep = 0;
    activity.cnt_walk  = 0;
    activity.cnt_run   = 0;
    activity.cnt_turns = 0;
    activity.cnt_total = 0;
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

    DBG_INFO("RTC: %04d-%02d-%02d %02d:00  S=%d%% W=%d%% R=%d%% steps=%u pos=%u T=%d°C bat=%u\n",
             rec.year, rec.month, rec.day, rec.hour,
             rec.sleep_pct, rec.walk_pct, rec.run_pct,
             rec.steps, rec.pos_changes, rec.temperature, rec.battery);

    clear_counters();
    advance_clock_hour();
}

void rtc_pack_current_hour(HourRecord *out) {
    pack_hour_record(out);
}

void rtc_reset_counters(void) {
    clear_counters();
}

void rtc_set_last_recorded_hour(uint16_t year, uint8_t month, uint8_t day,
                                uint8_t hour) {
    RtcTime t = { year, month, day, hour, 0, 0 };
    lastRecordedHourIndex = rtc_to_unix_seconds(&t) / 3600UL;
}

void rtc_check_and_write_hours(void) {
    uint32_t current_hour_index;
    uint32_t base_unix;

    if (TEST_MODE) {
        /* 1 second = 1 "hour" for testing */
        base_unix = rtc_to_unix_seconds(&rtc);
        current_hour_index = (uint32_t)(millis() / TEST_HOUR_MS);
        if (lastRecordedHourIndex == 0) {
            lastRecordedHourIndex = current_hour_index;
            return;
        }
    } else {
        if (syncState != SYNC_IDLE) return;
        if (rtc.year < 2020) return; /* No valid time until first sync */

        base_unix = rtc_to_unix_seconds(&rtc);
        uint32_t elapsed_sec =
            (uint32_t)((millis() - millisAtSync) / 1000UL);
        uint32_t current_unix = base_unix + elapsed_sec;
        current_hour_index = current_unix / 3600UL;

        if (lastRecordedHourIndex == 0) {
            lastRecordedHourIndex = current_hour_index;
            unix_seconds_to_rtc(current_unix, &rtc);
            return;
        }
    }

    uint32_t from = lastRecordedHourIndex + 1;
    uint32_t to = current_hour_index;
    if (from > to) return;

    uint32_t limit = to - from + 1;
    if (limit > BACKFILL_MAX_HOURS) limit = BACKFILL_MAX_HOURS;
    to = from + limit - 1;

    for (uint32_t hi = from; hi <= to; hi++) {
        uint32_t hour_unix = TEST_MODE
                                 ? base_unix + (hi - from) * 3600UL
                                 : hi * 3600UL;
        RtcTime ht;
        unix_seconds_to_rtc(hour_unix, &ht);

        HourRecord rec;
        bool use_activity = (hi == to) && (activity.cnt_total > 0);
        pack_hour_record_for_hour(&rec, ht.year, ht.month, ht.day, ht.hour,
                                  use_activity);
        storage_append_hour(&rec);

        DBG_INFO("RTC: %04d-%02d-%02d %02d:00  S=%d%% W=%d%% R=%d%% steps=%u "
                 "pos=%u T=%d°C bat=%u%s\n",
                 rec.year, rec.month, rec.day, rec.hour,
                 rec.sleep_pct, rec.walk_pct, rec.run_pct,
                 rec.steps, rec.pos_changes, rec.temperature, rec.battery,
                 use_activity ? "" : " (backfill)");

        lastRecordedHourIndex = hi;
        if (use_activity) clear_counters();
    }

    if (!TEST_MODE) {
        uint32_t elapsed_sec =
            (uint32_t)((millis() - millisAtSync) / 1000UL);
        uint32_t current_unix = base_unix + elapsed_sec;
        unix_seconds_to_rtc(current_unix, &rtc);
    }
}
