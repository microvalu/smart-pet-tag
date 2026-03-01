/*
 * config.h - Compile-time configuration for PET-TRACKER-ROM firmware
 */

#ifndef CONFIG_H
#define CONFIG_H

/* ── Firmware version ─────────────────────────────────────────────── */
#define FW_VERSION_MAJOR  2
#define FW_VERSION_MINOR  0
#define FW_VERSION_PATCH  0
#define FW_VERSION_STR    "2.0.0"

/* ── BLE ──────────────────────────────────────────────────────────── */
#define DEVICE_NAME       "PET-TRACKER-ROM"
#define SERVICE_UUID_STR  "4B9131C3-C9C5-CC8F-9E45-B51F01C2AF4F"
#define DATA_UUID_STR     "A9261B36-07EA-F5B7-8846-E1363E48B5BE"
#define TIME_UUID_STR     "E2A895F0-C1B1-4A2E-8A5E-2B6E6B6B7B8B"

/* ── MPU6050 hardware ─────────────────────────────────────────────── */
#define MPU_ADDR          0x68
#define SDA_PIN           20
#define SCL_PIN           17
#define MPU_PWR_REG       0x6B
#define MPU_ACCEL_REG     0x3B
#define MPU_WHO_AM_I_REG  0x75
#define MPU_WHO_AM_I_VAL  0x68
#define ACCEL_SCALE       8192.0f
#define GRAVITY_EMA_ALPHA 0.1f

/* ── Activity classification thresholds (in g) ────────────────────── */
#define TH_WALK           0.3f
#define TH_RUN            1.2f
#define TH_ROLL           0.8f
#define SLEEP_SAMPLE_CNT  50
#define MAX_TURNOVER_VAL  3

/* ── Test / production mode ───────────────────────────────────────── */
#define TEST_MODE         true
#define TEST_HOUR_MS      1000UL
#define REAL_HOUR_MS      3600000UL

/* ── Calendar / RTC ───────────────────────────────────────────────── */
#define TICK_MS           1000UL
#define SECONDS_PER_MIN   60
#define MINUTES_PER_HOUR  60
#define HOURS_PER_DAY     24
#define MONTHS_PER_YEAR   12

/* ── Timing intervals ─────────────────────────────────────────────── */
#define LOOP_DELAY_MS            10
#define REALTIME_INTERVAL_MS     200UL
#define SENSOR_PRINT_INTERVAL_MS 1000UL
#define SYNC_NOTIFY_DELAY_MS     100

/* ── Debug ────────────────────────────────────────────────────────── */
#define DEBUG_LEVEL_NONE    0
#define DEBUG_LEVEL_ERROR   1
#define DEBUG_LEVEL_WARN    2
#define DEBUG_LEVEL_INFO    3
#define DEBUG_LEVEL_VERBOSE 4

#ifndef DEBUG_LEVEL
#define DEBUG_LEVEL DEBUG_LEVEL_INFO
#endif

/* ── BLE command bytes (written to time characteristic) ───────────── */
#define BLE_CMD_SYNC_REQUEST          0x01
#define BLE_CMD_REALTIME_ON           0x02
#define BLE_CMD_REALTIME_OFF          0x03
#define BLE_CMD_REALTIME_ON_ASCII     '2'
#define BLE_CMD_REALTIME_OFF_ASCII    '3'
#define BLE_TIME_SYNC_LEN             7

/* ── Storage ─────────────────────────────────────────────────────── */
#define HOUR_LOG_PATH     "/hours.bin"

#endif /* CONFIG_H */
