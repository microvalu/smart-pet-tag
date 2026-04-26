/*
 * config.h - Compile-time configuration for PET-TRACKER-ROM firmware
 */

#ifndef CONFIG_H
#define CONFIG_H

/* ── Firmware version ─────────────────────────────────────────────── */
#define FW_VERSION_MAJOR  2
#define FW_VERSION_MINOR  2
#define FW_VERSION_PATCH  0
#define FW_VERSION_STR    "2.2.0"

/* ── BLE ──────────────────────────────────────────────────────────── */
#define DEVICE_NAME_PREFIX "PET-"
#define DEVICE_NAME_LEN    9               /* "PET-XXXX" + NUL */
#define SERVICE_UUID_STR  "4B9131C3-C9C5-CC8F-9E45-B51F01C2AF4F"
#define DATA_UUID_STR     "A9261B36-07EA-F5B7-8846-E1363E48B5BE"
#define TIME_UUID_STR     "E2A895F0-C1B1-4A2E-8A5E-2B6E6B6B7B8B"

#define BLE_TX_POWER      0                /* dBm: -40,-20,-16,-12,-8,-4,0,+4 */

/* Connection parameter ranges (units of 1.25 ms) */
#define BLE_CONN_MIN_INTERVAL   24         /* 30 ms  */
#define BLE_CONN_MAX_INTERVAL   40         /* 50 ms  */
#define BLE_CONN_SLAVE_LATENCY  4          /* skip up to 4 events when idle */
#define BLE_CONN_SUP_TIMEOUT    400        /* 4 s supervision timeout */

/* ── MPU6050 hardware ─────────────────────────────────────────────── */
#define MPU_ADDR          0x68
/*
 * Pin mapping: Feather variant remaps Arduino pin numbers.
 * PCB GPIO P0.20 = Feather D28, P0.17 = Feather D29, P0.15 = Feather D24.
 * See variants/feather_nrf52840_express/variant.cpp g_ADigitalPinMap[].
 */
#define SDA_PIN           28               /* D28 → P0.20 → MPU6050 SDA */
#define SCL_PIN           29               /* D29 → P0.17 → MPU6050 SCL */
#define MPU_INT_PIN       24               /* D24 → P0.15 → MPU6050 INT */

#define MPU_PWR_REG       0x6B
#define MPU_ACCEL_REG     0x3B
#define MPU_WHO_AM_I_REG  0x75
#define MPU_WHO_AM_I_VAL  0x68
#define MPU_SMPLRT_DIV    0x19
#define MPU_INT_ENABLE    0x38
#define MPU_INT_STATUS    0x3A
#define MPU_CONFIG_REG    0x1A
#define MPU_ACCEL_CFG     0x1C
#define MPU_PWR_MGMT_2    0x6C
#define MPU_FIFO_EN       0x23
#define MPU_FIFO_COUNT_H  0x72
#define MPU_FIFO_R_W      0x74
#define MPU_USER_CTRL     0x6A
#define MPU_TEMP_REG      0x41             /* TEMP_OUT_H (followed by TEMP_OUT_L) */

#define ACCEL_SCALE       8192.0f          /* ±4 g range (default) */
#define GRAVITY_EMA_ALPHA 0.08f            /* smoother baseline tracking */

/* ── Sampling ────────────────────────────────────────────────────── */
#define IMU_SAMPLE_RATE_HZ   25            /* 25 Hz is plenty for pet activity */
#define IMU_SAMPLE_DIV       (uint8_t)((1000 / IMU_SAMPLE_RATE_HZ) - 1)
#define IMU_DLPF_MODE        3             /* ~44 Hz bandwidth, 4.9 ms delay */

/* ── Activity classification thresholds (in g) ────────────────────── */
#define TH_WALK           0.3f
#define TH_RUN            1.2f
#define TH_ROLL           0.8f
/* Wall-time low-motion before "sleeping" posture (was 50 samples @ 25 Hz ≈ 2 s). */
#define SLEEP_STILL_MS    2000U

/* MPU6050 cycle-mode effective rate when IMU_LP_WAKE_CTRL=0 (datasheet ~1.25 Hz). */
#ifndef IMU_CYCLE_SAMPLE_RATE_HZ
#define IMU_CYCLE_SAMPLE_RATE_HZ  1.25f
#endif

/* ── Step detection (windowed peak, dynamic threshold) ────────────── */
#define STEP_WINDOW_SAMPLES   (IMU_SAMPLE_RATE_HZ * 2)    /* 2-second sliding window for stable amplitude */
#define STEP_MAX_RATE_HZ      6                            /* walk ~3Hz, trot ~5Hz, capped at 6Hz */
#define STEP_MIN_SAMPLES      (IMU_SAMPLE_RATE_HZ / STEP_MAX_RATE_HZ)  /* debounce: 4 samples @ 25 Hz (160ms) */
#define STEP_AMP_GATE         0.5f                         /* min peak-to-peak g in window to count steps */

/* ── Temperature sentinel ────────────────────────────────────────── */
#define IMU_TEMP_ERROR        (-128)         /* returned on I2C read failure */

/* ── Battery monitoring ──────────────────────────────────────────── */
#define BATTERY_MV_OFFSET     2000         /* encoding baseline: 0 = 2.0V */
#define BATTERY_MV_SCALE      10           /* 10mV per step */
#define BATTERY_CRITICAL_MV   2400         /* below this: reduce activity to preserve sync */

/* ── Wall time scaling ─────────────────────────────────────────────
 *
 * After a 7-byte time sync, scaled unix is:
 *   s_sync_unix + (real_elapsed_ms × WALL_TIME_SPEEDUP) / 1000
 * WALL_TIME_SPEEDUP = 1  → real time (one stored hour per real UTC hour).
 * WALL_TIME_SPEEDUP = 3600 → each real second adds 3600 tag-seconds (~1 calendar
 *   hour index per second) for bench testing — same code path as production.
 * Real seconds per tag “hour”: 3600 / WALL_TIME_SPEEDUP.
 *
 * Build example: -DWALL_TIME_SPEEDUP=3600
 */
#ifndef WALL_TIME_SPEEDUP
#define WALL_TIME_SPEEDUP 1
#endif

/* ── Storage rollover bucket (tag-seconds) ───────────────────────────
 *
 * One record is persisted each time elapsed tag-time crosses this bucket.
 * - 3600 => hourly buckets (production default semantics)
 * - 60   => minute buckets (useful for fast bench verification)
 *
 * Real seconds per persisted record ≈ STORE_BUCKET_SECONDS / WALL_TIME_SPEEDUP.
 */
#ifndef STORE_BUCKET_SECONDS
#define STORE_BUCKET_SECONDS 3600UL
#endif

/* ── Calendar / RTC ───────────────────────────────────────────────── */
#define TICK_MS           1000UL
#define SECONDS_PER_MIN   60
#define MINUTES_PER_HOUR  60
#define HOURS_PER_DAY     24
#define MONTHS_PER_YEAR   12

/* ── Timing intervals ─────────────────────────────────────────────── */
#define LOOP_DELAY_MS            10
#define SENSOR_PRINT_INTERVAL_MS 2000UL
/* Pacing between BLE hour notifications during sync. Does not run when idle;
 * cost is a few 50ms delays while the radio is already active — negligible
 * next to connection TX; lowering it speeds sync, raising it marginally eases
 * the stack if notifies drop. */
#define SYNC_NOTIFY_DELAY_MS     50

/* ── Power management ─────────────────────────────────────────────── */
#define POWER_USE_SLEEP          true       /* use sd_app_evt_wait() in idle */
#define POWER_IMU_USE_INTERRUPT  true       /* wake MCU on MPU data-ready */
#define POWER_DC_DC_ENABLE       true       /* enable nRF52 DC-DC converter */

/* ── IMU low-power (stillness detection) ───────────────────────────
 * After this many ms below walk threshold, enter MPU cycle (LP) mode.
 * Shorter = faster path to ~1.25Hz samples & longer battery when idle;
 * too short can oscillate 25Hz↔LP if motion is borderline — 20s is a
 * practical default (was 30s). */
#define IMU_STILL_ENTER_MS       20000UL

/* Cycle-mode wake rate when LP: keep 0 for best battery (datasheet ~1.25Hz).
 * Values 1–3 step up to 5/20/40Hz — more wakes, more drain. */
#define IMU_LP_WAKE_CTRL         0

/* ── Debug ────────────────────────────────────────────────────────── */
#define DEBUG_LEVEL_NONE    0
#define DEBUG_LEVEL_ERROR   1
#define DEBUG_LEVEL_WARN    2
#define DEBUG_LEVEL_INFO    3
#define DEBUG_LEVEL_VERBOSE 4

/* Production default: ERROR. For live motion / RTC logs on serial:
 *   --build-property 'compiler.cpp.extra_flags=-DDEBUG_LEVEL=3' */
#ifndef DEBUG_LEVEL
#define DEBUG_LEVEL DEBUG_LEVEL_ERROR
#endif

/* ── BLE command bytes (written to time characteristic) ───────────── */
#define BLE_CMD_SYNC_REQUEST          0x01
#define BLE_CMD_CALIBRATE             0x04
#define BLE_CMD_FACTORY_RESET         0x05
#define BLE_TIME_SYNC_LEN             7
#define CALIBRATION_DURATION_MS       5000UL
#define CALIBRATION_PATH              "/calib.bin"

/* ── Storage ─────────────────────────────────────────────────────── */
#define HOUR_LOG_PATH        "/hours.bin"
#define LAST_SYNC_PATH       "/last_sync.bin"   /* 7 bytes: year(2) month day hour min sec */
#define STORAGE_BATCH_SIZE   8             /* records per flash read during sync */
#define STORAGE_MAX_RECORDS  1750          /* capacity cap: ~74 days @ 1 rec/hr; 24.5 KB of 28 KB flash */

#endif /* CONFIG_H */
