# Bug-Finder Checklist (project-specific)

Tuned to the actual code in this repo. Run **T1 on every invocation**,
**T2 if budget remains**, **T3 only on Mondays** (the weekly deep sweep).
Each item lists the *signal* (what to look for), the *evidence* (where to
look), and the *severity* if found.

When a check finds nothing, do not write a finding. Silence is the success case.

---

## T1 — every invocation, must run

### T1.1 — `HourRecord` v4 byte-for-byte agreement (P0)

- The C struct in `hardware/firmware/types.h` is
  packed at exactly **15 bytes**, layout
  `[ver, year LE u16, month, day, hour, active_sec LE u16, rest_sec LE u16,
  total_sec LE u16, activity_index, temperature i8, battery]`.
- The Dart parser in
  `lib/services/hour_record_parser.dart`
  must match byte-for-byte: `recordSize = 15`, version-byte check accepts
  4 (data) and 0 (end marker), `Endian.little` everywhere.
- The fixtures in
  `test/protocol/hour_record_vectors.json`
  encode the contract.
- **Mismatch** → P0. **Add a field to `types.h` without updating the parser
  or fixtures** → P0.
- `_Static_assert(sizeof(HourRecord) == HOUR_RECORD_SIZE)` in `types.h` is the
  firmware safety net; check it is still present.

### T1.2 — 7-byte time-sync packet (P0)

- App: `BleService.syncTimeToTag()` in
  `lib/services/ble_service.dart` builds
  exactly 7 bytes (`year & 0xFF`, `(year >> 8) & 0xFF`, month, day, hour,
  minute, second).
- Firmware: `on_time_write` in
  `hardware/firmware/ble_handler.cpp`
  reads the same layout when `len >= BLE_TIME_SYNC_LEN` (defined as `7` in
  `hardware/firmware/config.h`).
- **Any code path that writes a different length to the time characteristic
  for time-sync purposes** → P0.
- The same characteristic also receives 1-byte commands (`0x01` sync, `0x04`
  calibrate, `0x05` factory reset) — that is intentional; only flag length
  changes for the time-sync path.

### T1.3 — BLE UUIDs and command bytes match (P0)

- UUIDs (compare lowercase, ignoring dashes):
  - `SERVICE_UUID_STR` ↔ `BleConfig.romServiceUuid`
  - `DATA_UUID_STR`    ↔ `BleConfig.romDataCharacteristicUuid`
  - `TIME_UUID_STR`    ↔ `BleConfig.romTimeCharacteristicUuid`
- Command bytes:
  - `BLE_CMD_SYNC_REQUEST    = 0x01` ↔ `BleConfig.romSyncCommand`
  - `BLE_CMD_CALIBRATE       = 0x04` ↔ `BleConfig.calibrateCommand`
  - `BLE_CMD_FACTORY_RESET   = 0x05` ↔ `BleConfig.resetCommand`
- The CAL response is the literal ASCII string `CAL:OK` / `CAL:FAIL` notified
  on `timeChar` — see `firmware.ino` and `BleService.requestImuCalibration`.
- **Any drift** → P0.

### T1.4 — `WALL_TIME_SPEEDUP` is firmware-only (P0)

- Defined in `hardware/firmware/config.h`;
  documents the bench-vs-prod scaling.
- **Any reference to `WALL_TIME_SPEEDUP`, `walltime_speedup`, or hardcoded
  `3600` time-scale arithmetic from `lib/`** → P0. The phone must treat tag
  timestamps as already-resolved real time.

### T1.5 — Sync handshake order (P0 if broken)

- App: `BleService._performRomSyncBody`:
  1. `setNotifyValue(true)` on data char.
  2. Subscribe to `onValueReceived`.
  3. `_syncTimeToTagWithRetry()` (7B).
  4. `Future.delayed(BleConfig.romPreSyncDelay)`.
  5. Write `0x01` to time char.
  6. Receive 15B records → end marker (all zeros).
  7. On end marker: cancel sub + timer, then `_syncTimeToTagWithRetry()`
     again as ACK.
- Firmware: `on_time_write` clears storage **only** when
  `syncState == SYNC_WAIT_ACK`. `ble_execute_sync` sets `SYNC_WAIT_ACK` after
  notifying the all-zero end marker.
- **Order changes that break the "ACK clears storage" invariant** → P0
  (potential silent data loss).
- The cooldown logic in `lib/services/auto_sync_service.dart`
  intentionally only sets the cooldown when `records.isNotEmpty` — preserve
  this; flipping it would block re-sync after a fresh anchor returned 0
  records.

### T1.6 — SQLite schema and migrations (P1; P0 if data loss)

- Current `DatabaseConfig.version = 10` (MLP) — see
  `lib/config/database_config.dart`.
- Schema lives in `lib/database/database_helper.dart`.
  The `activity_data` MLP shape is
  `(petId, timestamp, activeSec, restSec, totalSec, activityIndex,
  temperature, batteryMv, syncedAt)` with `UNIQUE(petId, timestamp)`.
- **Schema change in `_createTables` without a matching `_upgradeTables` branch
  and a `version` bump** → P0.
- **`_upgradeTables` branch that drops a column or rewrites data without a
  migration test** → P1 (P0 if reachable on user devices).
- **Re-introducing `walk`, `run`, `steps`, or `sleep` columns** → P1
  (architecturally forbidden by MLP; see
  `.cursor/plans/mlp_motion_intelligence_e4b8c0d1.plan.md`).

### T1.7 — Stream / timer / connection lifecycle (P1)

In `lib/`:

- Every `StreamController.broadcast()` must have a matching `.close()` in
  `dispose()`. See `BleService.dispose()` and `AutoSyncService.dispose()`
  for the canonical pattern.
- Every `StreamSubscription` must be cancelled on the same path that
  created it.
- Every `Timer` / `Timer.periodic` must be cancelled on the same path that
  created it (e.g. `_scanTimer` in `AutoSyncService`).
- `BleService.startScan` subscribes to `FlutterBluePlus.scanResults` — flag
  any **second** subscription to that stream that doesn't cancel the first.
- `BleService._setupDisconnectionListener` adds a `connectionState.listen` per
  connect — flag if reconnects can stack listeners (one per connect).
- `cancel_subscriptions` and `close_sinks` lints are on; do not propose
  silencing them.

### T1.8 — `mounted` checks after `await` (P1)

- Any widget `State` that does `await ...` and then calls `setState`,
  `Navigator.of(context)`, `ScaffoldMessenger.of(context)`, or accesses
  `context` must be guarded by `if (!mounted) return;` after the await.
- Common offenders: `lib/screens/pet_detail_screen.dart`
  and any sync flow that awaits `performRomSync`.

### T1.9 — Re-entrancy guards (P1)

- `BleService.performRomSync` uses `_romSyncInFlight` to coalesce concurrent
  callers — verify the field is reset in `finally` and not leaked on
  exception.
- `AutoSyncService` has `_running` and `_syncing` flags. `syncPetNow` and
  `_connectAndSync` must respect both. **Concurrent manual + auto sync
  attempt** would collide on the BLE characteristic; flag any path that can
  bypass `_syncing`.

### T1.10 — `late` and `!` null landmines (P1)

- `BleService` has `_dataCharacteristic!` and `_timeCharacteristic!` write
  calls. They are guarded by null checks just above; flag any new path that
  uses `!` without a guard.
- Pet model field reads — `pet.id!` is fine when guarded by `pet.id == null
  return` (see `AutoSyncService.syncPetNow`); flag uses without that guard.

### T1.11 — Recent diff focus (P0/P1 context boost)

- Run `git log --since="96 hours ago" --stat` and `git diff HEAD~7..HEAD --
  lib/ hardware/`.
- Every file that appears there: walk T1.1–T1.10 against it specifically,
  even if the rest of the tree is untouched. New code is where bugs cluster.

---

## T2 — best-effort, run if budget remains

### T2.1 — Power state and peripheral re-init (P1)

- `hardware/firmware/power.cpp` and
  `hardware/firmware/power.h` own MCU sleep / DC-DC.
- `power_init` must respect `POWER_DC_DC_ENABLE` (default off on custom PCB
  per the comment in `config.h` until DC-DC layout is verified). Flag any
  path that unconditionally enables DC-DC.
- IMU low-power transitions (`imu_enter_low_power` / `imu_exit_low_power`) in
  `hardware/firmware/imu.cpp` must restore sample
  rate and DLPF after wake. **A wake path that doesn't re-init** → P1.
- Cross-check against `hardware/firmware/POWER_TODO.md`;
  flag items the file says are open but the code claims to do.

### T2.2 — IMU sampling and FIFO (P1)

- `IMU_SAMPLE_RATE_HZ = 25` and `IMU_SAMPLE_DIV = (1000/25)-1` — verify the
  divider arithmetic still matches.
- `MPU_INT_ENABLE`, `MPU_INT_STATUS`, and `MPU_INT_PIN` must agree across
  config + handler. The pre-existing pin tests in
  `test/firmware/firmware_config_test.dart`
  already enforce P0.20/P0.17/P0.15/P0.25 for Feather and 17/20/15/32 for
  custom PCB — flag any code that contradicts those constants.
- Busy-spin in the read loop without a deadline → P1.

### T2.3 — Storage and rollover (P1)

- `hardware/firmware/storage.cpp` writes
  `HOUR_LOG_PATH = /hours.bin` to LittleFS, capped at `STORAGE_MAX_RECORDS =
  1750`. Flag any path that can write past the cap without an erase or
  bounds check.
- `STORE_BUCKET_SECONDS = 3600` (production) vs `60` (bench). Flag any
  hardcoded `3600` in firmware that should reference `STORE_BUCKET_SECONDS`.
- `last_sync.bin` is exactly 7 bytes — same shape as the time-sync packet.
  Flag size drift.

### T2.4 — Test coverage of critical paths (P2)

Use `.bug-finder/tests.txt` and the lcov from CI (if present) to flag
**new code in `lib/services/` or `lib/database/` from the last 7 days that
has zero matching test**. Suggest the test file to add, but do not propose
the test itself unless it fits in ≤30 lines.

### T2.5 — Error path correctness (P1)

- `try { … } catch (_) {}` swallowing exceptions in `lib/services/` is allowed
  in narrow places (e.g. `BleService.scanForTag`'s timeout fallback) but
  flag new occurrences that drop a non-trivial exception silently — the
  user-visible effect is "sync just doesn't happen, no error shown".
- Firmware: every `if (!Bluefruit.connected())` path must reset
  `syncState` and clear pending request flags, mirroring
  `ble_execute_sync` and `on_disconnect`. Flag drift.

---

## T3 — Mondays only

### T3.1 — Dependencies (P2)

- Read `.bug-finder/outdated.txt`. Flag any dep one major behind, or with a
  known security advisory. Do **not** propose `flutter pub upgrade --major-versions`
  — list the deps and let humans decide.
- Special concern: `flutter_blue_plus` major bumps have historically
  reshaped the API used in `BleService`; treat any major bump as P1 by
  default (it will require code changes).

### T3.2 — Full-tree sweep (P0/P1)

Walk T1.1–T1.10 over all of `lib/services/`, `lib/database/`, and
`hardware/firmware/`, not just files in the recent diff.

### T3.3 — Architecture / dead code (P3)

- Modules in `lib/` that aren't imported anywhere (excluding `main.dart`,
  `theme/`, generated code).
- Duplicated config constants between `lib/config/` and
  `hardware/firmware/config.h` — flag values
  that look related but disagree (the firmware-app contract surface should
  be the only place numbers cross the boundary).

---

## Anti-patterns (do not flag)

The following are **intentional** in this codebase. Do not report them.

- `print` is lint-banned (`avoid_print: true`); `debugPrint` is fine.
- `try { ... } catch (_) {}` in `BleService.scanForTag` and the disconnect
  finalizer — those are intentionally swallowing transport noise.
- Version `0` accepted alongside `4` in `HourRecordParser.parseV4` — that is
  the all-zero end-marker case.
- `_dataNotifySubscription` re-subscription in `_discoverAndSubscribe` after
  cancelling — that is the reconnect path.
- `cooldown` only set when `records.isNotEmpty` in `AutoSyncService` — that
  is intentional (allow re-sync after fresh anchor returned 0 records).
- `WALL_TIME_SPEEDUP = 1` reference in firmware — it's the firmware default.
- A `connectionState.listen` per connect in `_setupDisconnectionListener` —
  flutter_blue_plus auto-tears these down on device GC; only flag if you can
  show a leaking path under reconnect storms.
