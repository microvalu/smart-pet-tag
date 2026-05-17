/// Bluetooth Low Energy configuration for pet tag communication.
///
/// MLP wire format only — see `docs/mlp-spec.md`. The tag exposes
/// a single GATT service ([romServiceUuid]) with two characteristics:
/// data (NOTIFY 15-byte `HourRecord` v4) and time (WRITE 7B / 1B commands).
abstract final class BleConfig {
  /// Service UUID for PET-TRACKER-ROM tags (hourly data + time/commands).
  static const String romServiceUuid = '4b9131c3-c9c5-cc8f-9e45-b51f01c2af4f';

  /// Standard BLE Battery Service (`0x180F`). The firmware writes a live
  /// battery percentage here on each connect via Bluefruit's `blebas`. The
  /// app reads this on connect to get a CURRENT cell state — `HourRecord`s
  /// only carry battery readings at the hour boundary, so the historical
  /// path stays stale between hour writes. See #45.
  static const String batteryServiceUuid =
      '0000180f-0000-1000-8000-00805f9b34fb';

  /// Standard Battery Level characteristic (`0x2A19`): READ + NOTIFY,
  /// one byte 0..100 (percent). Computed in firmware via the same piecewise
  /// CR2477 curve used by `lib/utils/battery_curve.dart`.
  static const String batteryLevelCharacteristicUuid =
      '00002a19-0000-1000-8000-00805f9b34fb';

  /// Standard BLE Device Information Service (`0x180A`). The firmware
  /// exposes manufacturer + software revision here via Bluefruit's
  /// `BLEDis` (see [hardware/firmware/ble_handler.cpp]). The app reads
  /// the software revision on connect to surface the current firmware
  /// version (used by the OTA UI to decide whether an update is needed).
  static const String disServiceUuid = '0000180a-0000-1000-8000-00805f9b34fb';

  /// Standard Software Revision String characteristic (`0x2A28`).
  /// Firmware writes `FW_VERSION_STR` (semver, e.g. `"3.0.0"`) here at
  /// `ble_init()` time. The firmware-update flow reads this both BEFORE
  /// flashing (to display current version) and AFTER reconnect (to
  /// verify the new image is running).
  ///
  /// We standardise on Software Revision (0x2A28) rather than Firmware
  /// Revision (0x2A26) because Bluefruit's `BLEDis::setSoftwareRev` is
  /// what the firmware actually populates today.
  static const String softwareRevisionCharacteristicUuid =
      '00002a28-0000-1000-8000-00805f9b34fb';

  /// Data characteristic: READ + NOTIFY, 15-byte `HourRecord` v4.
  static const String romDataCharacteristicUuid =
      'a9261b36-07ea-f5b7-8846-e1363e48b5be';

  /// Time characteristic: WRITE + NOTIFY (time sync, calibrate, reset, sync).
  static const String romTimeCharacteristicUuid =
      'e2a895f0-c1b1-4a2e-8a5e-2b6e6b6b7b8b';

  /// Name prefix pattern for identifying pet tag devices during scan.
  static const String deviceNamePrefix = 'PET-';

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

  /// Android: extra idle after notify setup before ROM sync traffic (reduces
  /// GATT_ERROR 133 on some stacks when writes follow notify too tightly).
  static const Duration androidRomSyncNotifyExtraDelay = Duration(
    milliseconds: 180,
  );

  /// Android: extra idle after [romPreSyncDelay] before the 0x01 sync write.
  static const Duration androidRomSyncPreCommandExtraDelay = Duration(
    milliseconds: 220,
  );

  /// Warmup before ROM sync request after connect/time-sync.
  /// Gives firmware time to roll at least one accelerated hour in test mode.
  static const Duration romPreSyncDelay = Duration(milliseconds: 1200);

  /// Delay after disconnecting to ensure clean state.
  static const Duration disconnectDelay = Duration(milliseconds: 500);

  /// Sync command byte for ROM tag (0x01).
  static const List<int> romSyncCommand = [0x01];

  /// Command to trigger accelerometer calibration on the tag.
  static const List<int> calibrateCommand = [0x04];

  /// Duration the tag needs to complete calibration.
  static const Duration calibrationDuration = Duration(seconds: 5);

  /// Command to factory-reset the tag.
  static const List<int> resetCommand = [0x05];

  // --- Post-mortem log (#26 forensics) ---

  /// Command to ask the tag to stream `/postmortem.log` over the data
  /// characteristic. Pairs with `BLE_CMD_READ_POSTMORTEM` (0x06) on the
  /// firmware side. See `docs/postmortem-log-design.md` for the wire format.
  static const List<int> readPostMortemCommand = [0x06];

  /// Maximum time allowed for a complete post-mortem retrieval. Generous —
  /// the file is ~32 KB streamed at ~50 ms/notify pacing, so the happy path
  /// finishes in well under a minute. The cap exists so a flaky link can't
  /// hang the UI forever.
  static const Duration postMortemReadTimeout = Duration(seconds: 90);

  /// On-disk file format constants — must mirror `hardware/firmware/config.h`.
  /// Bumping any of these is a coordinated firmware + app change.
  static const int postMortemHeaderSize = 16;
  static const int postMortemEntrySize = 64;
  static const int postMortemFormatVersion = 1;
  static const int postMortemMagic = 0x504D4C47; // 'GLPM' little-endian
}
