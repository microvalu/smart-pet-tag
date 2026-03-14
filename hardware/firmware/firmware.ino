/*
 * PET-TRACKER-ROM  v2.2.0
 *
 * Every sample  : measure → classify → count
 * Every hour    : compress → append 14-byte record to flash → clear → next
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
            DBG_INFO("RTC: restored from last sync %04d-%02d-%02d %02d:%02d:%02d\n",
                     y, mo, d, h, mi, s);
        }
    }

    ble_init();

    DBG_INFO("Ready [%s]. Test=%s, %d Hz, stored=%d hrs\n",
             ble_get_device_name(),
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

    if (imu_data_ready()) {
        lastImuMillis = millis();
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

    /* When pet is still (no IMU IRQ for 2+ s), poll instead of blocking so
     * rtc_tick advances and hour aggregation still runs. */
    if (millis() - lastImuMillis >= 2000UL) {
        delay(100);
    } else {
        power_idle_until_event();
    }
}
