# PR-Review Checklist (project-specific)

Six checks, in order. **Walk every one** against the PR diff. If a check
doesn't apply (the diff doesn't touch its surface), record a one-line
**skip-reason** in the review — silence is not allowed.

Each item lists the *signal* (what to look for), the *evidence* (where to
look), and the *severity* if found. When a check finds nothing, do not
fabricate a finding.

---

## Check 1 — Cross-stack contract (P0 by default)

The most expensive bug class in this repo. The 15B record, 7B time packet,
BLE UUIDs, command bytes, and sync handshake span firmware ↔ app and have
zero compile-time enforcement across the boundary.

### 1.1 — `HourRecord` v4 (15 bytes, packed LE)

- C struct: [hardware/firmware/types.h](../../hardware/firmware/types.h),
  layout `[ver, year LE u16, month, day, hour, active_sec LE u16, rest_sec
  LE u16, total_sec LE u16, activity_index, temperature i8, battery]`.
- Dart parser: [lib/services/hour_record_parser.dart](../../lib/services/hour_record_parser.dart),
  `recordSize = 15`, accepts version `4` (data) and `0` (end marker),
  `Endian.little` everywhere.
- Fixtures: [test/protocol/hour_record_vectors.json](../../test/protocol/hour_record_vectors.json).
- **Diff adds a field to `HourRecord` without updating the parser AND the
  fixtures** → P0.
- **Diff removes the `_Static_assert(sizeof(HourRecord) == HOUR_RECORD_SIZE)`
  in `types.h`** → P0.

### 1.2 — Time-sync packet (7 bytes)

- Builder: `BleService.syncTimeToTag()` in
  [lib/services/ble_service.dart](../../lib/services/ble_service.dart).
- Reader: `on_time_write` in
  [hardware/firmware/ble_handler.cpp](../../hardware/firmware/ble_handler.cpp);
  guarded by `len >= BLE_TIME_SYNC_LEN` (7) in
  [hardware/firmware/config.h](../../hardware/firmware/config.h).
- The same characteristic also accepts 1-byte commands (`0x01` sync, `0x04`
  cal, `0x05` factory reset, `0x06` post-mortem). Length changes for those
  are fine; **length changes for the time-sync path** → P0.

### 1.3 — BLE UUIDs and command bytes

Compare lowercase, ignoring dashes:

- `SERVICE_UUID_STR` ↔ `BleConfig.romServiceUuid`
- `DATA_UUID_STR`    ↔ `BleConfig.romDataCharacteristicUuid`
- `TIME_UUID_STR`    ↔ `BleConfig.romTimeCharacteristicUuid`

Command bytes:

- `BLE_CMD_SYNC_REQUEST     = 0x01` ↔ `BleConfig.romSyncCommand`
- `BLE_CMD_CALIBRATE        = 0x04` ↔ `BleConfig.calibrateCommand`
- `BLE_CMD_FACTORY_RESET    = 0x05` ↔ `BleConfig.resetCommand`
- `BLE_CMD_READ_POSTMORTEM  = 0x06` ↔ `BleConfig.readPostMortemCommand` (if present)

**Any drift on either side without the other** → P0.

### 1.4 — Sync handshake order

Phone: `BleService._performRomSyncBody`:

1. `setNotifyValue(true)` on data char.
2. Subscribe to `onValueReceived`.
3. `_syncTimeToTagWithRetry()` (7B time).
4. `Future.delayed(BleConfig.romPreSyncDelay)`.
5. Write `0x01` to time char.
6. Receive 15B records → 15B all-zero end marker.
7. On end marker: cancel sub + timer, then `_syncTimeToTagWithRetry()`
   again as **ACK**.

Firmware: `on_time_write` clears storage **only** when `syncState ==
SYNC_WAIT_ACK`. `ble_execute_sync` sets `SYNC_WAIT_ACK` after notifying the
all-zero end marker.

- **Order changes that break the "ACK clears storage" invariant** → P0
  (silent data loss).
- **Empty notify packet treated as progress** in the app's stall-timer →
  P1 (defeats the #27 stall guard if the tag wedges sending keepalives).

### 1.5 — `WALL_TIME_SPEEDUP` is firmware-only

- Defined only in [hardware/firmware/config.h](../../hardware/firmware/config.h).
- **Any reference to `WALL_TIME_SPEEDUP`, `walltime_speedup`, or hardcoded
  `3600` time-scale arithmetic from `lib/`** → P0.

### 1.6 — SQLite schema

- `DatabaseConfig.version = 10` —
  [lib/config/database_config.dart](../../lib/config/database_config.dart).
- Schema: [lib/database/database_helper.dart](../../lib/database/database_helper.dart).
- **Schema change in `_createTables` without a matching `_upgradeTables`
  branch and a `version` bump** → P0.
- **Re-introducing `walk`, `run`, `steps`, `sleep` columns or fields**
  → P0 (forbidden by MLP).

---

## Check 2 — LittleFS partition budget (P0 if over)

The Adafruit BSP allocates **28 KB** to LittleFS (7 × 4096-byte sectors). All
firmware-managed files must fit, with headroom for the front buffer and
filesystem metadata.

Known files (current usage):

| File | Size | Source |
|------|------|--------|
| `/hours.bin` | up to ~24.5 KB (`STORAGE_MAX_RECORDS = 1750` × 15) | [hardware/firmware/storage.cpp](../../hardware/firmware/storage.cpp), [config.h](../../hardware/firmware/config.h) |
| `/last_sync.bin` | 7 B | [hardware/firmware/storage.cpp](../../hardware/firmware/storage.cpp) |
| `/postmortem.bin` | ~4 KB (60 entries × 64 B) | [hardware/firmware/postmortem.cpp](../../hardware/firmware/postmortem.cpp) |

Headroom ≈ 28 KB − (24.5 + 0.007 + 4) ≈ **~negligible**. New work touching
storage must not push past 28 KB.

- **Diff adds a new file to LittleFS** → calculate `entry_count × entry_size`
  and add to the table; if total > 28 KB, **P0**. If adding the file requires
  shrinking another, suggest the trade explicitly.
- **Diff bumps `STORAGE_MAX_RECORDS`, `POSTMORTEM_*` capacity, or any other
  capacity constant** → recompute the file's size; if total > 28 KB, **P0**.
- **Diff adds a new file but `pmlog_create_fresh()`-style "fail silently if
  out of space" pattern** without surfacing the error → **P1** (this was the
  bug behind the 0-byte post-mortem at first flash).

---

## Check 3 — Pin map vs schematic / EDA (P0 / P1)

The two firmware profiles are **Feather** (`ARDUINO_NRF52840_FEATHER`) and
**custom PCB** (the `else` branch in
[hardware/firmware/config.h](../../hardware/firmware/config.h)).

- **SAADC pins** are fixed by the silicon: AIN0–AIN7 map to **P0.02, P0.03,
  P0.04, P0.05, P0.28, P0.29, P0.30, P0.31**. Any battery-sense or ADC pin
  must be one of these.
- **Battery sense** in particular: the schematic has shown P0.24 / Arduino
  pin A2, which **is not** SAADC-able. The current firmware uses
  `analogReadVDDHDIV5()` instead (no GPIO read).
  - **Diff that switches `BATTERY_MONITOR_MODE` to `ADC_DIVIDER` and points
    the pin at a non-SAADC GPIO** → **P0** (returns 0 mV on hardware).
- **MPU6050 pins** are pinned by `test/firmware/firmware_config_test.dart`
  (which is the source of truth — don't re-encode the numbers here, they
  drift). Per-profile defines: `FEATHER_SDA_PIN`, `FEATHER_SCL_PIN`,
  `FEATHER_MPU_INT_PIN`; `CUSTOM_PCB_SDA_PIN`, `CUSTOM_PCB_SCL_PIN`,
  `CUSTOM_PCB_MPU_INT_PIN`. The test resolves each to the expected GPIO.
  - **Diff that changes one of these defines in `config.h` without
    updating the matching expectation in
    `test/firmware/firmware_config_test.dart`** → **P0**.
- **DC-DC enable** is `false` on custom PCB by default (per the comment in
  `config.h`). Flipping that without a layout review → **P1**.

If the PR introduces a *new* board profile, demand a matching block in
`firmware_config_test.dart`.

### 3.1 — EDA pin map ↔ firmware `CUSTOM_PCB_*_PIN` parity

The SKiDL EDA module
([hardware/eda/pets_tag/nets.py](../../hardware/eda/pets_tag/nets.py))
encodes the **proposed** board pin map for the next revision. When a PR
touches **either** that file **or** `CUSTOM_PCB_*_PIN` macros in
[hardware/firmware/config.h](../../hardware/firmware/config.h), verify
both sides still agree:

- `n.p0_17_sda` ↔ `CUSTOM_PCB_SDA_PIN = 17`
- `n.p0_20_scl` ↔ `CUSTOM_PCB_SCL_PIN = 20`
- `n.p0_15_mp_int` ↔ `CUSTOM_PCB_MPU_INT_PIN = 15`
- `n.p1_00_led1` ↔ `CUSTOM_PCB_LED1_PIN = 32` (P1.00 = Arduino pin 32)
- `n.p0_13_boot` ↔ `CUSTOM_PCB_BOOT_PIN = 13`

Rules:

- **PR changes one side (EDA pin name OR firmware macro) without the
  other** → **P0** — silent PCB ↔ firmware mismatch, device
  non-functional in that domain.
- **PR adds a new `CUSTOM_PCB_*_PIN` macro** → demand a matching net in
  `nets.py` (and a matching assertion in
  `test/firmware/firmware_config_test.dart` per Check 5).

**Known in-flight gap — do not flag:** battery sense is on `P0.04 /
AIN2` in EDA per ECO-1, but firmware still has
`CUSTOM_PCB_BATTERY_SENSE_PIN = 24` (P0.24) and the documented
`BATTERY_DIVIDER_TOP_OHMS=1000` / `BOTTOM_OHMS=300` constants. This
closes when the firmware-update PR lands. Mention it as a one-liner in
"Notes for the author" if the PR is part of that migration; otherwise
silent.

EDA hygiene checks (refdes drift, bare-numeric values, missing
`@subcircuit`, leaked auto-artifacts, `uv.lock` drift) are out of scope
for pr-review — the scheduled bug-finder's **T1.EDA** rules catch those
post-merge ([.github/agents/bug-finder.checklist.md](../../.github/agents/bug-finder.checklist.md)).
Don't duplicate them here.

---

## Check 4 — `mounted` checks after async (P1)

Recurring pattern in this repo (see issues #31, #32, #33, #35). Any widget
`State` that does:

```dart
final result = await something();
setState(() { ... });
```

…without an intervening `if (!mounted) return;` guard is a **P1**.

The same rule applies to:

- `Navigator.of(context).pop(...)` after `await`.
- `ScaffoldMessenger.of(context).showSnackBar(...)` after `await`.
- `Theme.of(context)` / `MediaQuery.of(context)` reads after `await`.

Common offenders: [lib/screens/pet_detail_screen.dart](../../lib/screens/pet_detail_screen.dart),
[lib/screens/sync_screen.dart](../../lib/screens/sync_screen.dart),
any new screen file.

`use_build_context_synchronously` is on in
[analysis_options.yaml](../../analysis_options.yaml); analyze should already
flag most of these. Treat the analyze output as the primary signal; flag a
hand-found case only if analyze missed it.

---

## Check 5 — Test coverage gate (P1)

The two safety-net test files are non-negotiable:

- [test/firmware/firmware_config_test.dart](../../test/firmware/firmware_config_test.dart)
  — pins down every wire-format and pin-map constant in firmware. Any new
  constant in `hardware/firmware/config.h` that is part of a contract
  (UUIDs, command bytes, lengths, pins, capacities, BLE timings) **must**
  have a matching assertion here.
- [test/protocol/hour_record_protocol_test.dart](../../test/protocol/hour_record_protocol_test.dart)
  — pins down the 15B record encoding. Any change to the byte layout must
  have a matching fixture in
  [test/protocol/hour_record_vectors.json](../../test/protocol/hour_record_vectors.json).

Rules:

- **Diff adds a new wire-format byte / new command / new packet length
  without test updates** → **P1**.
- **Diff adds a new screen widget with a non-trivial `setState` flow and zero
  matching widget test** → **P2** (advisory; no hard rule).
- **Diff adds new code in `lib/services/` or `lib/database/` and the line
  coverage in CI lcov drops below 50 %** → **P1** (matches the CI gate at
  [.github/workflows/ci.yml](../../.github/workflows/ci.yml)).

If `flutter test` fails on the PR's branch, that's CI's job, but **call it
out at the top** of the review.

---

## Check 6 — Format + analyze drift (P1 if CI is failing)

Don't re-derive style opinions; only report what CI already reports.

- Run `gh pr checks <N>` and look for a failing `dart format` or
  `flutter analyze` step. If failing, list the files and one-line each as
  the fix (`run dart format .` or "address analyzer warning at file:line").
- Do not paste re-formatted code in the review. The fix is `dart format .`,
  not a diff.
- The pre-commit hook in [.githooks/pre-commit](../../.githooks/pre-commit)
  is supposed to prevent this from reaching CI. If it does, suggest the
  author install the hook (`git config core.hooksPath .githooks`).

---

## Anti-patterns (do not flag)

The following are intentional in this codebase. Do not report them.

- `print` is lint-banned (`avoid_print: true`); `debugPrint` is fine.
- Version `0` accepted alongside `4` in `HourRecordParser.parseV4` — that is
  the all-zero end-marker case.
- `cooldown` only set when `records.isNotEmpty` in `AutoSyncService` — that
  is intentional (allow re-sync after fresh anchor returned 0 records).
- `WALL_TIME_SPEEDUP = 1` reference **in firmware** — it's the firmware
  default; only flag references **from `lib/`**.
- A `connectionState.listen` per connect in `_setupDisconnectionListener` —
  flutter_blue_plus auto-tears these down on device GC; only flag if you
  can show a leaking path under reconnect storms.
- `try { ... } catch (_) {}` in `BleService.scanForTag` and the disconnect
  finalizer — intentional transport-noise swallow.
- The two firmware compile/upload steps in
  [scripts/firmware/compile-production-firmware.sh](../../scripts/firmware/compile-production-firmware.sh)
  — split deliberately to avoid a bootloader boot-loop timing collision.
