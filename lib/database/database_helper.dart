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
      await db.execute('ALTER TABLE activity_data ADD COLUMN steps INTEGER');
      await db.execute(
        'ALTER TABLE activity_data ADD COLUMN posChanges INTEGER',
      );
      await db.execute(
        'ALTER TABLE activity_data ADD COLUMN temperature INTEGER',
      );
      await db.execute(
        'ALTER TABLE activity_data ADD COLUMN batteryMv INTEGER',
      );
    }
  }

  /// Closes the database connection.
  Future<void> close() async {
    final db = await database;
    await db.close();
    _database = null;
  }
}
