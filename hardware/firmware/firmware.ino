/*
 * PET-TRACKER-ROM  v3.0.0  (MLP)
 *
 * Every sample  : measure → classify (active vs rest, single threshold)
 * Every hour   : close completed hour → append 15 B v4 record to flash
 *                (hour cadence: WALL_TIME_SPEEDUP scales wall unix vs real time)
 * On sync      : send all hours → end marker → timestamp ACK → clear log
 * Between reads: sleep (MCU draws ~5 µA instead of ~3 mA)
 *
 * No walk, no run, no steps, no sleep on the wire — see docs/mlp-spec.md.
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
#include "postmortem.h"
#include <bluefruit.h>

void setup() {
    debug_init(115200);
    DBG_INFO("PET-TRACKER-ROM v%s\n", FW_VERSION_STR);

    power_init();
    DBG_INFO("PWR: battery=%umV\n", battery_read_mv());

    imu_err_t err = imu_init();
    if (err != IMU_OK) {
        DBG_ERROR("IMU init failed (%d)\n", err);
        while (1) delay(1000);
    }

    if (!storage_init()) {
        DBG_ERROR("Storage init failed\n");
        while (1) delay(1000);
    }

    /* Post-mortem ring buffer — needs storage_init() to have succeeded so
     * the LittleFS file can be opened. Capturing reset reason + boot count
     * before ble_init() so the boot marker entry has the cleanest context. */
    pmlog_init();

#if FIRMWARE_CLEAR_STORAGE_ON_BOOT
    DBG_WARN("Storage: clearing activity log on boot (bench flag)\n");
    storage_factory_reset();
    rtc_reset_for_factory_reset();
    activity.ms_active = 0;
    activity.ms_rest   = 0;
    activity.ms_total  = 0;
    lastRecordedHourIndex = 0;
#endif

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
static unsigned long last_power_audit_ms = 0;

static void log_power_audit(unsigned long now_ms) {
    long as = (long)(activity.ms_active / 1000u);
    long rs = (long)(activity.ms_rest   / 1000u);
    long ts = (long)(activity.ms_total  / 1000u);
    /* raw= is the SAADC count behind vbat= (internal VDDHDIV5). a2= is the
     * "back to basics" analogRead(A2) of the schematic-routed divider pin,
     * for cross-checking against the VDDHDIV5 path while diagnosing the
     * low-reading artifact. See #45 follow-up. */
    DBG_INFO("PWR-AUDIT: vbat=%umV raw=%u a2=%u LP=%d adv=%d conn=%d still_ms=%lu A=%lds R=%lds T=%lds\n",
             battery_read_mv(),
             battery_read_raw_count(),
             battery_read_a2_raw(),
             imu_is_low_power() ? 1 : 0,
             Bluefruit.Advertising.isRunning() ? 1 : 0,
             Bluefruit.connected() ? 1 : 0,
             (unsigned long)(now_ms - still_since_ms),
             as, rs, ts);
}

void loop() {
    pmlog_poll();
    rtc_check_and_write_hours();

    if (syncRequested && Bluefruit.connected()) {
        syncRequested = false;
        if (imu_is_low_power()) imu_exit_low_power();
        ble_execute_sync();
    }

    if (postmortemReadRequested && Bluefruit.connected()) {
        postmortemReadRequested = false;
        ble_send_postmortem();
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
        activity.is_active = false;
        activity.below_threshold_ms = ACTIVITY_REST_CONFIRM_MS;
        activity.ms_active = 0;
        activity.ms_rest   = 0;
        activity.ms_total  = 0;
        lastRecordedHourIndex = 0;
        syncState = SYNC_IDLE;
        const char *msg = "RST:OK";
        if (Bluefruit.connected()) {
            timeChar.notify((uint8_t *)msg, strlen(msg));
        }
        DBG_INFO("Factory reset complete\n");
    }

    if (imu_data_ready()) {
        float motion = 0.0f;
        imu_read_and_classify(&activity, &motion);

        if (imu_activity_is_active()) {
            still_since_ms = millis();
            if (imu_is_low_power()) imu_exit_low_power();
        } else if (!imu_is_low_power() &&
                   (millis() - still_since_ms >= IMU_STILL_ENTER_MS)) {
            imu_enter_low_power();
        }

        static unsigned long last_print = 0;
        if (millis() - last_print >= SENSOR_PRINT_INTERVAL_MS) {
            last_print = millis();
            long as = (long)(activity.ms_active / 1000u);
            long rs = (long)(activity.ms_rest / 1000u);
            long ts = (long)(activity.ms_total / 1000u);
            DBG_INFO("motion=%.2f low=%lums/%lums  %s%s  A=%lds R=%lds (%lds)\n",
                     motion,
                     (unsigned long)activity.below_threshold_ms,
                     (unsigned long)ACTIVITY_REST_CONFIRM_MS,
                     imu_activity_label(),
                     imu_is_low_power() ? " [LP]" : "",
                     as, rs, ts);
        }
    }

    /* Periodic power-audit log (gated by DEBUG_LEVEL >= INFO).  One line per
     * minute is enough to trend mV, time-in-LP, and BLE state without keeping
     * UART meaningfully busy. */
    {
        unsigned long now_ms = millis();
        if (now_ms - last_power_audit_ms >= POWER_AUDIT_LOG_INTERVAL_MS) {
            last_power_audit_ms = now_ms;
            log_power_audit(now_ms);
        }
    }

    power_idle_until_event();
}
