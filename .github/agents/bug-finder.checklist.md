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
- Every file that appears there: walk T1.1–T1.10 (and T1.EDA.1–T1.EDA.9
  if `hardware/eda/` was touched) against it specifically, even if the
  rest of the tree is untouched. New code is where bugs cluster.

---

## T1.EDA — SKiDL EDA module checks (run when `hardware/eda/` is in the working set)

Source of truth for the rules below: `hardware/eda/AGENTS.md` (hard
rules) and `hardware/eda/README.md` (mapping table). Categories in
`bug-finder-findings.json` map onto the closest of the fixed enum
values — `protocol-drift` for pin-map drift, `schema` for refdes /
value / decorator issues, `dead-code` for commented-out parts and
tracked auto-artifacts, `deps` for `uv.lock` drift.

### T1.EDA.1 — Refdes parity with the as-built mapping table (P1, `schema`)

- Every `Part(..., ref='X')` in `hardware/eda/pets_tag/*.py` that maps
  to an existing component on `hardware/pcb/SCH_Schematic1_2026-04-28.pdf`
  must use the same designator (`R14`, `Q1`, `U7`, …) as the "Mapping
  to the as-built schematic" table in `hardware/eda/README.md`.
- New parts get clear prefixes (`C_BAT_FILT`, `R_NFC1`, `Q_MPU`) so
  reviewers can see what's new vs revised.
- Evidence: `rg "ref='" hardware/eda/pets_tag/` against the README
  table.
- **A changed refdes value (`R14`: `1k` → `1M`) without an update to
  the mapping table** → P1.

### T1.EDA.2 — Resistor / cap / inductor values are explicit strings (P1, `schema`)

- Required: `value='1M'`, `value='10nF'`, `value='10uH'`.
- Forbidden: `value=1`, `value=10`, bare numeric → triggered ECO-1
  (1 kΩ vs 1 MΩ confusion) in the first place. See
  `hardware/eda/AGENTS.md` rule #4.
- Evidence: `rg -nP "value=\s*\d+(?!['\"a-zA-Z])" hardware/eda/pets_tag/`
- **New occurrence** → P1. **Pre-existing** → P2 (debt, not blocker).

### T1.EDA.3 — Pin-map agreement with firmware `config.h` (P1 advisory, escalate to P0 once firmware lands, `protocol-drift`)

- The pin map in `hardware/eda/pets_tag/nets.py` (e.g. `p0_17_sda`,
  `p0_20_scl`, `p0_15_mp_int`, `p1_00_led1`, `p0_13_boot`, `p0_04_ain2`)
  encodes physical GPIO assignments. Each must agree with the
  `CUSTOM_PCB_*_PIN` macros in `hardware/firmware/config.h`.
- **Known intentional mismatch** (advisory only — do not file): battery
  sense is on `P0.04 / AIN2` in EDA per ECO-1; firmware still has
  `CUSTOM_PCB_BATTERY_SENSE_PIN = 24` (P0.24) plus the documented
  `BATTERY_DIVIDER_TOP_OHMS=1000` / `BOTTOM_OHMS=300` constants. This
  closes when the firmware-update PR lands.
- **Any other drift** (SDA / SCL / LED1 / MPU_INT / BOOT) → **P0** —
  silent PCB-firmware mismatch, device non-functional in that domain.

### T1.EDA.4 — Every `Part(...)` has an explicit `ref=` (P1, `schema`)

- Templates in `hardware/eda/pets_tag/parts.py` (`r_tmpl`, `c_tmpl`,
  `l_tmpl`) intentionally lack `ref=` — they get their refdes at the
  call site. Excluding those, every `Part(...)` instantiation must
  carry `ref=`.
- Without a `ref=`, the netlist gets a random tag (`Lf5e3UIJ7j`-style)
  and the part cannot be cross-walked to the as-built schematic.
- Evidence: `rg "Part\(" hardware/eda/pets_tag/` and verify each call
  has a `ref=` kwarg.

### T1.EDA.5 — Subcircuits are decorated with `@subcircuit` (P1, `schema`)

- Every circuit-building function in `hardware/eda/pets_tag/*.py` must
  be decorated with `@subcircuit` (from `skidl`). Undecorated functions
  don't register on the hierarchy tree, so `clustered_dot.py` won't
  group their parts and per-section renders skip them.
- Evidence: `rg -nB1 "^def " hardware/eda/pets_tag/` and check each
  preceding line is `@subcircuit`.

### T1.EDA.6 — Nets crossing subcircuit boundaries use `TagNets` (P1, `schema`)

- Cross-cutting nets (`GND`, `VDDH`, `V_USB`, `BAT_PLUS`, the named
  pin nets) must be fields on `TagNets` in `hardware/eda/pets_tag/nets.py`
  and passed as a single `n: TagNets` argument. Raw `Net(...)`
  threaded through subcircuit kwargs is fragile — easy to drop on
  refactor, silently disconnecting a rail. See "Conventions" in
  `hardware/eda/AGENTS.md`.
- Evidence: subcircuit call sites should look like `supply(n)`, not
  `supply(gnd=Net('GND'), vddh=Net('VDDH'), …)`. Internal nets that
  only live inside one subcircuit (e.g. `ANT_N1`, `LDO_OUT`) may stay
  as local `Net(...)` — those are intentional.

### T1.EDA.7 — No commented-out parts (P2, `dead-code`)

- `hardware/eda/AGENTS.md` rule #6: removed parts get deleted; revision
  history lives in Git, not in comments.
- Evidence: `rg -n "^\s*#\s*(Part\(|@subcircuit|Net\()"
  hardware/eda/pets_tag/`.
- **New commented-out `Part(`, `Net(`, or `@subcircuit`** → P2.

### T1.EDA.8 — No tracked auto-generated artifacts (P1, `dead-code`)

- Tracked-file exceptions (intentional):
  - `hardware/eda/uv.lock` — lock file, reproducibility.
  - `hardware/eda/curated_sections/*.kicad_sch` — hand-edited
    schematics, preserved across regen. See
    `hardware/eda/curated_sections/README.md`.
- **Any other** `*.erc`, `*.log`, `*.net`, `*.kicad_sch` (outside
  `curated_sections/`), `*.dot`, `*.svg`, `*.png`, `*.pdf`, or
  `*_sklib.py` under `hardware/eda/` that appears in `git ls-files`
  → P1.
- Evidence: `git ls-files 'hardware/eda/*' | rg -v
  '^hardware/eda/(uv\.lock$|curated_sections/)'` and flag any output
  file extensions from the list above.

### T1.EDA.9 — `pyproject.toml` and `uv.lock` move together (P1, `deps`)

- `hardware/eda/AGENTS.md` rule #2: `uv` is the package manager.
- If `hardware/eda/pyproject.toml`'s `dependencies` table changes in a
  commit, `hardware/eda/uv.lock` must also change in the same commit.
  A diff that adds a dep without updating the lock will break
  `uv sync` for the next puller.
- Evidence: `git log -p --since="96 hours ago" --
  hardware/eda/pyproject.toml hardware/eda/uv.lock`. If the
  `pyproject.toml` `dependencies` section changed but the lock file
  didn't, that's the bug.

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
- `hardware/eda/pets_tag/parts.py` template factories (`r_tmpl`, `c_tmpl`,
  `l_tmpl`) intentionally omit `ref=` — refdes is supplied at the call
  site. Do not flag under T1.EDA.4.
- `hardware/eda/curated_sections/*.kicad_sch` are intentionally tracked
  despite the `*.kicad_sch` line in `hardware/eda/.gitignore`. Do not
  flag under T1.EDA.8.
- `hardware/eda/uv.lock` is intentionally tracked (lock-file reproducibility).
  Do not flag the file itself; only flag when it's stale vs `pyproject.toml`.
- The battery-sense pin mismatch between EDA (`P0.04 / AIN2`) and firmware
  (`CUSTOM_PCB_BATTERY_SENSE_PIN = 24`) is the known ECO-1 in-flight gap.
  Do not file under T1.EDA.3; mention in markdown only if it has been
  open longer than expected.
- `Net('P0.04_AIN2')` and similar pin-suffixed net names in
  `hardware/eda/pets_tag/nets.py` are the documented encoding; the suffix
  (`_AIN2`, `_SDA`, `_SCL`, `_LED1`, `_BOOT`, `_MP_INT`) names the function,
  not a second pin. Not a refdes/value violation.
- Per-section auto-route failures for `mcu` and `imu`
  (`per_section_schematic.py`) are documented in
  `hardware/eda/README.md` as expected — SKiDL's auto-router can't
  handle >15 parts on a page. Do not flag as a bug.
