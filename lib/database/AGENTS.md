# lib/database/ — Agent Notes

This is the **only** layer that talks to SQLite. Everything else goes
through [lib/services/storage_service.dart](../services/storage_service.dart).

> Read first: root [AGENTS.md](../../AGENTS.md).

## Hot files

- `database_helper.dart` — singleton, `_initDatabase`, `_createTables`,
  `_upgradeTables`. The current schema and the migration ladder live here.

## Local invariants

- **Schema version is in [lib/config/database_config.dart](../config/database_config.dart)**
  (`DatabaseConfig.version`). Currently `10` (MLP).
- **Any change to `_createTables` must:**
  1. Bump `DatabaseConfig.version`.
  2. Add a matching `if (oldVersion < N)` branch in `_upgradeTables` that
     migrates existing user data **without dropping rows**.
  3. Be exercised by a test (or at minimum a manual upgrade smoke).
- **The MLP `activity_data` shape is fixed**:
  `(id, petId, timestamp, activeSec, restSec, totalSec, activityIndex,
  temperature, batteryMv, syncedAt)` with `UNIQUE(petId, timestamp)` and
  `FOREIGN KEY (petId) REFERENCES pets(id) ON DELETE CASCADE`.
  `activeSec`/`restSec`/`totalSec`/`activityIndex` map byte-for-byte to the
  parser in [lib/services/hour_record_parser.dart](../services/hour_record_parser.dart).
- **Indexes already in place**: `idx_activity_pet_timestamp`,
  `idx_sync_pet`, `idx_pets_tagId`. Don't drop these without measuring.
- **No `walk`, `run`, `steps`, `sleep` columns.** The v10 migration
  collapsed them into active/rest/index per
  [docs/mlp-spec.md](../../docs/mlp-spec.md). Re-adding any of them is a
  product bug.

## Common pitfalls

- Adding a column in `_createTables` without bumping the version → existing
  installs miss the column and crash on insert.
- A migration that drops a column or rewrites data without `UPDATE ... WHERE`
  fences → silent data loss.
- Calling `db.execute` without `try/catch` for migration paths — any
  failure here bricks the app for that user (no retry).
- Building queries by string-concatenating user input. Always use parameter
  binding (`?` placeholders).

## Off-limits without explicit ask

- Dropping or renaming the `pets`, `activity_data`, or `sync_history`
  tables. Migrations only.
- Removing `ON DELETE CASCADE` from foreign keys.
- Lowering `DatabaseConfig.version` — there is no rollback path on user
  devices.
