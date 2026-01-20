# database/ - Database Layer

SQLite database setup and schema management.

## Files

### `database_helper.dart`
Database initialization and schema.

**Responsibilities:**
- Database creation
- Table schema definition
- Index creation
- Migration management (future)

**Tables:**
- `pets` - Pet information
- `activity_data` - Hourly activity records
- `sync_history` - Sync operation logs

**Indexes:**
- `idx_activity_pet_timestamp` - Activity queries
- `idx_sync_pet` - Sync history queries
- `idx_pets_tagId` - Pet lookup by tag

**Usage:**
```dart
final dbHelper = DatabaseHelper.instance;
final db = await dbHelper.database;
```

## Schema

See `database_helper.dart` for full schema. Key points:
- Foreign keys with CASCADE delete
- Unique constraints (petId + timestamp)
- Timestamps stored as ISO8601 strings
- Unix timestamps for activity data

## Migrations

Currently version 1. For future migrations:
1. Increment `databaseVersion`
2. Add migration logic in `onUpgrade` callback
3. Update schema in `_createDB`
