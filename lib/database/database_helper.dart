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
          sleep REAL NOT NULL,
          rest REAL NOT NULL,
          walk REAL NOT NULL,
          run REAL NOT NULL,
          totalMinutes INTEGER NOT NULL DEFAULT 60,
          dataVersion INTEGER NOT NULL DEFAULT 2,
          steps INTEGER,
          posChanges INTEGER,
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
  }

  /// Closes the database connection.
  Future<void> close() async {
    final db = await database;
    await db.close();
    _database = null;
  }
}
