# MLP motion intelligence — product spec

The shipping product surface. Anything not described here is out of scope
for v1; check this file before adding any motion concept to firmware,
the wire, the database, or the UI.

## North star

A pet's daily motion is summarised by **one number** plus **two labels**:

- **Activity index** — a 0–100 scalar that answers *"how much did the
  pet move?"*
- **Active vs Rest** — the only two motion classes shown to the user.

Trend (today vs last week) and routine (when motion peaks across the
day) fall out of those two primitives. There is **no walk, no run, no
step count** anywhere in firmware, on the wire, or in the user-facing
app. Gait language is treated as elimination risk: if it shows up, it
gets cut, not extended.

## Activity index — canonical formula

Computed **on the device**, per hour, packed into the record:

```
index_h = round(active_sec_h * 100 / max(total_sec_h, 1))   // 0..100, uint8
```

Day score (computed in the app from the hours of that day):

```
day_score = round(sum(active_sec) * 100 / max(sum(total_sec), 1))
```

The on-device choice keeps the formula in one place: every screen
matches, and the app does not back-fill an index for legacy rows.

Edge cases:

- `total_sec == 0` (no samples logged for that hour) → `index = 0`.
- Partial hours (factory reset, first hour after time-sync) report the
  real `total_sec` (< 3600). The UI must key off `total_sec` for
  completeness, not "is hour 0..23".

## IMU classifier — binary

A single threshold drives the classifier:

```
motion = |‖a‖ - gravity_ema|        // EMA-smoothed gravity removal, in g
if (motion > TH_ACTIVE)  → state = ACTIVE
else                     → state = REST
```

Per-sample wall-time `dms` (derived from the effective sample rate) is
added to `ms_active` or `ms_rest`, and to `ms_total`. Stillness-driven
low-power mode keys off the same `motion <= TH_ACTIVE` band.

`TH_ACTIVE` defaults to **0.24 g** so light motion registers, including
from cycle (LP) mode.

No walk/run thresholds, no step detector, no per-axis turn counter on
the wire.

## Hour record v4 — on-wire layout (15 bytes, packed, little-endian)

```
offset  size  field         meaning
------  ----  ------------  ------------------------------------------------
   0     1B   version       = 4
   1     2B   year          uint16 LE, calendar year
   3     1B   month         1..12
   4     1B   day           1..31
   5     1B   hour          0..23
   6     2B   active_sec    uint16 LE, 0..3600 (wall seconds in ACTIVE)
   8     2B   rest_sec      uint16 LE, 0..3600 (wall seconds in REST)
  10     2B   total_sec     uint16 LE, 0..3600 (sample-weighted wall total)
  12     1B   index         uint8, 0..100 (active_sec*100/total_sec, clamp)
  13     1B   temperature   int8, °C (MPU6050 die temp; -128 = read error)
  14     1B   battery       uint8, 10 mV steps above 2.0 V (0 = unknown)
                            mv = 2000 + battery*10
```

`_Static_assert(sizeof(HourRecord) == 15, ...)` in
[hardware/firmware/types.h](../hardware/firmware/types.h) is the
firmware-side contract; the parser is in
[lib/services/hour_record_parser.dart](../lib/services/hour_record_parser.dart);
fixtures in
[test/protocol/hour_record_vectors.json](../test/protocol/hour_record_vectors.json).
Drift between firmware and app fails CI via
`hour_record_protocol_test.dart`.

Invariants the app may rely on:

- `active_sec + rest_sec ≤ total_sec ≤ 3600` (small drift from integer
  truncation is allowed; never overrun 3600).
- `index` is consistent with `active_sec / total_sec` to within ±1.
- An **end-of-sync marker** is a record of all-zero bytes (length 15);
  consumers detect it by `every byte == 0` before parsing fields.

## What is *not* in v4

- No `walk_sec`, `run_sec`, `sleep_sec`, `steps`. Gone from firmware
  state, the wire, the database, and the UI. Not stored in a "legacy"
  field "just in case".
- No `pos_changes` / turn counter on the wire. (May exist as a debug
  counter inside `ActivityState` for tuning, but does not ship.)
- No JSON sync path. The 15-byte binary record is the only wire shape.

## BLE protocol

- ROM tag service `4B9131C3-…` (canonical UUIDs in
  [hardware/firmware/config.h](../hardware/firmware/config.h) +
  [lib/config/ble_config.dart](../lib/config/ble_config.dart)).
- Data characteristic: NOTIFY, fixed length = `sizeof(HourRecord)` = 15.
- Time characteristic: WRITE for the 7-byte time-sync packet and the
  1-byte command bytes (`0x01` sync, `0x04` calibrate, `0x05` factory
  reset, `0x06` post-mortem).

Sync flow:

```
phone → tag : 7B  time sync (year LE, month, day, hour, minute, second)
phone → tag : 1B  0x01 sync request
tag   → app : 15B HourRecord, hourly, oldest first
tag   → app : 15B all-zero end marker
phone → tag : 7B  fresh time sync = ACK; tag clears /hours.bin
```

**Wall clock:** the seven bytes are the phone's **local** civil
date-time (`DateTime.now()` components on the app). The tag treats them
as authoritative calendar time; the app maps each record with
`DateTime(year, month, day, hour)` in the device's local timezone so
labels match what the user expects. No separate UTC field on the wire.

## Database

`activity_data` table at `DatabaseConfig.version = 10`:

```
activity_data:
  id, petId, timestamp,
  activeSec INTEGER NOT NULL,
  restSec   INTEGER NOT NULL,
  totalSec  INTEGER NOT NULL,
  activityIndex INTEGER NOT NULL,    -- 0..100
  temperature INTEGER, batteryMv INTEGER,
  syncedAt TEXT,
  UNIQUE(petId, timestamp)
```

Schema lives in
[lib/database/database_helper.dart](../lib/database/database_helper.dart);
`UNIQUE(petId, timestamp)` is the dedup contract for re-syncs. Any
schema change must bump `DatabaseConfig.version` and add an
`_upgradeTables` branch.

## App model

The Dart shape that mirrors a HourRecord lives in
[lib/models/activity_hour.dart](../lib/models/activity_hour.dart) — the
code is the source of truth.

Calling sites that need motion split use **only** active vs rest. No
`walk`, `run`, `steps`, `sleep` fields are exposed.
