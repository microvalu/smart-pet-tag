/// Application configuration constants.
///
/// Centralizes all configuration values used throughout the application.
/// Values are organized by category for maintainability.
library;

/// Application metadata and versioning.
abstract final class AppInfo {
  /// Display name of the application.
  static const String name = 'Pet Tag Tracker';

  /// Current application version following semantic versioning.
  static const String version = '0.1.0';

  /// Build number for app stores.
  static const int buildNumber = 1;
}

/// Bluetooth Low Energy configuration for pet tag communication.
abstract final class BleConfig {
  /// UUID of the primary BLE service on pet tags.
  static const String serviceUuid = '4fafc201-1fb5-459e-8fcc-c5c9c331914b';

  /// UUID of the characteristic used for sync commands and data transfer.
  static const String syncCharacteristicUuid =
      'beb5483e-36e1-4688-b7f5-ea07361b26a8';

  // --- ROM tag (PET-TRACKER-ROM firmware: 55-byte daily log) ---
  /// Service UUID for ROM-style pet tags (daily log + time sync).
  static const String romServiceUuid = '4b9131c3-c9c5-cc8f-9e45-b51f01c2af4f';

  /// Daily log characteristic: READ + NOTIFY, 55-byte CompactDailyLog.
  static const String romDailyCharacteristicUuid =
      'a9261b36-07ea-f5b7-8846-e1363e48b5be';

  /// Time / real-time characteristic: WRITE + NOTIFY (time sync, commands).
  static const String romTimeCharacteristicUuid =
      'e2a895f0-c1b1-4a2e-8a5e-2b6e6b6b7b8b';

  /// Name prefix pattern for identifying pet tag devices during scan.
  static const String deviceNamePrefix = 'PET-';

  /// Command to initiate data synchronization from tag.
  static const String syncStartCommand = 'SYNC_START';

  /// Command to stop data synchronization.
  static const String syncStopCommand = 'SYNC_STOP';

  /// Duration to scan for BLE devices.
  static const Duration scanTimeout = Duration(seconds: 10);

  /// Minimum RSSI (signal strength) to show a device. Only devices with
  /// signal stronger than this are listed (e.g. -80 = nearby, -90 = far).
  /// Values are negative dBm; higher (closer to 0) = closer.
  static const int minRssi = -85;

  /// Maximum time to wait for device connection.
  static const Duration connectionTimeout = Duration(seconds: 10);

  /// Maximum time allowed for complete sync operation.
  static const Duration syncTimeout = Duration(minutes: 5);

  /// Delay after enabling notifications before sending commands.
  static const Duration notifySetupDelay = Duration(milliseconds: 200);

  /// Delay after disconnecting to ensure clean state.
  static const Duration disconnectDelay = Duration(milliseconds: 500);
}

/// SQLite database configuration.
abstract final class DatabaseConfig {
  /// Name of the SQLite database file.
  static const String fileName = 'pet_tracker.db';

  /// Current database schema version for migrations.
  static const int version = 1;

  /// Maximum sync history records to retain per pet.
  static const int maxSyncHistoryRecords = 50;
}

/// Image handling configuration.
abstract final class ImageConfig {
  /// Maximum width for resized pet images in pixels.
  static const int maxWidth = 800;

  /// Maximum height for resized pet images in pixels.
  static const int maxHeight = 800;

  /// JPEG compression quality (0-100).
  static const int quality = 85;

  /// Directory name for storing pet images.
  static const String storageDirectory = 'pet_images';
}

/// Activity data validation and processing configuration.
abstract final class ActivityConfig {
  /// Tolerance for activity percentage sum validation (5%).
  static const double validationTolerance = 0.05;

  /// Maximum activity records to process in a single sync batch.
  static const int maxRecordsPerSync = 1000;

  /// Default daily activity goal in minutes.
  static const int dailyGoalMinutes = 120;
}

/// User interface layout and sizing constants.
abstract final class UiConfig {
  /// Standard horizontal/vertical padding.
  static const double paddingSmall = 8.0;
  static const double paddingMedium = 16.0;
  static const double paddingLarge = 24.0;
  static const double paddingXLarge = 32.0;

  /// Standard border radius values.
  static const double radiusSmall = 8.0;
  static const double radiusMedium = 12.0;
  static const double radiusLarge = 16.0;
  static const double radiusXLarge = 20.0;

  /// Icon sizes.
  static const double iconSmall = 16.0;
  static const double iconMedium = 20.0;
  static const double iconLarge = 24.0;
  static const double iconXLarge = 36.0;

  /// Pet photo sizes.
  static const double photoSmall = 80.0;
  static const double photoMedium = 100.0;
  static const double photoLarge = 120.0;

  /// Chart dimensions.
  static const double chartHeight = 180.0;
  static const double chartBarWidth = 8.0;

  /// Animation durations.
  static const Duration animationFast = Duration(milliseconds: 200);
  static const Duration animationNormal = Duration(milliseconds: 300);
  static const Duration animationSlow = Duration(milliseconds: 500);
}

/// Input validation constraints.
abstract final class ValidationConfig {
  /// Maximum length for pet names.
  static const int maxPetNameLength = 50;

  /// Maximum length for tag names.
  static const int maxTagNameLength = 50;

  /// Maximum length for breed names.
  static const int maxBreedLength = 100;
}

/// Activity display labels mapping raw types to user-friendly names.
abstract final class ActivityLabels {
  /// Label for sleep + rest combined activity.
  static const String rest = 'Rest';

  /// Label for light activity (rest category from tag).
  static const String pottering = 'Pottering';

  /// Label for walk + run combined activity.
  static const String play = 'Play';
}
