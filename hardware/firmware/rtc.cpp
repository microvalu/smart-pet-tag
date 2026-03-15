#include <Arduino.h>
#include "rtc.h"
#include "config.h"
#include "globals.h"
#include "storage.h"
#include "imu.h"
#include "power.h"
#include "debug.h"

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
    rec->version = HOUR_RECORD_VERSION;
    rec->year    = rtc.year;
    rec->month   = rtc.month;
    rec->day     = rtc.day;
    rec->hour    = rtc.hour;

    if (activity.cnt_total > 0) {
        rec->sleep_pct = (uint8_t)((activity.cnt_sleep * 100L) / activity.cnt_total);
        rec->walk_pct  = (uint8_t)((activity.cnt_walk  * 100L) / activity.cnt_total);
        rec->run_pct   = (uint8_t)((activity.cnt_run   * 100L) / activity.cnt_total);
    } else {
        rec->sleep_pct = 0;
        rec->walk_pct  = 0;
        rec->run_pct   = 0;
    }

    rec->steps       = (activity.cnt_steps > 65535) ? 65535 : (uint16_t)activity.cnt_steps;
    rec->pos_changes = (activity.cnt_turns > 255) ? 255 : (uint8_t)activity.cnt_turns;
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
    lastTick   = millis();
    DBG_INFO("RTC: synced %02d/%02d/%04d %02d:%02d:%02d\n",
             day, month, year, hour, minute, second);
}

void rtc_trigger_hour(void) {
    /* Skip storing hours with no IMU data (tag sleeping / no movement).
     * Counter stays 0 → we forget non-movement hours instead of filling flash. */
    if (activity.cnt_total > 0) {
        HourRecord rec;
        pack_hour_record(&rec);
        storage_append_hour(&rec);

        DBG_INFO("RTC: %04d-%02d-%02d %02d:00  S=%d%% W=%d%% R=%d%% steps=%u pos=%u T=%d°C bat=%u\n",
                 rec.year, rec.month, rec.day, rec.hour,
                 rec.sleep_pct, rec.walk_pct, rec.run_pct,
                 rec.steps, rec.pos_changes, rec.temperature, rec.battery);
    } else {
        DBG_VERBOSE("RTC: %04d-%02d-%02d %02d:00  skipped (no IMU data)\n",
                    rtc.year, rtc.month, rtc.day, rtc.hour);
    }

    clear_counters();
    advance_clock_hour();
}

void rtc_pack_current_hour(HourRecord *out) {
    pack_hour_record(out);
}

void rtc_reset_counters(void) {
    clear_counters();
}

void rtc_tick(void) {
    unsigned long now = millis();
    if (now - lastTick < TICK_MS) return;
    lastTick = now;

    rtc.second++;
    if (rtc.second >= SECONDS_PER_MIN) {
        rtc.second = 0;
        rtc.minute++;
        if (rtc.minute >= MINUTES_PER_HOUR) {
            rtc.minute = 0;
            if (!TEST_MODE && syncState == SYNC_IDLE)
                rtc_trigger_hour();
        }
    }

    static uint8_t tick_count = 0;
    if (++tick_count >= 10) {
        tick_count = 0;
        DBG_VERBOSE("%02d/%02d/%04d %02d:%02d:%02d\n",
                    rtc.day, rtc.month, rtc.year,
                    rtc.hour, rtc.minute, rtc.second);
    }
}
