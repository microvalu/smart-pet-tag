/// Application-wide constants.
///
/// Centralizes all constant values used throughout the app to improve
/// maintainability and avoid magic numbers/strings.
class AppConstants {
  AppConstants._();

  /// App information
  static const String appName = 'Pet Tag Tracker';
  static const String appVersion = '0.1.0';

  /// BLE Configuration
  static const String smart-pet-tagNamePrefix = 'smart-pet-tag-';
  static const String serviceUuid = '4fafc201-1fb5-459e-8fcc-c5c9c331914b';
  static const String syncCharacteristicUuid =
      'beb5483e-36e1-4688-b7f5-ea07361b26a8';

  /// BLE Commands
  static const String commandSyncStart = 'SYNC_START';
  static const String commandSyncStop = 'SYNC_STOP';

  /// Timeouts
  static const Duration bleScanTimeout = Duration(seconds: 10);
  static const Duration bleConnectionTimeout = Duration(seconds: 10);
  static const Duration syncTimeout = Duration(minutes: 5);

  /// Database
  static const String databaseName = 'smart-pet-tag.db';
  static const int databaseVersion = 1;

  /// UI Constants
  static const double defaultPadding = 16.0;
  static const double defaultBorderRadius = 12.0;
  static const int maxPetNameLength = 50;
  static const int maxTagNameLength = 50;

  /// Activity Data
  static const double activityTolerance = 0.05; // 5% tolerance for validation
  static const int maxActivityRecordsPerSync = 1000;

  /// Image Configuration
  static const int maxImageWidth = 800;
  static const int maxImageHeight = 800;
  static const int imageQuality = 85;

  /// Sync History
  static const int maxSyncHistoryRecords = 50;
}
