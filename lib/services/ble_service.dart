import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter_blue_plus/flutter_blue_plus.dart';
import 'package:smart_pet_tag/config/app_config.dart';
import 'package:smart_pet_tag/models/activity_hour.dart';
import 'package:smart_pet_tag/services/hour_record_parser.dart';

/// Thrown by [BleService.performRomSync] when no record-bearing notify
/// arrives within [BleConfig.romSyncStallTimeout] after the sync command.
/// Distinct from a generic transport exception so the sync screen can show
/// a tailored "move closer / try again" message instead of a raw error.
class BleSyncStalledException implements Exception {
  const BleSyncStalledException();

  @override
  String toString() =>
      'Sync stalled — no data from the tag. Move closer and tap Try again.';
}

/// Manages Bluetooth Low Energy communication with PET-TRACKER-ROM tags.
///
/// MLP wire format only: 15-byte `HourRecord` v4 records over the ROM
/// data characteristic (NOTIFY) and 7-byte time / single-byte commands
/// over the ROM time characteristic (WRITE).
///
/// There is no JSON sync path and no legacy daily-log path —
/// see `docs/mlp-spec.md`.
class BleService {
  BluetoothDevice? _connectedDevice;
  BluetoothCharacteristic? _dataCharacteristic;
  BluetoothCharacteristic? _timeCharacteristic;
  StreamSubscription<List<int>>? _dataNotifySubscription;
  StreamSubscription<List<ScanResult>>? _scanResultsSubscription;
  final Map<String, String> _deviceNameCache = {};

  final _activityDataController = StreamController<ActivityHour>.broadcast();
  final _connectionStateController = StreamController<bool>.broadcast();
  final _scanResultsController = StreamController<List<ScanResult>>.broadcast();
  final _syncProgressController =
      StreamController<Map<String, dynamic>>.broadcast();
  final _tagDataDebugController =
      StreamController<Map<String, dynamic>>.broadcast();

  static const int _maxTagDataDebugEntries = 200;
  final List<Map<String, dynamic>> _lastTagDataDebug = [];

  Future<List<ActivityHour>>? _romSyncInFlight;

  /// Stream of activity records received during sync.
  Stream<ActivityHour> get activityDataStream => _activityDataController.stream;

  /// Stream of raw payloads received from the tag (for debug UI).
  Stream<Map<String, dynamic>> get tagDataDebugStream =>
      _tagDataDebugController.stream;

  /// Last [tagDataDebugStream] entries (for debug popup).
  List<Map<String, dynamic>> get lastTagDataDebugEntries =>
      List.unmodifiable(_lastTagDataDebug);

  /// Clears the in-memory debug log.
  void clearTagDataDebug() {
    _lastTagDataDebug.clear();
  }

  /// True if the connected device exposes the ROM data characteristic.
  bool get hasRomDataCharacteristic => _dataCharacteristic != null;

  /// True if the connected device exposes the ROM time characteristic.
  bool get hasRomTimeCharacteristic => _timeCharacteristic != null;

  /// Sends the current device date/time to the tag.
  /// Packet format: 7 bytes — year (uint16 LE), month, day, hour, minute, second.
  /// Doubles as the sync ACK after the end marker.
  Future<bool> syncTimeToTag() async {
    if (_timeCharacteristic == null) return false;
    try {
      final now = DateTime.now();
      final bytes = <int>[
        now.year & 0xFF,
        (now.year >> 8) & 0xFF,
        now.month,
        now.day,
        now.hour,
        now.minute,
        now.second,
      ];
      await _timeCharacteristic!.write(bytes, withoutResponse: false);
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<bool> _syncTimeToTagWithRetry({
    int attempts = 3,
    Duration retryDelay = const Duration(milliseconds: 120),
  }) async {
    for (var i = 0; i < attempts; i++) {
      if (await syncTimeToTag()) return true;
      if (i < attempts - 1) {
        await Future<void>.delayed(retryDelay);
      }
    }
    return false;
  }

  /// Triggers the ROM tag to send `HourRecord` v4 frames via notifications.
  /// Use this for the debug "Read from tag" button.
  Future<bool> triggerRomDataRequest() async {
    if (_timeCharacteristic == null) return false;
    try {
      await _timeCharacteristic!.write(
        BleConfig.romSyncCommand,
        withoutResponse: false,
      );
      return true;
    } catch (_) {
      return false;
    }
  }

  void _pushHourRecordDebug(List<int> rawBytes) {
    final rawHex = rawBytes
        .map((b) => b.toRadixString(16).padLeft(2, '0'))
        .join(' ');
    final isEnd = HourRecordParser.isEndMarkerBytes(rawBytes);
    final parsed = isEnd ? null : HourRecordParser.parse(rawBytes);
    final debugEntry = {
      'time': DateTime.now().toIso8601String(),
      'raw': rawHex,
      'type': 'hour_record',
      'parsed': parsed?.toString(),
      'isEndMarker': isEnd,
    };
    _lastTagDataDebug.add(debugEntry);
    if (_lastTagDataDebug.length > _maxTagDataDebugEntries) {
      _lastTagDataDebug.removeAt(0);
    }
    _tagDataDebugController.add(debugEntry);
  }

  /// Stream of connection state changes.
  /// Emits current state immediately when listened, then any future changes.
  Stream<bool> get connectionStateStream => Stream<bool>.fromFuture(
    Future.value(isConnected),
  ).asyncExpand((_) => _connectionStateController.stream);

  /// Stream of scan results filtered to pet tags only.
  Stream<List<ScanResult>> get scanResultsStream =>
      _scanResultsController.stream;

  /// Stream of sync progress updates.
  Stream<Map<String, dynamic>> get syncProgressStream =>
      _syncProgressController.stream;

  /// Whether currently connected to a device.
  bool get isConnected => _connectedDevice != null;

  /// Currently connected device, if any.
  BluetoothDevice? get connectedDevice => _connectedDevice;

  /// Starts scanning for pet tag devices.
  Future<void> startScan() async {
    await FlutterBluePlus.stopScan();
    await _scanResultsSubscription?.cancel();
    _scanResultsSubscription = FlutterBluePlus.scanResults.listen((results) {
      _cacheDeviceNames(results);
      final petTags = _filterPetTags(results);
      _scanResultsController.add(petTags);
    });

    await FlutterBluePlus.startScan(
      timeout: BleConfig.scanTimeout,
      androidUsesFineLocation: true,
    );
  }

  void _cacheDeviceNames(List<ScanResult> results) {
    for (final result in results) {
      final deviceId = result.device.remoteId.str;
      final advName = result.advertisementData.advName;
      final platformName = result.device.platformName;

      if (advName.isNotEmpty && !_deviceNameCache.containsKey(deviceId)) {
        _deviceNameCache[deviceId] = advName;
      } else if (platformName.isNotEmpty &&
          !_deviceNameCache.containsKey(deviceId)) {
        _deviceNameCache[deviceId] = platformName;
      }
    }
  }

  List<ScanResult> _filterPetTags(List<ScanResult> results) {
    final connectedId = _connectedDevice?.remoteId.str;
    return results.where((result) {
      if (connectedId != null && result.device.remoteId.str == connectedId) {
        return false;
      }
      if (result.rssi < BleConfig.minRssi) return false;

      final name = _getDeviceDisplayName(result);
      final nameMatches =
          name.isNotEmpty &&
          (name.startsWith(BleConfig.deviceNamePrefix) ||
              name.toLowerCase().contains('pet') ||
              name.toLowerCase().contains('tag'));

      final serviceMatches = result.advertisementData.serviceUuids.any((uuid) {
        return uuid.toString().toLowerCase() ==
            BleConfig.romServiceUuid.toLowerCase();
      });

      return nameMatches || serviceMatches;
    }).toList();
  }

  String _getDeviceDisplayName(ScanResult result) {
    final advName = result.advertisementData.advName;
    final platformName = result.device.platformName;
    final cachedName = _deviceNameCache[result.device.remoteId.str];

    if (advName.isNotEmpty) return advName;
    if (platformName.isNotEmpty) return platformName;
    return cachedName ?? '';
  }

  Future<void> stopScan() async {
    await FlutterBluePlus.stopScan();
    await _scanResultsSubscription?.cancel();
    _scanResultsSubscription = null;
  }

  /// Scans for a pet tag by ID and returns the matching [ScanResult], or the
  /// first available result as fallback. Returns null if no devices found.
  Future<ScanResult?> scanForTag(String tagId) async {
    await startScan();

    List<ScanResult>? scanResults;
    try {
      await Future<void>.delayed(const Duration(seconds: 2));
      scanResults = await scanResultsStream
          .timeout(const Duration(seconds: 10))
          .first;
    } catch (_) {
      try {
        await startScan();
        await Future<void>.delayed(const Duration(seconds: 2));
        scanResults = await scanResultsStream
            .timeout(const Duration(seconds: 8))
            .first;
      } catch (_) {
        await stopScan();
        return null;
      }
    }

    await stopScan();

    if (scanResults.isEmpty) return null;
    final results = scanResults;

    try {
      return results.firstWhere((r) => r.device.remoteId.str == tagId);
    } catch (_) {
      return results.isNotEmpty ? results.first : null;
    }
  }

  /// Connects to the specified BLE device.
  Future<bool> connectToDevice(BluetoothDevice device) async {
    try {
      await device.connect(timeout: BleConfig.connectionTimeout);
      _connectedDevice = device;
      _connectionStateController.add(true);

      _cacheConnectedDeviceName(device);
      _setupDisconnectionListener(device);
      await _discoverAndSubscribe();

      return true;
    } catch (_) {
      _connectionStateController.add(false);
      return false;
    }
  }

  void _cacheConnectedDeviceName(BluetoothDevice device) {
    try {
      final platformName = device.platformName;
      if (platformName.isNotEmpty) {
        _deviceNameCache[device.remoteId.str] = platformName;
      }
    } catch (_) {}
  }

  void _setupDisconnectionListener(BluetoothDevice device) {
    device.connectionState.listen((state) {
      if (state == BluetoothConnectionState.disconnected) {
        _connectedDevice = null;
        _connectionStateController.add(false);
      }
    });
  }

  Future<void> _discoverAndSubscribe() async {
    if (_connectedDevice == null) return;

    final services = await _connectedDevice!.discoverServices();
    final romSvcLower = BleConfig.romServiceUuid.toLowerCase();
    final dataCharLower = BleConfig.romDataCharacteristicUuid.toLowerCase();
    final timeCharLower = BleConfig.romTimeCharacteristicUuid.toLowerCase();

    for (final service in services) {
      if (service.uuid.toString().toLowerCase() != romSvcLower) continue;

      for (final characteristic in service.characteristics) {
        final cu = characteristic.uuid.toString().toLowerCase();
        if (cu == dataCharLower) {
          _dataCharacteristic = characteristic;
          await characteristic.setNotifyValue(true);
          _dataNotifySubscription?.cancel();
          _dataNotifySubscription = characteristic.lastValueStream.listen((
            value,
          ) {
            if (value.length == HourRecordParser.recordSize) {
              _pushHourRecordDebug(value);
            }
          });
        } else if (cu == timeCharLower) {
          _timeCharacteristic = characteristic;
        }
      }
    }

    if (_timeCharacteristic != null) {
      await Future<void>.delayed(BleConfig.notifySetupDelay);
      await _syncTimeToTagWithRetry();
    }
  }

  /// Returns cached device name for the given device ID.
  String? getDeviceName(String deviceId) => _deviceNameCache[deviceId];

  /// ROM sync: 7B time → 0x01 → notifies of 15B v4 records → 15B end marker → 7B time ACK.
  ///
  /// Emits progress on [syncProgressStream] as records arrive
  /// (`{'type': 'progress', 'records': N}`), so the UI can tick a live count
  /// instead of a static spinner.
  ///
  /// Throws [BleSyncStalledException] if no record-bearing notify arrives
  /// within [BleConfig.romSyncStallTimeout] after the sync command — the
  /// connection is dropped first so the tag can leave its `SYNC_WAIT_ACK`
  /// state cleanly. Empty list on other transport failures.
  Future<List<ActivityHour>> performRomSync(int petId) {
    return _romSyncInFlight ??= _performRomSyncBody(petId);
  }

  Future<List<ActivityHour>> _performRomSyncBody(int petId) async {
    try {
      if (_timeCharacteristic == null || _dataCharacteristic == null) {
        return [];
      }

      final records = <ActivityHour>[];
      final completer = Completer<List<ActivityHour>>();
      var receivedEndMarker = false;

      StreamSubscription<List<int>>? sub;
      Timer? timeout;
      Timer? stallTimer;

      void cancelStall() {
        stallTimer?.cancel();
        stallTimer = null;
      }

      void armStallTimer() {
        cancelStall();
        if (receivedEndMarker || completer.isCompleted) return;
        stallTimer = Timer(BleConfig.romSyncStallTimeout, () async {
          if (completer.isCompleted) return;
          await sub?.cancel();
          timeout?.cancel();
          cancelStall();
          _syncProgressController.add(<String, dynamic>{
            'type': 'error',
            'message': 'sync_stalled',
            'totalRecords': records.length,
          });
          // Drop the link so the tag can leave SYNC_WAIT_ACK on its side.
          // The firmware backstop (SYNC_ACK_DEADLINE_MS) covers the case
          // where disconnect itself fails to land.
          await disconnect();
          if (!completer.isCompleted) {
            completer.completeError(const BleSyncStalledException());
          }
        });
      }

      await _dataCharacteristic!.setNotifyValue(true);
      await Future<void>.delayed(BleConfig.notifySetupDelay);
      if (defaultTargetPlatform == TargetPlatform.android) {
        await Future<void>.delayed(BleConfig.androidRomSyncNotifyExtraDelay);
      }

      sub = _dataCharacteristic!.onValueReceived.listen((value) {
        // Treat empty notifies as non-progress: re-arming on them would let
        // a tag wedged sending only keepalives defeat the stall guard.
        if (value.isEmpty) return;
        if (HourRecordParser.isEndMarkerBytes(value)) {
          receivedEndMarker = true;
          sub?.cancel();
          timeout?.cancel();
          cancelStall();
          if (!completer.isCompleted) completer.complete(records);
          return;
        }
        if (value.length == HourRecordParser.recordSize) {
          _pushHourRecordDebug(value);
          final parsed = HourRecordParser.parse(value);
          if (parsed != null && !parsed.isEndMarker) {
            try {
              records.add(ActivityHour.fromHourRecord(parsed, petId));
              _activityDataController.add(records.last);
              _syncProgressController.add(<String, dynamic>{
                'type': 'progress',
                'records': records.length,
              });
              // Real progress; reset the stall window.
              armStallTimer();
            } on ArgumentError catch (e, st) {
              debugPrint('BleService: skipped bad HourRecord: $e\n$st');
            }
          }
        }
      });

      timeout = Timer(BleConfig.syncTimeout, () {
        sub?.cancel();
        cancelStall();
        if (!completer.isCompleted) completer.complete(records);
      });

      if (!await _syncTimeToTagWithRetry()) {
        await sub.cancel();
        timeout.cancel();
        cancelStall();
        return [];
      }

      await Future<void>.delayed(BleConfig.romPreSyncDelay);
      if (defaultTargetPlatform == TargetPlatform.android) {
        await Future<void>.delayed(
          BleConfig.androidRomSyncPreCommandExtraDelay,
        );
      }

      try {
        await _timeCharacteristic!.write(
          BleConfig.romSyncCommand,
          withoutResponse: false,
        );
      } catch (_) {
        await sub.cancel();
        timeout.cancel();
        cancelStall();
        return [];
      }

      // Arm the stall guard now: from this point a silent tag is a stall.
      armStallTimer();

      final result = await completer.future;

      if (receivedEndMarker) {
        if (!await _syncTimeToTagWithRetry()) {
          await sub.cancel();
          timeout.cancel();
          cancelStall();
          _syncProgressController.add({
            'type': 'error',
            'message': 'time_ack_failed',
            'totalRecords': result.length,
          });
          return [];
        }
      }

      cancelStall();

      _syncProgressController.add({
        'type': 'complete',
        'totalRecords': result.length,
      });

      return result;
    } finally {
      _romSyncInFlight = null;
    }
  }

  /// Disconnects from the current device.
  Future<void> disconnect() async {
    if (_connectedDevice != null) {
      try {
        _dataNotifySubscription?.cancel();
        _dataNotifySubscription = null;
        _dataCharacteristic = null;
        _timeCharacteristic = null;
        await _connectedDevice!.disconnect();
        await Future<void>.delayed(BleConfig.disconnectDelay);
      } catch (_) {
      } finally {
        _connectedDevice = null;
        _connectionStateController.add(false);
      }
    }
  }

  /// Calibration round-trip: writes 0x04 and waits for `CAL:OK` / `CAL:FAIL`.
  /// `null` = transport failure; `true`/`false` = result.
  Future<bool?> requestImuCalibration({
    Duration timeout = const Duration(seconds: 10),
  }) async {
    final chr = _timeCharacteristic;
    if (chr == null) return null;
    try {
      await chr.setNotifyValue(true);
      await Future<void>.delayed(BleConfig.notifySetupDelay);

      final resultFuture = chr.onValueReceived
          .where((v) {
            if (v.isEmpty) return false;
            return String.fromCharCodes(v).startsWith('CAL:');
          })
          .first
          .timeout(timeout);

      await chr.write(BleConfig.calibrateCommand, withoutResponse: false);

      final result = await resultFuture;
      return String.fromCharCodes(result) == 'CAL:OK';
    } catch (_) {
      return null;
    }
  }

  /// Sends the factory reset command to the tag (0x05).
  Future<bool> sendResetCommand() async {
    if (_timeCharacteristic == null) return false;
    try {
      await _timeCharacteristic!.write(
        BleConfig.resetCommand,
        withoutResponse: false,
      );
      return true;
    } catch (_) {
      return false;
    }
  }

  /// Whether [pet]'s BLE device ID matches the currently connected device.
  bool isPetTagConnected(String tagId) =>
      isConnected && connectedDevice?.remoteId.str == tagId;

  /// Resets connection state without disconnecting.
  void resetConnection() {
    _dataNotifySubscription?.cancel();
    _dataNotifySubscription = null;
    _scanResultsSubscription?.cancel();
    _scanResultsSubscription = null;
    _connectedDevice = null;
    _dataCharacteristic = null;
    _timeCharacteristic = null;
    _connectionStateController.add(false);
  }

  /// Releases all resources.
  void dispose() {
    _dataNotifySubscription?.cancel();
    _scanResultsSubscription?.cancel();
    _scanResultsSubscription = null;
    _activityDataController.close();
    _connectionStateController.close();
    _scanResultsController.close();
    _syncProgressController.close();
    _tagDataDebugController.close();
  }
}
