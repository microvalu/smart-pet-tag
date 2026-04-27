/// Bluetooth Low Energy configuration for pet tag communication.
abstract final class BleConfig {
  /// UUID of the primary BLE service on pet tags.
  static const String serviceUuid = '4fafc201-1fb5-459e-8fcc-c5c9c331914b';

  /// UUID of the characteristic used for sync commands and data transfer.
  static const String syncCharacteristicUuid =
      'beb5483e-36e1-4688-b7f5-ea07361b26a8';

  // --- ROM tag (PET-TRACKER-ROM firmware) ---
  /// Service UUID for ROM-style pet tags (hourly data + time sync).
  static const String romServiceUuid = '4b9131c3-c9c5-cc8f-9e45-b51f01c2af4f';

  /// Data characteristic: READ + NOTIFY, 14-byte HourRecord v1 (or legacy 55-byte daily log).
  static const String romDailyCharacteristicUuid =
      'a9261b36-07ea-f5b7-8846-e1363e48b5be';

  /// Time characteristic: WRITE + NOTIFY (time sync, calibrate, reset, sync).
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

  /// Warmup before ROM sync request after connect/time-sync.
  /// Gives firmware time to roll at least one accelerated hour in test mode.
  static const Duration romPreSyncDelay = Duration(milliseconds: 1200);

  /// Delay after disconnecting to ensure clean state.
  static const Duration disconnectDelay = Duration(milliseconds: 500);

  // --- Auto-sync ---

  /// How often to scan for known tags when auto-sync is enabled.
  /// Kept short so the phone is always looking for pet tags.
  static const Duration autoSyncScanInterval = Duration(minutes: 1);

  /// BLE scan window during auto-sync (shorter than manual scan).
  static const Duration autoSyncScanDuration = Duration(seconds: 6);

  /// Minimum time between syncs for the same tag.
  static const Duration autoSyncCooldown = Duration(minutes: 30);

  /// Minimum RSSI to trigger auto-sync (closer than general scan filter).
  static const int autoSyncMinRssi = -75;

  /// Sync command byte for ROM tag (0x01).
  static const List<int> romSyncCommand = [0x01];

  /// Command to trigger accelerometer calibration on the tag.
  static const List<int> calibrateCommand = [0x04];

  /// Duration the tag needs to complete calibration.
  static const Duration calibrationDuration = Duration(seconds: 5);

  /// Command to factory-reset the tag.
  static const List<int> resetCommand = [0x05];
}
