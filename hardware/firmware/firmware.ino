/*
 * PET-TRACKER-ROM  v2.1.0
 *
 * Every sample  : measure → classify → count
 * Every hour    : compress → append 7-byte record to flash → clear → next
 * On sync       : send all hours → get timestamp ACK → delete file → continue
 * Between reads : sleep (MCU draws ~5 µA instead of ~3 mA)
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

static bool imuReady = false;

void setup() {
    debug_init(115200);
    DBG_INFO("PET-TRACKER-ROM v%s\n", FW_VERSION_STR);

    power_init();

    imu_err_t err = imu_init();
    if (err != IMU_OK) {
        DBG_ERROR("IMU init failed (%d) — running without sensor\n", err);
    } else {
        imuReady = true;
    }

    if (!storage_init()) {
        DBG_ERROR("Storage init failed\n");
    }

    ble_init();

    DBG_INFO("Ready. IMU=%s, Test=%s, %d Hz, stored=%d hrs\n",
             imuReady ? "OK" : "FAIL",
             TEST_MODE ? "ON" : "OFF",
             IMU_SAMPLE_RATE_HZ,
             storage_count());
}

void loop() {
    rtc_tick();

    if (syncState == SYNC_IDLE && TEST_MODE) {
        if (millis() - lastHourCheck >= TEST_HOUR_MS) {
            lastHourCheck = millis();
            rtc_trigger_hour();
        }
    }

    if (syncRequested && Bluefruit.connected()) {
        syncRequested = false;
        ble_execute_sync();
    }

    if (imuReady && imu_data_ready()) {
        float motion = 0.0f;
        imu_read_and_classify(&activity, &motion);

        static unsigned long last_print = 0;
        if (millis() - last_print >= SENSOR_PRINT_INTERVAL_MS) {
            last_print = millis();
            DBG_INFO("motion=%.2f  %s\n",
                     motion, imu_activity_label(motion, activity.is_sleeping));
        }

        ble_send_realtime(motion);
    }

    power_idle_until_event();
}
