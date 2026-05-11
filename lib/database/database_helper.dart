import 'package:sqflite/sqflite.dart';
import 'package:path/path.dart';
import 'package:smart_pet_tag/config/app_config.dart';

/// Singleton managing SQLite database initialization and access.
///
/// Handles database creation, schema setup, and provides
/// access to the database instance.
class DatabaseHelper {
  DatabaseHelper._();

  static final DatabaseHelper instance = DatabaseHelper._();
  static Database? _database;

  /// Returns database instance, initializing if necessary.
  Future<Database> get database async {
    _database ??= await _initDatabase();
    return _database!;
  }

  Future<Database> _initDatabase() async {
    try {
      final dbPath = await getDatabasesPath();
      final path = join(dbPath, DatabaseConfig.fileName);
      return await openDatabase(
        path,
        version: DatabaseConfig.version,
        onCreate: _createTables,
        onUpgrade: _upgradeTables,
      );
    } catch (e) {
      throw Exception('Failed to initialize database: $e');
    }
  }

  Future<void> _createTables(Database db, int version) async {
    try {
      await db.execute('''
        CREATE TABLE pets (
          id INTEGER PRIMARY KEY AUTOINCREMENT,
          tagId TEXT NOT NULL UNIQUE,
          petName TEXT NOT NULL,
          tagName TEXT NOT NULL,
          imagePath TEXT,
          petType TEXT,
          breed TEXT,
          sex TEXT,
          birthDate TEXT,
          ageInYearsStored INTEGER,
          calibratedAt TEXT,
          createdAt TEXT NOT NULL,
          updatedAt TEXT NOT NULL
        )
      ''');

      await db.execute('''
        CREATE TABLE activity_data (
          id INTEGER PRIMARY KEY AUTOINCREMENT,
          petId INTEGER NOT NULL,
          timestamp INTEGER NOT NULL,
          activeSec INTEGER NOT NULL,
          restSec INTEGER NOT NULL,
          totalSec INTEGER NOT NULL,
          activityIndex INTEGER NOT NULL,
          temperature INTEGER,
          batteryMv INTEGER,
          syncedAt TEXT,
          FOREIGN KEY (petId) REFERENCES pets (id) ON DELETE CASCADE,
          UNIQUE(petId, timestamp)
        )
      ''');

      await db.execute('''
        CREATE TABLE sync_history (
          id INTEGER PRIMARY KEY AUTOINCREMENT,
          petId INTEGER NOT NULL,
          syncStart TEXT NOT NULL,
          syncEnd TEXT,
          recordsSynced INTEGER NOT NULL DEFAULT 0,
          status TEXT NOT NULL,
          batteryMv INTEGER,
          FOREIGN KEY (petId) REFERENCES pets (id) ON DELETE CASCADE
        )
      ''');

      await db.execute(
        'CREATE INDEX idx_activity_pet_timestamp ON activity_data(petId, timestamp)',
      );
      await db.execute('CREATE INDEX idx_sync_pet ON sync_history(petId)');
      await db.execute('CREATE INDEX idx_pets_tagId ON pets(tagId)');
    } catch (e) {
      throw Exception('Failed to create database tables: $e');
    }
  }

  Future<void> _upgradeTables(
    Database db,
    int oldVersion,
    int newVersion,
  ) async {
    if (oldVersion < 2) {
      final columns = await db.rawQuery('PRAGMA table_info(activity_data)');
      final existing = columns.map((c) => c['name'] as String).toSet();

      for (final col in ['steps', 'posChanges', 'temperature', 'batteryMv']) {
        if (!existing.contains(col)) {
          await db.execute('ALTER TABLE activity_data ADD COLUMN $col INTEGER');
        }
      }
    }
    if (oldVersion < 3) {
      final petColumns = await db.rawQuery('PRAGMA table_info(pets)');
      final petExisting = petColumns.map((c) => c['name'] as String).toSet();
      if (!petExisting.contains('petType')) {
        await db.execute('ALTER TABLE pets ADD COLUMN petType TEXT');
      }
      if (!petExisting.contains('sex')) {
        await db.execute('ALTER TABLE pets ADD COLUMN sex TEXT');
      }
    }
    if (oldVersion < 4) {
      final petColumns = await db.rawQuery('PRAGMA table_info(pets)');
      final petExisting = petColumns.map((c) => c['name'] as String).toSet();
      if (!petExisting.contains('birthDate')) {
        await db.execute('ALTER TABLE pets ADD COLUMN birthDate TEXT');
      }
    }
    if (oldVersion < 5) {
      final petColumns = await db.rawQuery('PRAGMA table_info(pets)');
      final petExisting = petColumns.map((c) => c['name'] as String).toSet();
      if (!petExisting.contains('ageInYearsStored')) {
        await db.execute(
          'ALTER TABLE pets ADD COLUMN ageInYearsStored INTEGER',
        );
      }
    }
    if (oldVersion < 6) {
      final petColumns = await db.rawQuery('PRAGMA table_info(pets)');
      final petExisting = petColumns.map((c) => c['name'] as String).toSet();
      if (!petExisting.contains('breed')) {
        await db.execute('ALTER TABLE pets ADD COLUMN breed TEXT');
      }
    }
    if (oldVersion < 7) {
      final petColumns = await db.rawQuery('PRAGMA table_info(pets)');
      final petExisting = petColumns.map((c) => c['name'] as String).toSet();
      if (!petExisting.contains('calibratedAt')) {
        await db.execute('ALTER TABLE pets ADD COLUMN calibratedAt TEXT');
      }
    }
    if (oldVersion < 8) {
      final columns = await db.rawQuery('PRAGMA table_info(activity_data)');
      final existing = columns.map((c) => c['name'] as String).toSet();
      if (!existing.contains('totalMinutes')) {
        await db.execute(
          'ALTER TABLE activity_data ADD COLUMN totalMinutes INTEGER NOT NULL DEFAULT 60',
        );
      }
    }
    if (oldVersion < 9) {
      final columns = await db.rawQuery('PRAGMA table_info(activity_data)');
      final existing = columns.map((c) => c['name'] as String).toSet();
      if (!existing.contains('dataVersion')) {
        await db.execute(
          'ALTER TABLE activity_data ADD COLUMN dataVersion INTEGER NOT NULL DEFAULT 2',
        );
      }
    }
    if (oldVersion < 10) {
      await _migrateToMlp(db);
    }
    if (oldVersion < 11) {
      // v11: battery snapshot per sync — see DatabaseConfig.version comment
      // and the battery detail screen in `lib/screens/battery_detail_screen.dart`.
      final columns = await db.rawQuery('PRAGMA table_info(sync_history)');
      final existing = columns.map((c) => c['name'] as String).toSet();
      if (!existing.contains('batteryMv')) {
        await db.execute(
          'ALTER TABLE sync_history ADD COLUMN batteryMv INTEGER',
        );
      }
    }
  }

  /// MLP migration (schema v10).
  ///
  /// Rewrites `activity_data` from the old (sleep, rest, walk, run, steps, ...)
  /// shape into the MLP (activeSec, restSec, totalSec, activityIndex) shape.
  /// Historical rows are folded with the bridge defined in `docs/mlp-spec.md`:
  ///   activeSec     := walkSec + runSec
  ///   restSec       := sleepSec + restSec
  ///   totalSec      := totalMinutes (or 3600 if missing)
  ///   activityIndex := round(activeSec * 100 / max(totalSec, 1))
  ///
  /// Walk/run/steps/sleep/posChanges/dataVersion/totalMinutes columns are
  /// dropped — there is no legacy view after v10.
  Future<void> _migrateToMlp(Database db) async {
    await db.execute('''
      CREATE TABLE activity_data_v10 (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        petId INTEGER NOT NULL,
        timestamp INTEGER NOT NULL,
        activeSec INTEGER NOT NULL,
        restSec INTEGER NOT NULL,
        totalSec INTEGER NOT NULL,
        activityIndex INTEGER NOT NULL,
        temperature INTEGER,
        batteryMv INTEGER,
        syncedAt TEXT,
        FOREIGN KEY (petId) REFERENCES pets (id) ON DELETE CASCADE,
        UNIQUE(petId, timestamp)
      )
    ''');

    final cols = await db.rawQuery('PRAGMA table_info(activity_data)');
    final has = cols.map((c) => c['name'] as String).toSet();

    final rows = await db.query('activity_data');
    for (final row in rows) {
      final dv = (row['dataVersion'] as int?) ?? 2;

      final double rawSleep = (row['sleep'] as num?)?.toDouble() ?? 0;
      final double rawRest = (row['rest'] as num?)?.toDouble() ?? 0;
      final double rawWalk = (row['walk'] as num?)?.toDouble() ?? 0;
      final double rawRun = (row['run'] as num?)?.toDouble() ?? 0;
      final rawTotal = row['totalMinutes'] as int?;

      int sleepSec, restSec, walkSec, runSec, totalSec;
      if (dv >= 3) {
        sleepSec = rawSleep.round();
        restSec = rawRest.round();
        walkSec = rawWalk.round();
        runSec = rawRun.round();
        totalSec = rawTotal ?? 3600;
      } else if (rawTotal != null) {
        sleepSec = (rawSleep * 60).round();
        restSec = (rawRest * 60).round();
        walkSec = (rawWalk * 60).round();
        runSec = (rawRun * 60).round();
        totalSec = rawTotal * 60;
      } else {
        sleepSec = (rawSleep * 3600).round();
        restSec = (rawRest * 3600).round();
        walkSec = (rawWalk * 3600).round();
        runSec = (rawRun * 3600).round();
        totalSec = 3600;
      }

      final activeSec = (walkSec + runSec).clamp(0, 3600);
      final newRestSec = (sleepSec + restSec).clamp(0, 3600);
      final clampedTotal = totalSec.clamp(0, 3600);
      final activityIndex = clampedTotal > 0
          ? ((activeSec * 100 + clampedTotal ~/ 2) ~/ clampedTotal).clamp(
              0,
              100,
            )
          : 0;

      await db.insert('activity_data_v10', {
        'petId': row['petId'],
        'timestamp': row['timestamp'],
        'activeSec': activeSec,
        'restSec': newRestSec,
        'totalSec': clampedTotal,
        'activityIndex': activityIndex,
        'temperature': has.contains('temperature') ? row['temperature'] : null,
        'batteryMv': has.contains('batteryMv') ? row['batteryMv'] : null,
        'syncedAt': has.contains('syncedAt') ? row['syncedAt'] : null,
      }, conflictAlgorithm: ConflictAlgorithm.replace);
    }

    await db.execute('DROP TABLE activity_data');
    await db.execute('ALTER TABLE activity_data_v10 RENAME TO activity_data');
    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_activity_pet_timestamp '
      'ON activity_data(petId, timestamp)',
    );
  }

  /// Closes the database connection.
  Future<void> close() async {
    final db = await database;
    await db.close();
    _database = null;
  }
}
