# lib/config/ — Agent Notes

Compile-time configuration constants. Several of these **mirror values in
the firmware**; treat those as a contract surface.

> Read first: root [AGENTS.md](../../AGENTS.md).

## Hot files

- `app_config.dart` — barrel; re-exports the rest.
- `ble_config.dart` — BLE UUIDs, command bytes, scan/sync timings.
  **Mirrors [hardware/firmware/config.h](../../hardware/firmware/config.h).**
- `database_config.dart` — `DatabaseConfig.version` (currently `10`).
  Bump every time the schema in
  [lib/database/database_helper.dart](../database/database_helper.dart)
  changes shape.
- `activity_config.dart`, `ui_config.dart`, `validation_config.dart` —
  thresholds and limits used by the UI / models.
- `firestore_config.dart`, `image_config.dart` — cloud + asset config.
- `app_info_config.dart` — app display name, tagline, semver, build
  number. Single source of truth for what splash/login render.
- `build_config.dart` — `BuildConfig.isBeta`, read from
  `--dart-define=BETA=true`. Compile-time gate for the cloud activity
  pipe (#74) and any other BETA-only UI.
- `firmware_channel.dart` — OTA channel enum (`prod`/`dev`), Firestore
  manifest paths, Storage prefixes, prefs keys, and the long-press
  dev-unlock threshold. Runtime state lives in
  [lib/services/firmware_channel_service.dart](../services/firmware_channel_service.dart);
  this file is `const`-only per the local invariant below.
- `app_env.dart` — `AppEnv.current` (`prod`/`dev`), single source of
  truth for "is this a dev build?". Read at compile time from
  `--dart-define=APP_ENV`. The `scripts/run-dev.sh` / `scripts/run-prod.sh`
  wrappers set it in lockstep with the matching Android product flavor.
  Implies OTA dev-channel toggle visibility (see
  `firmware_channel_service.dart::isDevToggleVisible`).

## Mirrored-with-firmware constants (P0 if drifted)

| `lib/config/ble_config.dart`              | `hardware/firmware/config.h` |
| ----------------------------------------- | ---------------------------- |
| `romServiceUuid`                          | `SERVICE_UUID_STR`           |
| `romDataCharacteristicUuid`               | `DATA_UUID_STR`              |
| `romTimeCharacteristicUuid`               | `TIME_UUID_STR`              |
| `romSyncCommand` (`[0x01]`)               | `BLE_CMD_SYNC_REQUEST`       |
| `calibrateCommand` (`[0x04]`)             | `BLE_CMD_CALIBRATE`          |
| `resetCommand` (`[0x05]`)                 | `BLE_CMD_FACTORY_RESET`      |

UUIDs compare lowercase, ignoring dashes. Any change requires touching both
sides **plus** [test/protocol/](../../test/protocol/) fixtures if the wire
shape moved.

## Local invariants

- All config classes are `abstract final class` with `static const`
  members — no instances, no mutation.
- No business logic here. If you need a value derived from runtime state,
  put it in a service.
- New config files must be re-exported from `app_config.dart` so existing
  `import 'package:smart_pet_tag/config/app_config.dart'` callers keep
  working.

## Common pitfalls

- Adding a `final` (non-`const`) constant — breaks `prefer_const_*` lints
  and tree-shaking.
- Hardcoding a UUID inline in a service instead of referencing the
  constant — drift detector can't catch it.
- Changing a UUID without changing `hardware/firmware/config.h` and
  re-flashing test devices. The app silently won't see existing tags.

## Off-limits without explicit ask

- BLE UUIDs and command bytes.
- `DatabaseConfig.version` — only goes up.
