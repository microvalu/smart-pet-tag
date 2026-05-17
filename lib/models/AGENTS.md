# lib/models/ — Agent Notes

Plain Dart data classes. They sit between the parser, the database, and
the UI — touching them touches all three.

> Read first: root [AGENTS.md](../../AGENTS.md), then [README.md](README.md).

## Hot files

- `activity_hour.dart` — one hour of pet motion. Constructed from
  `HourRecordParsed` via `ActivityHour.fromHourRecord`; round-trips through
  `toMap()` / `fromMap()` for SQLite.
- `pet_model.dart` — pet record (tagId, calibrated state, etc.).
- `sync_progress.dart` — UI-side progress events.
- `firmware_release.dart` — one published firmware image parsed from the
  `firmware/{prod,dev}` Firestore manifest. Used only by
  [lib/services/firmware_release_service.dart](../services/firmware_release_service.dart).
  **Not** persisted to SQLite; lives outside the parser ↔ DB ↔ UI triangle
  that constrains the rest of the models in this directory.

## Local invariants

- **`ActivityHour` is the MLP shape.** Fields: `activeSec`, `restSec`,
  `totalSec`, `activityIndex` (0..100), optional `temperature`,
  `batteryMv`, `syncedAt`. No `walk`, `run`, `steps`, or `sleep`.
- **`activityIndex` is read verbatim from firmware.** The app never
  recomputes it from `activeSec/totalSec`. Keeps one source of truth.
- **`timestamp` is hour-aligned unix seconds**, not milliseconds.
- The model is **lossless against the DB row and against `HourRecordParsed`**:
  - DB columns ↔ field names: `lib/database/database_helper.dart`
    `_createTables` activity_data block must match `toMap()`.
  - Parser fields ↔ model fields: `fromHourRecord` is the bridge.
- `ActivityHour` validates inputs in the constructor (e.g. negative
  seconds throw `ArgumentError`). Preserve those checks; `BleService`
  catches them in the sync path to skip bad records gracefully.

## Common pitfalls

- Adding a field to the model without adding the SQLite column **and** the
  parser field at the same time. All three move together.
- Computing `activityIndex` in Dart instead of trusting the firmware value.
- Treating `timestamp` as ms — the constructor and DB both expect seconds.
- Adding fields that re-introduce gait labels (walk/run/sleep/steps) — see
  [docs/mlp-spec.md](../../docs/mlp-spec.md).

## Tests that gate changes here

- `test/unit/models/activity_hour_test.dart` — round-trip and validation.
- `test/protocol/hour_record_protocol_test.dart` — fixture vectors must
  parse → round-trip into `ActivityHour` consistently.

## Off-limits without explicit ask

- The `ActivityHour` field set. Add columns to the DB and parser first,
  then bring the model along.
- Negative-value validation in the constructor.
