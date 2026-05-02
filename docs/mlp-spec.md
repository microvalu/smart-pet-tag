## MLP motion intelligence — reconstruction spec

This is the one-page contract for the **MLP motion intelligence** rebuild
(see `.cursor/plans/mlp_motion_intelligence_e4b8c0d1.plan.md`). Anything not
in this spec is out of scope for v1.

### North star

A pet's daily motion is summarised by **one number** plus **two labels**:

- **Activity index** — a 0-100 scalar that answers *"how much did the pet move?"*
- **Active vs Rest** — the only two motion classes shown to the user.

Trend (today vs last week) and routine (when motion peaks across the day)
fall out of those two primitives. There is **no walk, no run, no step
count** anywhere in the firmware, on the wire, or in the user-facing app.
Gait language is treated as **elimination risk**: if it shows up, it gets
cut, not extended.

### Activity index — the canonical formula

The index is computed **on the device**, per-hour, packed into the record:

```
index_h = round(active_sec_h * 100 / max(total_sec_h, 1))   // 0..100, uint8
```

Day score (computed in the app from the hours of that day):

```
day_score = round(sum(active_sec) * 100 / max(sum(total_sec), 1))
```

Why on device: the formula source-of-truth is one place, every screen
matches, and the app does not have to back-fill an index for legacy rows
in DB migration — it just stores what the tag sent.

Edge cases:

- `total_sec == 0` (no samples logged for that hour) → `index = 0`.
- Partial hours (factory reset, first hour after time sync) report the
  real `total_sec` (< 3600) and the index is over that real total. The UI
  must therefore key off `total_sec` for completeness, not "is hour 0..23".

### IMU classifier — binary

The accelerometer drives a **single threshold** classifier:

```
motion = |‖a‖ - gravity_ema|        // EMA-smoothed gravity removal, in g
if (motion > TH_ACTIVE)  → state = ACTIVE
else                     → state = REST
```

There are no walk / run thresholds, no step detector, no windowed peak
buffer, no per-axis turn counter on the wire. Per-sample wall-time `dms`
(derived from the effective sample rate, same as today) is added to
`ms_active` or `ms_rest`, and to `ms_total`. Stillness-driven low-power
mode is unchanged — it keys off the same `motion <= TH_ACTIVE` band.

`TH_ACTIVE` defaults to **0.24 g** (more sensitive than the prior **0.3 g**
default) so light motion registers earlier, including from cycle (LP)
mode. The old `TH_RUN` and the entire step-detection block are deleted.

### Hour record v4 — on-wire layout (15 bytes, packed, little-endian)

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

`_Static_assert(sizeof(HourRecord) == 15, ...)` in `types.h` is the
contract. Any drift between firmware and app fails CI via
`hour_record_protocol_test.dart` and the JSON test vectors.

Invariants the app may rely on:

- `active_sec + rest_sec ≤ total_sec ≤ 3600` (small drift from integer
  truncation is allowed; never overrun 3600).
- `index` is consistent with `active_sec / total_sec` to within ±1.
- An **end-of-sync marker** is a record of all-zero bytes (length 15);
  consumers detect this by `every byte == 0` before parsing fields.

### What is *not* in v4

- No `walk_sec`, no `run_sec`, no `sleep_sec`, no `steps`. These are gone
  from firmware state, the wire format, the database, and the UI. They
  are not stored in a "legacy" field "just in case".
- No `pos_changes` / turn counter on the wire. (Turns may still exist as
  a debug counter inside `ActivityState` if useful for tuning, but they
  do not ship.)
- No JSON sync path. The legacy 55-byte `TagDailyLog` and the
  `SYNC_START` JSON characteristic are deleted; v4 is the only path.

### BLE protocol

Unchanged at the transport layer:

- ROM tag service `4B9131C3-…`.
- Data characteristic: NOTIFY, fixed length = `sizeof(HourRecord)` = 15.
- Time characteristic: WRITE for the 7-byte time sync and the 1-byte
  command bytes (`0x01` = sync request, `0x04` = calibrate, `0x05` =
  factory reset). Sync flow:

```
phone → tag : 7B  time sync (year LE, month, day, hour, minute, second)
phone → tag : 1B  0x01 sync request
tag   → app : 15B HourRecord, hourly, oldest first
tag   → app : 15B all-zero end marker
phone → tag : 7B  fresh time sync = ACK; tag clears /hours.bin
```

**Wall clock:** The seven bytes are the phone’s **local** civil
date-time (`DateTime.now()` components on the app). The tag treats them
as authoritative calendar time for hourly records; the app maps each
record with `DateTime(year, month, day, hour)` in the device’s local
timezone so labels match what the user expects. There is no separate UTC
field on the wire.

### Database / app migration

The DB schema becomes a flat seconds-and-index shape:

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

`DatabaseConfig.version` bumps from 9 → 10. The `_upgradeTables`
migration **rewrites** existing rows in place, using the one-time bridge
defined in the plan ("App note"):

```
activeSec     := walkSec + runSec
restSec       := sleepSec + restSec
totalSec      := totalMinutes (or 3600 if missing)
activityIndex := round(activeSec * 100 / max(totalSec, 1))
```

After v10, all of `sleep`, `walk`, `run`, `steps`, `posChanges`,
`dataVersion`, `totalMinutes` columns are dropped. There is no parallel
"legacy view" — historical charts read from the unified shape.

### App model — `ActivityHour` (post-MLP)

```dart
class ActivityHour {
  final int? id;
  final int  petId;
  final int  timestamp;       // unix seconds, hour-aligned
  final int  activeSec;       // 0..3600
  final int  restSec;         // 0..3600
  final int  totalSec;        // 0..3600
  final int  activityIndex;   // 0..100, from firmware
  final int? temperature;     // °C
  final int? batteryMv;       // millivolts
  final DateTime? syncedAt;
}
```

Derived helpers stay obvious: `activeMin`, `restMin`, `activeFraction`,
`restFraction`. The model does not expose `sleep`, `walk`, `run`,
`steps` — calling sites that need motion split use *only* active vs rest.

### Success signals (binding for this PR)

- `git grep -nE 'walk|run|step|sleep' lib/ hardware/firmware/ test/` returns
  only intentional callouts: factory reset, IMU comments about
  "still"/"motion" with no gait branding, the migration bridge, and tests
  that exercise the bridge.
- `flutter test` is green; `hour_record_protocol_test.dart` validates
  v4 vectors only.
- Firmware compiles with `HOUR_RECORD_VERSION == 4` and
  `HOUR_RECORD_SIZE == 15`; `firmware_config_test.dart` enforces those
  constants.
- One screen, one number: pet detail shows the **activity index** as the
  hero metric and **Active vs Rest** as the only motion split. There is
  no "Steps" tile, no "Walk min" / "Run min" tile, anywhere in default
  flows.
