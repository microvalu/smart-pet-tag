/// SQLite database configuration.
abstract final class DatabaseConfig {
  /// Name of the SQLite database file.
  static const String fileName = 'pet_tracker.db';

  /// Current database schema version for migrations.
  ///
  /// v10 (MLP): collapses sleep/walk/run/steps to active/rest + activityIndex.
  /// v11 (#60 battery-decay): adds `batteryMv` to `sync_history` so the
  /// battery detail screen plots one point per sync rather than per hour
  /// record. See `_upgradeTables` v11 branch.
  static const int version = 11;

  /// Maximum sync history records to retain per pet.
  static const int maxSyncHistoryRecords = 50;
}
