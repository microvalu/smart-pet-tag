/*
 * config.h - Compile-time configuration for PET-TRACKER-ROM firmware
 */

#ifndef CONFIG_H
#define CONFIG_H

/* ── Firmware version ─────────────────────────────────────────────── */
#define FW_VERSION_MAJOR  3
#define FW_VERSION_MINOR  0
#define FW_VERSION_PATCH  3
#define FW_VERSION_STR    "3.0.3"

/* ── BLE ──────────────────────────────────────────────────────────── */
#define DEVICE_NAME_PREFIX "PET-"
#define DEVICE_NAME_LEN    9               /* "PET-XXXX" + NUL */
#define SERVICE_UUID_STR  "4B9131C3-C9C5-CC8F-9E45-B51F01C2AF4F"
#define DATA_UUID_STR     "A9261B36-07EA-F5B7-8846-E1363E48B5BE"
#define TIME_UUID_STR     "E2A895F0-C1B1-4A2E-8A5E-2B6E6B6B7B8B"

#ifndef BLE_TX_POWER
#define BLE_TX_POWER      (-4)             /* dBm: -40,-20,-16,-12,-8,-4,0,+4 */
#endif

/* Connection parameter ranges (units of 1.25 ms).
 * Wider max interval and higher slave latency let the radio sleep longer
 * when the link is idle (e.g. after a sync ACK while the phone keeps the
 * connection up). Up to ~600 ms perceived latency on the phone side. */
#define BLE_CONN_MIN_INTERVAL   24         /* 30 ms  */
#define BLE_CONN_MAX_INTERVAL   60         /* 75 ms  */
#define BLE_CONN_SLAVE_LATENCY  8          /* skip up to 8 events when idle */
#define BLE_CONN_SUP_TIMEOUT    400        /* 4 s supervision timeout */

/* Advertising windows (seconds).  Fast advertising is only useful while a
 * phone is actively trying to discover the tag — keep it short to avoid
 * burning battery when the user is not nearby. */
#ifndef BLE_ADV_FAST_TIMEOUT_S
#define BLE_ADV_FAST_TIMEOUT_S  10
#endif

/* ── Board profile / Arduino pin mapping ──────────────────────────── */
/*
 * The schematic names physical nRF GPIOs (P0.xx). The Adafruit nRF52 Arduino
 * BSP APIs take Arduino pin numbers, which the selected variant maps to
 * physical GPIOs. The Feather dev-board profile uses the Feather remap; the
 * custom PCB profile follows the board designer's bring-up sketch for the
 * pca10056/nRF52840 DK-style bootloader.
 *
 * Build for the custom PCB with:
 *   -DBOARD_PROFILE=BOARD_PROFILE_CUSTOM_PCB
 *
 * If a future custom BSP maps Arduino pins differently, override the *_PIN
 * values at build time rather than changing the physical schematic comments.
 */
#define BOARD_PROFILE_FEATHER     1
#define BOARD_PROFILE_CUSTOM_PCB  2

#ifndef BOARD_PROFILE
#define BOARD_PROFILE BOARD_PROFILE_FEATHER
#endif

#define BATTERY_MONITOR_INTERNAL_VDD  1
#define BATTERY_MONITOR_ADC_DIVIDER   2

#define FEATHER_SDA_PIN      28            /* Feather D28 → P0.20 */
#define FEATHER_SCL_PIN      29            /* Feather D29 → P0.17 */
#define FEATHER_MPU_INT_PIN  24            /* Feather D24 → P0.15 */
#define FEATHER_LED1_PIN     0             /* Feather D0  → P0.25 */

#define CUSTOM_PCB_SDA_PIN            17   /* Engineer bring-up sketch: SDA */
#define CUSTOM_PCB_SCL_PIN            20   /* Engineer bring-up sketch: SCL */
#define CUSTOM_PCB_MPU_INT_PIN        15   /* Schematic MP_INT, verify on board */
#define CUSTOM_PCB_LED1_PIN           32   /* Engineer bring-up sketch: LED */
#define CUSTOM_PCB_BOOT_PIN           13   /* Schematic BOOT, verify on board */
/* Battery-sense pin: schematic 2026-04-28 routes the R14/R15 divider midpoint
 * to P0.24 — which is NOT a SAADC channel on nRF52840 (the only SAADC AINs
 * are P0.02-05 and P0.28-31). Bench test confirmed: analogRead(24) does
 * not reach the divider; the SAADC mux falls back to a default channel and
 * returns floating-noise counts (~73) that our divider math scaled into a
 * meaningless ~280 mV. So firmware reads VDDH internally via
 * analogReadVDDHDIV5() instead — see battery_read_mv() in power.cpp. The
 * define below is documentation-only; nothing in firmware actually calls
 * analogRead(BATTERY_SENSE_PIN) anymore. The proper hardware fix is an
 * ECO to re-route R15's midpoint to a SAADC pin (e.g. P0.28). */
#define CUSTOM_PCB_BATTERY_SENSE_PIN  24   /* schematic R15 midpoint → P0.24 (unused; see power.cpp) */

#if BOARD_PROFILE == BOARD_PROFILE_FEATHER
#ifndef SDA_PIN
#define SDA_PIN           FEATHER_SDA_PIN
#endif
#ifndef SCL_PIN
#define SCL_PIN           FEATHER_SCL_PIN
#endif
#ifndef MPU_INT_PIN
#define MPU_INT_PIN       FEATHER_MPU_INT_PIN
#endif
#ifndef LED1_PIN
#define LED1_PIN          FEATHER_LED1_PIN
#endif
#ifndef BATTERY_MONITOR_MODE
#define BATTERY_MONITOR_MODE BATTERY_MONITOR_INTERNAL_VDD
#endif
#elif BOARD_PROFILE == BOARD_PROFILE_CUSTOM_PCB
#ifndef SDA_PIN
#define SDA_PIN           CUSTOM_PCB_SDA_PIN
#endif
#ifndef SCL_PIN
#define SCL_PIN           CUSTOM_PCB_SCL_PIN
#endif
#ifndef MPU_INT_PIN
#define MPU_INT_PIN       CUSTOM_PCB_MPU_INT_PIN
#endif
#ifndef LED1_PIN
#define LED1_PIN          CUSTOM_PCB_LED1_PIN
#endif
#ifndef BOOT_PIN
#define BOOT_PIN          CUSTOM_PCB_BOOT_PIN
#endif
#ifndef BATTERY_SENSE_PIN
#define BATTERY_SENSE_PIN CUSTOM_PCB_BATTERY_SENSE_PIN
#endif
#ifndef BATTERY_MONITOR_MODE
#define BATTERY_MONITOR_MODE BATTERY_MONITOR_ADC_DIVIDER
#endif
/* Keep the custom-PCB default on the LDO until the nRF52840 DC-DC network is
 * verified against the Nordic reference design and populated BOM. Field
 * bring-up showed BLE advertising works with DC-DC disabled and fails when it
 * is enabled, so only opt in with -DPOWER_DC_DC_ENABLE=true after hardware
 * validation of DCC/DCCH/VDDH L/C values and layout. */
#ifndef POWER_DC_DC_ENABLE
#define POWER_DC_DC_ENABLE false
#endif
#else
#error "Unknown BOARD_PROFILE"
#endif

/* ── MPU6050 hardware ─────────────────────────────────────────────── */
#define MPU_ADDR          0x68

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

/* ── Activity classification (in g) ────────────────────────────────
 *
 * MLP classifier is binary: motion above TH_ACTIVE → ACTIVE, otherwise REST.
 * No walk/run separation, no step detector — see docs/mlp-spec.md.
 */
#define TH_ACTIVE         0.24f

/* Low-power (cycle mode) ~1.25 Hz undersamples motion.  Count recent samples
 * with motion > TH_LP_SAMPLE_G; if at least three of the last five
 * (>= TH_LP_INTEGRATION_MIN_ABOVE; default 3), declare instant-active. */
#ifndef TH_LP_SAMPLE_G
#define TH_LP_SAMPLE_G    0.1f
#endif
#ifndef TH_LP_INTEGRATION_SAMPLES
#define TH_LP_INTEGRATION_SAMPLES  5
#endif
#ifndef TH_LP_INTEGRATION_MIN_ABOVE
#define TH_LP_INTEGRATION_MIN_ABOVE 3
#endif

/* Activity classification is intentionally asymmetric:
 * - Any sample above TH_ACTIVE immediately marks Active.
 * - Rest is accepted only after motion stays below TH_ACTIVE for a continuous
 *   real-time window, preventing brief pauses from splitting an active burst.
 */
#ifndef ACTIVITY_REST_CONFIRM_MS
#define ACTIVITY_REST_CONFIRM_MS 3000UL
#endif
#ifndef ACTIVITY_COUNTER_MAX_SAMPLE_MS
#define ACTIVITY_COUNTER_MAX_SAMPLE_MS 5000UL
#endif

/* MPU6050 cycle-mode effective rate when IMU_LP_WAKE_CTRL=0 (datasheet ~1.25 Hz). */
#ifndef IMU_CYCLE_SAMPLE_RATE_HZ
#define IMU_CYCLE_SAMPLE_RATE_HZ  1.25f
#endif

/* ── Temperature sentinel ────────────────────────────────────────── */
#define IMU_TEMP_ERROR        (-128)         /* returned on I2C read failure */

/* ── Battery monitoring ──────────────────────────────────────────── */
#define BATTERY_MV_OFFSET     2000         /* encoding baseline: 0 = 2.0V */
#define BATTERY_MV_SCALE      10           /* 10mV per step */
#define BATTERY_CRITICAL_MV   2400         /* below this: reduce activity to preserve sync */

/* Below this voltage the SoC's REG0 cannot keep VDD up — so any sample
 * reporting less must be a SAADC artifact (high-impedance VDDH/5 source
 * not yet settled, first-sample-after-enable, etc.) rather than the real
 * cell state. battery_read_encoded() and the on_connect blebas write
 * substitute BATTERY_ENCODED_UNKNOWN (0xFF) for these reads so the app
 * can render "--%" instead of a misleading "0 %". CR2477 useful range
 * starts at ~2 V; anything below 1.7 V on a running tag is noise. #45. */
#define BATTERY_MV_ARTIFACT_THRESHOLD  1700
#define BATTERY_ENCODED_UNKNOWN        255   /* 0xFF — wire-format sentinel */
#define BATTERY_PCT_UNKNOWN            255   /* same byte for blebas */

/* Custom PCB: the board designer's bring-up sketch reads battery on A2.
 * Keep the schematic divider estimate as the starting scale, then fine-tune
 * BATTERY_ADC_CAL_MV after comparing firmware against a multimeter.
 */
#define BATTERY_DIVIDER_TOP_OHMS     1000UL
#define BATTERY_DIVIDER_BOTTOM_OHMS  300UL
#define BATTERY_ADC_REF_MV           3600UL
#define BATTERY_ADC_RESOLUTION_BITS  12
#define BATTERY_ADC_MAX_COUNT        4095UL
#ifndef BATTERY_ADC_CAL_MV
#define BATTERY_ADC_CAL_MV           0
#endif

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
/* Power-audit log cadence. One DBG_INFO line per minute is plenty to trend
 * battery mV and time-in-LP without keeping UART meaningfully busy. */
#ifndef POWER_AUDIT_LOG_INTERVAL_MS
#define POWER_AUDIT_LOG_INTERVAL_MS 60000UL
#endif
/* Pacing between BLE hour notifications during sync. Does not run when idle;
 * cost is a few 50ms delays while the radio is already active — negligible
 * next to connection TX; lowering it speeds sync, raising it marginally eases
 * the stack if notifies drop. */
#define SYNC_NOTIFY_DELAY_MS     50

/* ── Power management ─────────────────────────────────────────────── */
#ifndef POWER_USE_SLEEP
#define POWER_USE_SLEEP          true       /* use sd_app_evt_wait() in idle */
#endif
#ifndef POWER_IMU_USE_INTERRUPT
#define POWER_IMU_USE_INTERRUPT  true       /* wake MCU on MPU data-ready */
#endif
#ifndef POWER_DC_DC_ENABLE
#define POWER_DC_DC_ENABLE       true       /* enable nRF52 DC-DC converter */
#endif

/* ── IMU low-power (stillness detection) ───────────────────────────
 * After this many ms below walk threshold, enter MPU cycle (LP) mode.
 * Shorter = faster path to ~1.25Hz samples & longer battery when idle;
 * too short can oscillate 25Hz↔LP if motion is borderline.  12s is the
 * current production default (was 20s, originally 30s). */
#ifndef IMU_STILL_ENTER_MS
#define IMU_STILL_ENTER_MS       12000UL
#endif

/* Cycle-mode wake rate when LP: keep 0 for best battery (datasheet ~1.25Hz).
 * Values 1–3 step up to 5/20/40Hz — more wakes, more drain. */
#define IMU_LP_WAKE_CTRL         0

/* ── Debug ────────────────────────────────────────────────────────── */
#define DEBUG_LEVEL_NONE    0
#define DEBUG_LEVEL_ERROR   1
#define DEBUG_LEVEL_WARN    2
#define DEBUG_LEVEL_INFO    3
#define DEBUG_LEVEL_VERBOSE 4

/* Default: UART DBG_* off except errors. Bench: -DDEBUG_LEVEL=3 (INFO). */
#ifndef DEBUG_LEVEL
#define DEBUG_LEVEL DEBUG_LEVEL_ERROR
#endif

/* ── BLE command bytes (written to time characteristic) ───────────── */
#define BLE_CMD_SYNC_REQUEST          0x01
#define BLE_CMD_CALIBRATE             0x04
#define BLE_CMD_FACTORY_RESET         0x05
#define BLE_CMD_READ_POSTMORTEM       0x06
#define BLE_TIME_SYNC_LEN             7
#define CALIBRATION_DURATION_MS       5000UL
#define CALIBRATION_PATH              "/calib.bin"

/* ── Post-mortem log (#26 field forensics) ─────────────────────────
 * Persistent ring of recent firmware INFO lines, kept in LittleFS so it
 * survives the battery-pull recovery cycle that's the only known #26
 * unwedge path. App reads via BLE_CMD_READ_POSTMORTEM (0x06) on the next
 * sync. See docs/postmortem-log-design.md for the full design rationale.
 *
 * Set false (`-DPOSTMORTEM_ENABLE=false`) to compile out for an absolute-
 * lowest-power production cut; the macros become no-ops and the flash
 * file is never touched.
 */
#ifndef POSTMORTEM_ENABLE
#define POSTMORTEM_ENABLE             true
#endif

/* File path; sibling of /hours.bin, /last_sync.bin, /calib.bin. */
#define POSTMORTEM_PATH               "/postmortem.log"

/* File-format magic + version. Header layout in postmortem.cpp. Do not
 * change without bumping POSTMORTEM_VERSION and updating the app parser. */
#define POSTMORTEM_MAGIC              0x504D4C47UL    /* 'GLPM' little-endian */
#define POSTMORTEM_VERSION            1

/* Each ring entry is fixed-size: 8B timestamps + 2B flags/len + 54B msg.
 * Power of 2 for the BLE notify chunking; matches the design doc. */
#define POSTMORTEM_ENTRY_SIZE         64
#define POSTMORTEM_ENTRY_MSG_MAX      54

/* Ring capacity (entries). 60 × 64 + 16-byte header = 3 856 B (~4 KB).
 *
 * Hard ceiling: Adafruit BSP's LittleFS partition is 7×4096 = 28 KB total
 * (InternalFileSystem.cpp: LFS_FLASH_TOTAL_SIZE) and /hours.bin reserves
 * up to ~24.5 KB (STORAGE_MAX_RECORDS=1750 × HOUR_RECORD_SIZE=15). That
 * leaves ~3 KB for everything else after LittleFS metadata. A larger
 * ring means pmlog_create_fresh() fails to pre-allocate, s_initialized
 * stays false, and the BLE 0x06 retrieval streams 0 bytes — the v1 bug
 * we hit on the bench. Keep this such that
 *   (N×64 + 16) + (STORAGE_MAX_RECORDS×15) + ~2 KB margin <= 28 KB.
 *
 * 60 entries holds ~1 h of typical-cadence context (heartbeat 1/min +
 * state-transition lines). Enough for #26's 2 h hang signature if we
 * capture from failure backwards; not enough for the full pre-failure
 * history. v2 should move the ring to a dedicated flash region outside
 * LittleFS to escape this constraint. */
#ifndef POSTMORTEM_RING_CAPACITY
#define POSTMORTEM_RING_CAPACITY      60
#endif

/* RAM front-buffer entries. Flushed to flash in batch when full or after
 * POSTMORTEM_FLUSH_INTERVAL_MS, whichever fires first. Sixteen × 64 B = 1 KB. */
#ifndef POSTMORTEM_RAM_ENTRIES
#define POSTMORTEM_RAM_ENTRIES        16
#endif

/* Wall-clock cadence for periodic flushes. ~5 min keeps battery cost
 * bounded (~0.003%/day) without leaving too much in volatile RAM. */
#ifndef POSTMORTEM_FLUSH_INTERVAL_MS
#define POSTMORTEM_FLUSH_INTERVAL_MS  300000UL
#endif

/* "ALIVE t=... loops=... lp=... adv=... conn=..." heartbeat cadence.
 * One-per-minute is cheap, gives a visible silence-gap signature on
 * hang. Drop to 10 s for active debugging via -D override. */
#ifndef POSTMORTEM_HEARTBEAT_MS
#define POSTMORTEM_HEARTBEAT_MS       60000UL
#endif

/* Entry flag bits (postmortem.cpp). */
#define POSTMORTEM_FLAG_PRE_FAULT     0x01    /* written from fault handler */
#define POSTMORTEM_FLAG_BOOT_MARKER   0x02    /* first entry after boot */

/* ── Storage ─────────────────────────────────────────────────────── */
#define HOUR_LOG_PATH        "/hours.bin"
#define LAST_SYNC_PATH       "/last_sync.bin"   /* 7 bytes: year(2) month day hour min sec */
#define STORAGE_BATCH_SIZE   8             /* records per flash read during sync */
#define STORAGE_MAX_RECORDS  1750          /* capacity cap: ~74 days @ 1 rec/hr; 24.5 KB of 28 KB flash */

/* Bench-only escape hatch: build once with -DFIRMWARE_CLEAR_STORAGE_ON_BOOT=true
 * to erase activity records + last sync after mounting LittleFS. Calibration is
 * preserved. Reflash without this flag immediately after the wipe. */
#ifndef FIRMWARE_CLEAR_STORAGE_ON_BOOT
#define FIRMWARE_CLEAR_STORAGE_ON_BOOT false
#endif

/* Bigger escape hatch: build once with -DFIRMWARE_FORMAT_FS_ON_BOOT=true to
 * unconditionally `format()` the LittleFS partition BEFORE any mount attempt
 * — recovers from states the regular mount-fail-then-format path can't
 * (corrupt superblock, partial erase from interrupted write, version
 * mismatch after a layout change). Wipes EVERYTHING: activity log, last
 * sync, IMU calibration, post-mortem ring. Reflash without this flag
 * immediately after the wipe and re-run IMU calibration. */
#ifndef FIRMWARE_FORMAT_FS_ON_BOOT
#define FIRMWARE_FORMAT_FS_ON_BOOT false
#endif

#endif /* CONFIG_H */
