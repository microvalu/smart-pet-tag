/// SQLite database configuration.
abstract final class DatabaseConfig {
  /// Name of the SQLite database file.
  static const String fileName = 'pet_tracker.db';

  /// Current database schema version for migrations.
  static const int version = 6;

  /// Maximum sync history records to retain per pet.
  static const int maxSyncHistoryRecords = 50;
}
