# test/ — Agent Notes

This is where the firmware-app contract is enforced. Treat these tests as
documentation that runs.

> Read first: root [AGENTS.md](../AGENTS.md), then [README.md](README.md).

## Layout

- `unit/` — Dart-only model, service, util, and DB tests.
  - `unit/services/` — service-level tests. Current coverage: storage,
    firmware channel selection, firmware release fetch + sha256 verify,
    `BleService.awaitFirstMatch` scan-window semantics (see #95),
    `RomSyncException` shape (the ROM-sync failure contract from #85/#86),
    per-tag firmware version cache.
- `widget/` — widget tests for `lib/screens/` and `lib/widgets/`.
  - `widget/screens/` — per-screen smoke + state-machine tests. Current
    coverage: `firmware_update_screen_test.dart` (OTA idle, no-update,
    update-available, and connecting-stage paths via a `_StubBleService`
    extending `BleService`).
  - `widget/widgets/` — isolated widget tests for reusable components in
    `lib/widgets/`. Current coverage: `software_update_button_test.dart`.
- `protocol/` — **the firmware-app wire contract**.
  - `hour_record_protocol_test.dart` — parses `HourRecordParser` against
    fixture vectors.
  - `hour_record_vectors.json` — golden vectors that encode the 15-byte
    `HourRecord` v4 struct from
    [hardware/firmware/types.h](../hardware/firmware/types.h).
- `firmware/` — **firmware config and pin-mapping**.
  - `firmware_config_test.dart` — parses `config.h` and the Adafruit
    Feather and pca10056 variant pin maps. Catches the exact class of bug
    that hit the custom PCB I2C scan.
- `helpers/mock_data.dart` — factories used across tests.
- `test_config.dart` — shared test config.

## Local invariants

- **Protocol fixtures are the contract.** When the wire shape changes,
  update both [hardware/firmware/types.h](../hardware/firmware/types.h)
  *and* [test/protocol/hour_record_vectors.json](protocol/hour_record_vectors.json)
  in the same change. Then update
  [lib/services/hour_record_parser.dart](../lib/services/hour_record_parser.dart).
- **Pin-map tests don't run hardware.** They string-parse `config.h` and
  the variant `pins_arduino.h`. If you change a `*_PIN` define, expect the
  test to fail until you update the assertion (or fix the define).
- **Dart tests don't import Arduino headers.** `firmware_config_test.dart`
  reads them as text via `dart:io`; preserve that pattern (no FFI).
- **No live BLE in tests.** Anything BLE-shaped must be stubbed.
- **No real DB in unit tests** — use in-memory SQLite via
  `sqflite_common_ffi` if/when database tests are enabled (see
  [README.md](README.md)).

## CI gates

These run automatically on every PR via [.github/workflows/ci.yml](../.github/workflows/ci.yml):

- `quality`        — `dart format --set-exit-if-changed`, `flutter analyze`.
- `test`           — `flutter test --coverage`. Fails if coverage drops below
  **50%** of total lines.
- `protocol-contract` — `flutter test test/protocol/`.
- `firmware-test`  — `flutter test test/firmware/`.
- `firmware-compile` — `arduino-cli compile` against the pca10056 FQBN.

A change that breaks `protocol-contract` or `firmware-test` blocks merge,
even if every other suite passes.

## Common pitfalls

- Adding a service method without a unit test → coverage slowly slips
  toward 50% and a future PR gets blocked.
- Editing `hour_record_vectors.json` without re-checking the byte layout
  in `types.h` → you "fixed" the test, not the bug.
- Asserting on `DateTime.now()` without `clock` or a fake — flaky tests.
- Tests that import `package:flutter_blue_plus` directly — use stubs.
- Marking a test `skip:` to make CI green. Either fix it or delete it with
  a TODO and an issue link.

## Off-limits without explicit ask

- Lowering the 50% coverage threshold in
  [.github/workflows/ci.yml](../.github/workflows/ci.yml).
- Removing `protocol-contract` or `firmware-test` jobs.
- Marking the `_Static_assert` size check in firmware as
  "tested elsewhere" and dropping the protocol fixture.
