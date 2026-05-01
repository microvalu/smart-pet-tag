# Glossary

Terms used throughout this repo. Each entry links to the file that owns
the concept (the source of truth) so you can jump there for detail
instead of grepping.

> When something here disagrees with the linked file, **the file wins** —
> file an issue or update this glossary.

---

## Product

### MLP — Minimum Lovable Product

The current product surface: one **activity index** (0–100), **Active vs
Rest** labels, **trend**, **routine**, and **device trust**. Walk, run,
step counter, and sleep concepts are deliberately out. Source of truth:
[docs/mlp-spec.md](mlp-spec.md) and the plan in
[.cursor/plans/mlp_motion_intelligence_e4b8c0d1.plan.md](../.cursor/plans/mlp_motion_intelligence_e4b8c0d1.plan.md).

### Activity index

A single 0–100 scalar describing "how much the pet moved this hour".
Computed on-device as `round(active_sec * 100 / total_sec)`. Read
verbatim by the app — never recomputed in Dart, to keep one source of
truth. See `activity_index` in
[hardware/firmware/types.h](../hardware/firmware/types.h) and `activityIndex`
in [lib/services/hour_record_parser.dart](../lib/services/hour_record_parser.dart).

### Active vs Rest

The MLP motion classifier. Binary: motion above `TH_ACTIVE` (0.3 g)
counts toward `ms_active`; otherwise `ms_rest` after a confirmation
window of `ACTIVITY_REST_CONFIRM_MS` (3 s). No walk/run sub-buckets.
See [hardware/firmware/imu.cpp](../hardware/firmware/imu.cpp) and
`config.h`.

### Trend / routine

UI concepts. **Trend** = activity index this period vs the previous
period (e.g. last 7 days). **Routine** = aggregating index by
hour-of-day to show *when* the pet tends to be active. Both are app-side
analytics; firmware doesn't compute them.

### Device trust

Catch-all for the UX around sync freshness, last-sync timestamps, empty
states, and battery. The app is "trustworthy" when these honestly
reflect device state. See `lib/services/auto_sync_service.dart` and
`lib/screens/`.

---

## Tag (firmware)

### PET-TRACKER-ROM

The firmware product name. Current version is
[`FW_VERSION_STR`](../hardware/firmware/config.h) `3.0.0` (MLP). Advertised
BLE name is `PET-XXXX` where `XXXX` is a 16-bit hash of the nRF52
factory device ID.

### nRF52840

The MCU. Adafruit Bluefruit Arduino BSP; Nordic SoftDevice S140 stack.

### MPU6050

The IMU (accelerometer + gyro). I2C address `0x68`. Sampled at 25 Hz in
normal mode, ~1.25 Hz in cycle / low-power mode.

### LittleFS

Flash filesystem on the nRF52 internal flash. Stores `/hours.bin`
(activity records, max `STORAGE_MAX_RECORDS = 1750`), `/last_sync.bin`
(7-byte anchor), `/calib.bin` (gyro calibration).

### Bluefruit

Adafruit's Arduino-flavored wrapper around the Nordic SoftDevice. Defines
`Bluefruit.Periph`, `BLECharacteristic`, `BLEDis`, etc.

### Board profile

Compile-time selection between
**`BOARD_PROFILE_FEATHER`** (default; the dev kit) and
**`BOARD_PROFILE_CUSTOM_PCB`** (the production board). Differs in pin
mapping, battery-sense path, and DC-DC default. Override with
`-DBOARD_PROFILE=BOARD_PROFILE_CUSTOM_PCB`. See
[hardware/firmware/config.h](../hardware/firmware/config.h).

### LP / cycle mode

The MPU6050's low-power cycle mode. After
`IMU_STILL_ENTER_MS` (12 s) of stillness, firmware calls
`imu_enter_low_power` to drop sample rate to ~1.25 Hz. Any motion
re-wakes via `imu_exit_low_power`. See `imu.cpp` for the wake-init
sequence — wake **must** restore sample rate, DLPF, and accel range.

---

## Wire protocol

### `HourRecord` v4

The 15-byte hourly summary the tag sends per hour during sync. Layout
defined once in [hardware/firmware/types.h](../hardware/firmware/types.h),
mirrored in
[lib/services/hour_record_parser.dart](../lib/services/hour_record_parser.dart),
locked by golden vectors in
[test/protocol/hour_record_vectors.json](../test/protocol/hour_record_vectors.json).
Byte-for-byte mismatch between any of these is a P0 contract drift.

### End marker

A 15-byte all-zero record the tag sends after the last real record.
Signals "sync data complete" on the data characteristic.
`HourRecordParser.isEndMarkerBytes` recognizes it; firmware writes it via
`memset(&end, 0, sizeof(end))` in `ble_execute_sync`.

### Time-sync packet

The 7-byte packet `[year LE u16, month, day, hour, minute, second]`
written by the phone to the time characteristic. Two purposes:

1. **Anchor** the tag's wall clock when first connected.
2. **ACK** at the end of sync — re-sending the time after the end marker
   is what tells the tag to clear `/hours.bin`. See `BLE_TIME_SYNC_LEN`
   in `config.h` and `BleService.syncTimeToTag` /
   `on_time_write`.

### Sync handshake

The full sequence:

```text
phone ──▶ enable notify on data char
phone ──▶ subscribe to onValueReceived
phone ──▶ 7B time          ┐ first time-sync writes anchor
                            │
phone ──▶ 0x01 (sync req)  ─┘
tag   ──▶ 15B record × N
tag   ──▶ 15B end marker (all zeros)
phone ──▶ 7B time           ─ ACK; firmware clears /hours.bin
```

Owned by `BleService.performRomSync` (app) and `ble_execute_sync` /
`on_time_write` (firmware). Reordering or skipping a step risks **silent
data loss** — the tag never clears storage, then overruns `STORAGE_MAX_RECORDS`.

### Command bytes

Single-byte writes to the time characteristic that aren't a 7-byte time
sync:

| Byte   | Meaning                  | Constant                  |
| ------ | ------------------------ | ------------------------- |
| `0x01` | Sync request             | `BLE_CMD_SYNC_REQUEST`    |
| `0x04` | Calibrate (5 s)          | `BLE_CMD_CALIBRATE`       |
| `0x05` | Factory reset            | `BLE_CMD_FACTORY_RESET`   |

Tag responds via notifications on the same characteristic with ASCII
strings: `CAL:OK`, `CAL:FAIL`, `RST:OK`.

### `WALL_TIME_SPEEDUP`

Firmware-only compile flag in
[hardware/firmware/config.h](../hardware/firmware/config.h). Multiplies
real elapsed milliseconds when computing scaled tag-time, so a bench
build can do `-DWALL_TIME_SPEEDUP=3600` and roll one stored hour per
real second. **The app must never reference this** — it receives
already-resolved real time.

### Store bucket / `STORE_BUCKET_SECONDS`

Tag-time period that triggers one persisted record. Production default
is `3600` (one record per real hour). Bench builds use `60` (one record
per minute) when paired with `WALL_TIME_SPEEDUP=3600`. See `rtc.cpp`.

### Anchor (sync point)

The moment the tag receives a 7-byte time write. The tag stores it as
both an in-memory `s_sync_unix` and on flash as `/last_sync.bin`. All
record timestamps are computed as
`anchor_unix + scaled_elapsed_since_anchor`. After power cycle, firmware
loads the last anchor from flash on boot — see `setup()` in
`firmware.ino`.

---

## App side (Flutter)

### `BleService`

Singleton owning the BLE connection, scan, sync handshake, time sync,
and command bytes. Streams: `activityDataStream`,
`connectionStateStream`, `scanResultsStream`, `syncProgressStream`,
`tagDataDebugStream`. See
[lib/services/ble_service.dart](../lib/services/ble_service.dart).

### `AutoSyncService`

Foreground orchestrator. Periodically scans
(`autoSyncScanInterval = 1 min`), connects to known calibrated tags, and
runs `BleService.performRomSync`. Re-entrancy via `_running` /
`_syncing`. Per-tag cooldown of `autoSyncCooldown = 30 min` — but the
cooldown only sets when records were actually received (see
`_connectAndSync`), so a fresh anchor that returned 0 records is
re-attempted next interval. See
[lib/services/auto_sync_service.dart](../lib/services/auto_sync_service.dart).

### Calibration

A 5 s gyro-baseline capture used to subtract resting bias from motion
classification. Stored on the tag in `/calib.bin`. Triggered by command
`0x04`; result returned via `CAL:OK` / `CAL:FAIL` notification on the
time characteristic. See `imu_calibrate` (firmware) and
`BleService.requestImuCalibration` (app).

### Schema v10

The current SQLite database version. MLP shape:
`activity_data(petId, timestamp, activeSec, restSec, totalSec,
activityIndex, temperature, batteryMv, syncedAt)` with
`UNIQUE(petId, timestamp)`. See
[lib/config/database_config.dart](../lib/config/database_config.dart) and
[lib/database/database_helper.dart](../lib/database/database_helper.dart).

---

## Power

### VBAT

Battery voltage. Read either via the nRF internal VDD ADC (Feather
profile) or via an external divider on `BATTERY_SENSE_PIN` (custom PCB),
encoded over the wire as 10 mV steps above 2.0 V (so `0` = 2000 mV,
`50` = 2500 mV). Decoded as `2000 + battery * 10` in
[lib/services/hour_record_parser.dart](../lib/services/hour_record_parser.dart)
(`batteryMv` getter).

### DC-DC

The nRF52840's on-chip DC-DC converter. Saves power vs. the LDO when
the supply network is properly matched. Default **OFF** on the custom
PCB until the DCC/DCCH/VDDH layout is bench-validated — see the comment
above `POWER_DC_DC_ENABLE` in `config.h`.

### Critical battery

`BATTERY_CRITICAL_MV = 2400`. Below this the firmware is expected to
reduce non-essential activity to preserve sync capability. Tracking
items in [hardware/firmware/POWER_TODO.md](../hardware/firmware/POWER_TODO.md).

---

## Process / agents

### `AGENTS.md`

Markdown files, one per major directory, that give an AI agent scoped
guardrails when editing inside that subtree. Root file is
[AGENTS.md](../AGENTS.md); see the catalog there for the full list.

### Cursor rule (`.mdc`)

A YAML-front-matter markdown file under `.cursor/rules/` that Cursor
auto-attaches to a session based on globs or `alwaysApply`. Repo-wide
hard contracts live in
[.cursor/rules/contracts.mdc](../.cursor/rules/contracts.mdc).

### Bug-finder

The twice-weekly Cursor agent that scans the repo for real correctness bugs
and contract drift. Read-only on the working tree; opens deduped
GitHub issues. Operator's manual:
[docs/bug-finder/README.md](bug-finder/README.md).

### Plan

A markdown file under `.cursor/plans/` with YAML frontmatter (`name`,
`overview`, `todos[]`, `isProject`) that captures a multi-step task.
Local to the developer (gitignored).
