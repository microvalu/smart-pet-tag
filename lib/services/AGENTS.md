# lib/services/ — Agent Notes

This directory is the **app side of the firmware-app contract**. Every byte
that crosses BLE goes through here. Treat it as load-bearing.

> Read first: root [AGENTS.md](../../AGENTS.md), then [README.md](README.md).

## Hot files

- `ble_service.dart` — owns the BLE connection, scan, sync handshake, time
  sync, calibration, factory reset.
- `hour_record_parser.dart` — parses the 15-byte `HourRecord` v4. Mirror of
  [hardware/firmware/types.h](../../hardware/firmware/types.h).
- `storage_service.dart` — DB-facing CRUD, sync history, stats. The only
  service allowed to touch SQLite directly.
- `firmware_channel_service.dart` — runtime state for the OTA channel
  (current selection, dev-toggle unlock via 7-tap gesture). Const config
  lives in [lib/config/firmware_channel.dart](../config/firmware_channel.dart).
- `firmware_release_service.dart` — manifest read → Storage download →
  sha256-verify → local cache. Also validates side-loaded `.zip`s for the
  dev path. Does **not** flash a tag; that lives in `ble_service.dart`.
- `firmware_release_source.dart` — abstract `FirmwareReleaseSource`
  interface + `FirebaseFirmwareReleaseSource` impl. Lets the release
  service stay unit-testable without `fake_cloud_firestore`.
- `firmware_version_cache_service.dart` — per-tag SharedPreferences cache
  of the last firmware version observed over BLE. Written via the
  `BleService.softwareRevisionStream` subscription wired in `main.dart`;
  read by the home screen to decide whether to surface the "Software
  update" CTA without a live BLE connection.

## Local invariants

- **Time-sync packet = 7 bytes** (`year LE u16, month, day, hour, minute,
  second`). Built in `BleService.syncTimeToTag()`. Any other length sent to
  the time characteristic for the *time-sync purpose* is a P0 bug. Single-
  byte command writes (`0x01` sync, `0x04` calibrate, `0x05` reset) on the
  same characteristic are fine.
- **Sync handshake order**:
  `setNotifyValue → subscribe → 7B time → delay(romPreSyncDelay) → 0x01 →
  receive 15B records → all-zero end marker → 7B time again as ACK`. Reorder
  this and the firmware never clears storage (silent data loss).
- **Re-entrancy**: `BleService.performRomSync` coalesces via
  `_romSyncInFlight`. Reset in `finally` even on exception.
- **Stream lifecycle**: every `StreamController.broadcast()` in this dir
  closes in `dispose()`. Every `StreamSubscription` and `Timer` cancels in
  the same lifecycle scope it was created in.
- **No `WALL_TIME_SPEEDUP`** in any file here. That is firmware-only; the
  app must treat tag timestamps as already-resolved real time.

## Tests that gate changes here

- `test/protocol/hour_record_protocol_test.dart` — runs in CI and locally;
  fails if `HourRecordParser` drifts from the JSON fixtures.
- `test/unit/services/` — service-level unit tests.
- Coverage gate (≥50%) at [.github/workflows/ci.yml](../../.github/workflows/ci.yml).

If you change a parser or sync flow, **update the protocol test or its
fixtures in the same change**. CI will fail otherwise.

## Common pitfalls

- Adding an `await` in a connection or sync path without a corresponding
  `mounted` / `_running` / connection-state recheck. The user can disconnect
  or background the app between `await` resumptions.
- Subscribing to `FlutterBluePlus.scanResults` without cancelling the
  previous subscription on rescan — `BleService.startScan` does this once;
  any second listener path needs to cancel the first.
- Catching exceptions with `catch (_) {}` in service methods. There are a
  few intentional swallows (e.g. timeout fallback in `scanForTag`,
  disconnect finalizer); new occurrences should log via `debugPrint` and
  be justified in a comment.
- Adding new services without a `dispose()` that closes every controller
  it owns.
- Re-introducing walk / run / steps / sleep fields — these were removed for
  MLP, see [docs/mlp-spec.md](../../docs/mlp-spec.md).

## Off-limits without explicit ask

- The BLE UUIDs and command bytes (mirrored in
  [lib/config/ble_config.dart](../config/ble_config.dart) and
  [hardware/firmware/config.h](../../hardware/firmware/config.h)) — change
  both sides and the contract test together, never one side alone.
- The 7-byte time-sync layout.
- The 15-byte `HourRecord` v4 layout.
