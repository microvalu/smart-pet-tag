import 'package:sqflite/sqflite.dart';
import 'package:path/path.dart';

/// Singleton database helper managing SQLite database initialization and schema.
///
/// Provides access to the database instance and handles table creation.
class DatabaseHelper {
  /// Singleton instance of [DatabaseHelper].
  static final DatabaseHelper instance = DatabaseHelper._init();

  static Database? _database;

  DatabaseHelper._init();

  /// Gets database instance, initializing if necessary.
  Future<Database> get database async {
    if (_database != null) return _database!;
    _database = await _initDB('pettag.db');
    return _database!;
  }

  /// Initializes database at the specified path.
  Future<Database> _initDB(String filePath) async {
    final dbPath = await getDatabasesPath();
    final path = join(dbPath, filePath);

    return await openDatabase(
      path,
      version: 1,
      onCreate: _createDB,
    );
  }

  /// Creates all database tables and indexes.
  Future<void> _createDB(Database db, int version) async {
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
  }

  /// Closes database connection.
  Future<void> close() async {
    final db = await database;
    await db.close();
  }
}
