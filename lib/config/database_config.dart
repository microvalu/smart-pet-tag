/// SQLite database configuration.
abstract final class DatabaseConfig {
  /// Name of the SQLite database file.
  static const String fileName = 'pet_tracker.db';

  /// Current database schema version for migrations.
  ///
  /// v10 (MLP): collapses sleep/walk/run/steps to active/rest + activityIndex.
  /// See `docs/mlp-spec.md` and the v10 branch in `_upgradeTables`.
  static const int version = 10;

  /// Maximum sync history records to retain per pet.
  static const int maxSyncHistoryRecords = 50;
}
