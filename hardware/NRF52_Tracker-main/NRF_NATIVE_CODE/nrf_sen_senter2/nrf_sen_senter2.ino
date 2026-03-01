/*
 * PET-TRACKER-ROM  v2.0.0
 *
 * Every 10 ms : measure → classify → count
 * Every hour  : compress → append 7-byte record to flash → clear → next
 * On sync     : send all hours → get timestamp ACK → delete file → continue
 */

#include "config.h"
#include "types.h"
#include "globals.h"
#include "debug.h"
#include "imu.h"
#include "storage.h"
#include "rtc.h"
#include "ble_handler.h"

void setup() {
    debug_init(115200);
    DBG_INFO("PET-TRACKER-ROM v%s\n", FW_VERSION_STR);

    imu_err_t err = imu_init();
    if (err != IMU_OK) {
        DBG_ERROR("IMU init failed (%d)\n", err);
        while (1) delay(1000);
    }

    if (!storage_init()) {
        DBG_ERROR("Storage init failed\n");
        while (1) delay(1000);
    }

    ble_init();
    DBG_INFO("Ready. Test mode: %s\n", TEST_MODE ? "ON" : "OFF");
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

    float motion = 0.0f;
    imu_read_and_classify(&activity, &motion);

    static unsigned long last_print = 0;
    if (millis() - last_print >= SENSOR_PRINT_INTERVAL_MS) {
        last_print = millis();
        DBG_INFO("motion=%.2f  %s\n",
                 motion, imu_activity_label(motion, activity.is_sleeping));
    }

    ble_send_realtime(motion);
    delay(LOOP_DELAY_MS);
}
