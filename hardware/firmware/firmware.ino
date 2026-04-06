/*
 * PET-TRACKER-ROM  v2.2.0
 *
 * Every sample  : measure → classify → count
 * Every hour   : close completed hour → append 14 B to flash → clear counters
 *                (hour cadence: WALL_TIME_SPEEDUP scales wall unix vs real time)
 * On sync      : send all hours → end marker → timestamp ACK → clear log
 * Between reads: sleep (MCU draws ~5 µA instead of ~3 mA)
 */

#include "config.h"
#include "types.h"
#include "globals.h"
#include "debug.h"
#include "imu.h"
#include "storage.h"
#include "rtc.h"
#include "ble_handler.h"
#include "power.h"

void setup() {
    debug_init(115200);
    DBG_INFO("PET-TRACKER-ROM v%s\n", FW_VERSION_STR);

    power_init();

    imu_err_t err = imu_init();
    if (err != IMU_OK) {
        DBG_ERROR("IMU init failed (%d)\n", err);
        while (1) delay(1000);
    }

    if (!storage_init()) {
        DBG_ERROR("Storage init failed\n");
        while (1) delay(1000);
    }

    /* Restore RTC from last sync so records use correct dates after power cycle */
    {
        uint16_t y;
        uint8_t mo, d, h, mi, s;
        if (storage_load_last_sync(&y, &mo, &d, &h, &mi, &s)) {
            rtc_set_time(y, mo, d, h, mi, s);
            rtc_record_sync_point();
            rtc_set_last_recorded_hour(y, mo, d, h);
            DBG_INFO("RTC: restored from last sync %04d-%02d-%02d %02d:%02d:%02d\n",
                     y, mo, d, h, mi, s);
        }
    }

    ble_init();

    imu_load_calibration();

    DBG_INFO("Ready [%s]. wall×%lu, bucket=%lus, %d Hz, stored=%d rec\n",
             ble_get_device_name(),
             (unsigned long)WALL_TIME_SPEEDUP,
             (unsigned long)STORE_BUCKET_SECONDS,
             IMU_SAMPLE_RATE_HZ,
             storage_count());
}

static unsigned long still_since_ms = 0;

void loop() {
    rtc_check_and_write_hours();

    if (syncRequested && Bluefruit.connected()) {
        syncRequested = false;
        if (imu_is_low_power()) imu_exit_low_power();
        ble_execute_sync();
    }

    if (calibrationRequested) {
        calibrationRequested = false;
        bool ok = imu_calibrate();
        const char *msg = ok ? "CAL:OK" : "CAL:FAIL";
        if (Bluefruit.connected()) {
            timeChar.notify((uint8_t *)msg, strlen(msg));
        }
    }

    if (resetRequested) {
        resetRequested = false;
        storage_factory_reset();
        rtc_reset_for_factory_reset();
        activity.cnt_sleep = 0;
        activity.cnt_walk  = 0;
        activity.cnt_run   = 0;
        activity.cnt_turns = 0;
        activity.cnt_total = 0;
        activity.cnt_steps = 0;
        lastRecordedHourIndex = 0;
        syncState = SYNC_IDLE;
        const char *msg = "RST:OK";
        if (Bluefruit.connected()) {
            timeChar.notify((uint8_t *)msg, strlen(msg));
        }
        DBG_INFO("Factory reset complete\n");
    }

    if (realtimeActive && imu_is_low_power()) {
        imu_exit_low_power();
        still_since_ms = millis();
    }

    if (imu_data_ready()) {
        float motion = 0.0f;
        imu_read_and_classify(&activity, &motion);

        if (motion > TH_WALK) {
            still_since_ms = millis();
            if (imu_is_low_power()) imu_exit_low_power();
        } else if (!imu_is_low_power() && !realtimeActive &&
                   (millis() - still_since_ms >= IMU_STILL_ENTER_MS)) {
            imu_enter_low_power();
        }

        static unsigned long last_print = 0;
        if (millis() - last_print >= SENSOR_PRINT_INTERVAL_MS) {
            last_print = millis();
            long ss = activity.cnt_sleep / IMU_SAMPLE_RATE_HZ;
            long ws = activity.cnt_walk  / IMU_SAMPLE_RATE_HZ;
            long rs = activity.cnt_run   / IMU_SAMPLE_RATE_HZ;
            long ts = activity.cnt_total / IMU_SAMPLE_RATE_HZ;
            DBG_INFO("motion=%.2f  %s%s  S=%lds W=%lds R=%lds (%lds) steps=%ld\n",
                     motion, imu_activity_label(motion, activity.is_sleeping),
                     imu_is_low_power() ? " [LP]" : "",
                     ss, ws, rs, ts, activity.cnt_steps);
        }

        ble_send_realtime(motion);
    }

    power_idle_until_event();
}
