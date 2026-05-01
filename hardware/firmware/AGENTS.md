# hardware/firmware/ — Agent Notes

PET-TRACKER-ROM firmware for the nRF52840 (Adafruit Bluefruit Arduino BSP).
Embedded C++; runs on coin-cell power. Bugs here are very hard to diagnose
remotely, so the bar for changes is high.

> Read first: root [AGENTS.md](../../AGENTS.md), then
> [README_SKETCH.md](README_SKETCH.md), then
> [POWER_TODO.md](POWER_TODO.md).

## Hot files

- `firmware.ino` — top-level loop; sample → classify → roll-up → BLE pump.
- `config.h` — every compile-time constant. Contract surface with the app.
- `types.h` — `HourRecord` v4 (15 bytes, packed). The
  `_Static_assert(sizeof(HourRecord) == 15)` is the safety net.
- `ble_handler.cpp/.h` — service / characteristic setup, sync handshake,
  ACK + storage clear, link upgrade.
- `imu.cpp/.h` — MPU6050 init, sampling, classification, low-power cycle,
  calibration round-trip.
- `power.cpp/.h` — DC-DC, sleep, battery monitor.
- `rtc.cpp/.h` — software clock, hour rollover, `WALL_TIME_SPEEDUP`
  arithmetic.
- `storage.cpp/.h` — LittleFS-backed `/hours.bin`, `/last_sync.bin`,
  `/calib.bin`. 1750-record cap.
- `globals.cpp/.h` — externs for `dataChar`, `timeChar`, `petService`,
  flags (`syncRequested`, `calibrationRequested`, `resetRequested`),
  `activity` state, `syncState`.

## Hard contracts (P0 if violated)

- **`HourRecord` is 15 bytes, packed, little-endian.** The struct in
  `types.h` and the `_Static_assert` are non-negotiable. Mirror in
  [lib/services/hour_record_parser.dart](../../lib/services/hour_record_parser.dart).
- **Time-sync packet is 7 bytes.** `BLE_TIME_SYNC_LEN = 7`. Read in
  `on_time_write` when `len >= BLE_TIME_SYNC_LEN`. Single-byte command
  codes (`0x01` sync, `0x04` calibrate, `0x05` reset) on the same
  characteristic are intentional.
- **Sync handshake (firmware side):** on `BLE_CMD_SYNC_REQUEST`, set
  `syncRequested`. The main loop calls `ble_execute_sync` which:
  1. Calls `rtc_check_and_write_hours()` (closes any pending hour).
  2. `storage_send_all()` notifies records as 15B payloads.
  3. Notifies an all-zero 15B end marker.
  4. Sets `syncState = SYNC_WAIT_ACK`.
  Storage clears **only** when the next 7B time write arrives in
  `SYNC_WAIT_ACK`. Any path that clears storage outside this state is
  silent data loss.
- **BLE UUIDs and command bytes** must agree byte-for-byte with
  [lib/config/ble_config.dart](../../lib/config/ble_config.dart).
- **No walk / run / steps / sleep on the wire.** MLP collapses motion to
  binary active vs rest. Re-introducing those fields is a P0 product bug.

## Build / test

- Compile check on every CI run via `arduino-cli compile --fqbn
  adafruit:nrf52:pca10056 hardware/firmware/firmware.ino` (see
  `firmware-compile` job in [.github/workflows/ci.yml](../../.github/workflows/ci.yml)).
- Pin-mapping and config tests in
  [test/firmware/firmware_config_test.dart](../../test/firmware/firmware_config_test.dart).
  These parse `config.h` and the Feather variant pin map to catch the
  exact class of bug that hit the custom PCB.
- Bench acceleration: build with `-DWALL_TIME_SPEEDUP=3600` to run a
  tag-hour per real second; combine with `-DSTORE_BUCKET_SECONDS=60` for
  per-minute records.

## Local invariants

- **Two board profiles** behind `BOARD_PROFILE`:
  `BOARD_PROFILE_FEATHER` (default) and `BOARD_PROFILE_CUSTOM_PCB`. Pin
  defines are differentiated at the top of `config.h`. Override at compile
  time, do not hand-edit defaults without updating the test.
- **DC-DC defaults to OFF on custom PCB** until the layout is verified
  (see comment in `config.h`). Don't flip `POWER_DC_DC_ENABLE` to true
  without bench validation.
- **MPU low-power cycle**: `imu_enter_low_power` and `imu_exit_low_power`
  must restore `IMU_SAMPLE_DIV`, DLPF, and accel range on wake. A wake path
  that doesn't re-init silently degrades classification.
- **`activity` counters reset every hour** via
  `rtc_check_and_write_hours` after a record is appended. Don't add code
  that reads them across the rollover boundary.
- **`debug_hex_dump` and `DBG_*` are gated by `DEBUG_LEVEL`.** Default is
  `DEBUG_LEVEL_ERROR`. Don't sprinkle `Serial.println` at info volumes —
  it keeps UART busy and burns power.
- **No dynamic allocation in the hot path.** No `new`, `malloc`,
  `String` (Arduino's heap-backed string class) inside the BLE/IMU loops.

## Common pitfalls

- Adding a field to `HourRecord` and forgetting to update
  [lib/services/hour_record_parser.dart](../../lib/services/hour_record_parser.dart)
  and [test/protocol/hour_record_vectors.json](../../test/protocol/hour_record_vectors.json).
- Calling `Bluefruit.connected()` once and assuming it stays true across
  notifications. The link can drop mid-sync.
- Adding a `delay()` longer than ~100 ms inside the main loop — blocks
  IMU sampling and BLE.
- Touching `storage.cpp` without a `flash_count <= STORAGE_MAX_RECORDS`
  guard — overrunning the cap can brick LittleFS.
- Logging hex dumps at INFO level — verbose only.
- Forgetting `power_idle_until_event()` at the end of `loop()` — the MCU
  spins instead of sleeping, draining the cell in days instead of months.

## Off-limits without explicit ask

- The `HourRecord` struct layout in `types.h`.
- The 7-byte time-sync packet handling in `on_time_write`.
- The sync state machine (`SYNC_IDLE` ↔ `SYNC_WAIT_ACK`) ordering.
- Removing the `_Static_assert(sizeof(HourRecord) == 15)`.
- BLE UUIDs and command-byte values.
- Default `POWER_DC_DC_ENABLE` for the custom PCB profile.
