import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:flutter_blue_plus/flutter_blue_plus.dart';
import 'package:smart_pet_tag/config/app_config.dart';
import 'package:smart_pet_tag/models/activity_hour.dart';
import 'package:smart_pet_tag/models/tag_daily_log.dart';
import 'package:smart_pet_tag/services/hour_record_parser.dart';

/// Manages Bluetooth Low Energy communication with pet activity tags.
///
/// Handles device scanning, connection management, and activity
/// data synchronization via BLE characteristics.
class BleService {
  BluetoothDevice? _connectedDevice;
  BluetoothCharacteristic? _syncCharacteristic;
  BluetoothCharacteristic?
  _dailyCharacteristic; // ROM tag: HourRecord (14B) or legacy daily log (55B)
  BluetoothCharacteristic? _timeCharacteristic; // ROM tag: time sync + commands
  StreamSubscription<List<int>>? _dailyNotifySubscription;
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

  /// Only one ROM sync at a time; otherwise (e.g. auto + manual) each run
  /// writes the clock twice, and the tag logs "RTC: synced" per write.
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
  bool get hasRomDailyCharacteristic => _dailyCharacteristic != null;

  /// True if the connected device exposes the ROM time characteristic.
  bool get hasRomTimeCharacteristic => _timeCharacteristic != null;

  /// Sends current device date/time to the tag (ROM tag only).
  /// Packet format: 7 bytes, same as Python gateway — year (uint16 LE), month, day, hour, minute, second.
  /// Call this at the start of sync so the tag knows the latest sync time.
  /// Returns true if write succeeded.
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

  /// Triggers the ROM tag to send HourRecords via notifications.
  /// Use this for debug "Read from tag" — ROM tags don't support read(), only notify.
  /// Returns true if the sync command was sent. Data arrives via [tagDataDebugStream].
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

  /// Reads from the ROM tag data characteristic.
  /// Handles both 14-byte v1 HourRecords and legacy 55-byte TagDailyLogs.
  /// Note: ROM tags send data only via notifications; use [triggerRomDataRequest] instead.
  Future<TagDailyLog?> readDailyFromTag() async {
    if (_dailyCharacteristic == null) return null;
    try {
      final value = await _dailyCharacteristic!.read();
      if (value.length == 55) {
        final log = TagDailyLog.fromBytes(value);
        if (log != null) _pushDailyLogDebug(log, value);
        return log;
      }
      if (value.length == HourRecordParser.recordSizeV3 ||
          value.length == HourRecordParser.recordSizeV1 ||
          value.length == HourRecordParser.recordSizeV0) {
        _pushHourRecordDebug(value);
      }
      return null;
    } catch (_) {
      return null;
    }
  }

  void _pushDailyLogDebug(TagDailyLog log, List<int> rawBytes) {
    final rawHex = rawBytes
        .map((b) => b.toRadixString(16).padLeft(2, '0'))
        .join(' ');
    final debugEntry = {
      'time': DateTime.now().toIso8601String(),
      'raw': rawHex,
      'type': 'daily_log',
      'dailyLog': log,
    };
    _lastTagDataDebug.add(debugEntry);
    if (_lastTagDataDebug.length > _maxTagDataDebugEntries) {
      _lastTagDataDebug.removeAt(0);
    }
    _tagDataDebugController.add(debugEntry);
  }

  void _pushHourRecordDebug(List<int> rawBytes) {
    final rawHex = rawBytes
        .map((b) => b.toRadixString(16).padLeft(2, '0'))
        .join(' ');
    final parsed = HourRecordParser.parse(rawBytes);
    final debugEntry = {
      'time': DateTime.now().toIso8601String(),
      'raw': rawHex,
      'type': 'hour_record',
      'parsed': parsed?.toString(),
      'isEndMarker': HourRecordParser.isEndMarkerBytes(rawBytes),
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
  ///
  /// Results are emitted via [scanResultsStream], filtered to show
  /// only devices matching pet tag naming patterns or service UUIDs.
  Future<void> startScan() async {
    await FlutterBluePlus.stopScan();

    FlutterBluePlus.scanResults.listen((results) {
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
      // Hide the currently connected device from scanner
      if (connectedId != null && result.device.remoteId.str == connectedId) {
        return false;
      }
      // Only show devices in range (strong enough signal)
      if (result.rssi < BleConfig.minRssi) return false;

      final name = _getDeviceDisplayName(result);
      final nameMatches =
          name.isNotEmpty &&
          (name.startsWith(BleConfig.deviceNamePrefix) ||
              name.toLowerCase().contains('pet') ||
              name.toLowerCase().contains('tag'));

      final serviceMatches = result.advertisementData.serviceUuids.any((uuid) {
        final u = uuid.toString().toLowerCase();
        return u == BleConfig.serviceUuid.toLowerCase() ||
            u == BleConfig.romServiceUuid.toLowerCase();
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

  /// Stops device scanning.
  Future<void> stopScan() async {
    await FlutterBluePlus.stopScan();
  }

  /// Scans for a pet tag by ID and returns the matching [ScanResult], or the
  /// first available result as fallback. Returns null if no devices found.
  /// Stops scanning before returning.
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
  ///
  /// Returns true if connection succeeds, false otherwise.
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
    final svcLower = BleConfig.serviceUuid.toLowerCase();
    final romSvcLower = BleConfig.romServiceUuid.toLowerCase();
    final syncCharLower = BleConfig.syncCharacteristicUuid.toLowerCase();
    final dailyCharLower = BleConfig.romDailyCharacteristicUuid.toLowerCase();
    final timeCharLower = BleConfig.romTimeCharacteristicUuid.toLowerCase();

    for (final service in services) {
      final su = service.uuid.toString().toLowerCase();
      if (su == svcLower) {
        for (final characteristic in service.characteristics) {
          if (characteristic.uuid.toString().toLowerCase() == syncCharLower) {
            _syncCharacteristic = characteristic;
            await characteristic.setNotifyValue(true);
          }
        }
      } else if (su == romSvcLower) {
        for (final characteristic in service.characteristics) {
          final cu = characteristic.uuid.toString().toLowerCase();
          if (cu == dailyCharLower) {
            _dailyCharacteristic = characteristic;
            await characteristic.setNotifyValue(true);
            _dailyNotifySubscription?.cancel();
            _dailyNotifySubscription = characteristic.lastValueStream.listen((
              value,
            ) {
              if (value.length == HourRecordParser.recordSizeV3 ||
                  value.length == HourRecordParser.recordSizeV1 ||
                  value.length == HourRecordParser.recordSizeV0) {
                _pushHourRecordDebug(value);
              } else if (value.length == 55) {
                final log = TagDailyLog.fromBytes(value);
                if (log != null) _pushDailyLogDebug(log, value);
              } else if (value.isNotEmpty) {
                final rawStr = value.length <= 128
                    ? utf8.decode(value, allowMalformed: true)
                    : '${value.length} bytes';
                final debugEntry = {
                  'time': DateTime.now().toIso8601String(),
                  'raw': rawStr,
                  'type': 'raw',
                };
                _lastTagDataDebug.add(debugEntry);
                if (_lastTagDataDebug.length > _maxTagDataDebugEntries) {
                  _lastTagDataDebug.removeAt(0);
                }
                _tagDataDebugController.add(debugEntry);
              }
            });
          } else if (cu == timeCharLower) {
            _timeCharacteristic = characteristic;
          }
        }
      }
    }

    /* Phone clock → tag anchor (firmware rtc_record_sync_point). Every connect, including registration. */
    if (_timeCharacteristic != null) {
      await Future<void>.delayed(BleConfig.notifySetupDelay);
      await _syncTimeToTagWithRetry();
    }
  }

  /// Returns cached device name for the given device ID.
  String? getDeviceName(String deviceId) => _deviceNameCache[deviceId];

  /// Streams activity data from the connected device.
  ///
  /// Handles single records, batches, and sync control messages.
  /// For ROM-only tags (no sync characteristic), returns an empty stream that
  /// completes immediately; use [readDailyFromTag] and the debug page instead.
  Stream<ActivityHour> syncActivityData(int petId) async* {
    if (_syncCharacteristic == null) {
      if (_dailyCharacteristic != null) {
        _syncProgressController.add({
          'type': 'rom_tag',
          'message': 'ROM tag: use Debug → Read from tag to read daily log',
        });
        _syncProgressController.add({'type': 'complete', 'totalRecords': 0});
      }
      return;
    }

    await _syncCharacteristic!.setNotifyValue(true);
    await Future<void>.delayed(BleConfig.notifySetupDelay);

    await for (final value in _syncCharacteristic!.lastValueStream) {
      if (value.isEmpty) continue;

      final rawStr = utf8.decode(value);
      final debugEntry = {
        'time': DateTime.now().toIso8601String(),
        'raw': rawStr,
      };
      _lastTagDataDebug.add(debugEntry);
      if (_lastTagDataDebug.length > _maxTagDataDebugEntries) {
        _lastTagDataDebug.removeAt(0);
      }
      _tagDataDebugController.add(debugEntry);

      try {
        final json = jsonDecode(rawStr) as Map<String, dynamic>;

        if (json.containsKey('activities')) {
          final activity = ActivityHour.fromJson(json, petId);
          _activityDataController.add(activity);
          yield activity;
        } else if (json.containsKey('batch')) {
          yield* _processBatch(json['batch'] as List, petId);
        } else if (json.containsKey('sync_complete')) {
          _syncProgressController.add({
            'type': 'complete',
            'totalRecords': json['totalRecords'] ?? 0,
          });
          break;
        } else if (json.containsKey('sync_start')) {
          _syncProgressController.add({
            'type': 'start',
            'totalRecords': json['totalRecords'] ?? 0,
          });
        }
      } catch (_) {}
    }
  }

  Stream<ActivityHour> _processBatch(List<dynamic> batch, int petId) async* {
    for (final item in batch) {
      try {
        final activity = ActivityHour.fromJson(
          item as Map<String, dynamic>,
          petId,
        );
        _activityDataController.add(activity);
        yield activity;
      } catch (_) {}
    }
    _syncProgressController.add({'type': 'batch', 'count': batch.length});
  }

  /// Runs the ROM tag sync protocol: send 0x01, collect HourRecords via
  /// notifications, send timestamp ACK, return parsed records.
  ///
  /// Used by AutoSyncService for hands-free syncing. Returns the list of
  /// [ActivityHour] records received, or empty on failure/timeout.
  Future<List<ActivityHour>> performRomSync(int petId) async {
    if (_romSyncInFlight != null) {
      return _romSyncInFlight!;
    }
    return _romSyncInFlight = _performRomSyncBody(petId);
  }

  Future<List<ActivityHour>> _performRomSyncBody(int petId) async {
    try {
      if (_timeCharacteristic == null || _dailyCharacteristic == null) {
        return [];
      }

      final records = <ActivityHour>[];
      final completer = Completer<List<ActivityHour>>();
      var receivedEndMarker = false;

      StreamSubscription<List<int>>? sub;
      Timer? timeout;

      await _dailyCharacteristic!.setNotifyValue(true);
      await Future<void>.delayed(BleConfig.notifySetupDelay);

      sub = _dailyCharacteristic!.onValueReceived.listen((value) {
        if (value.isEmpty) return;
        if (HourRecordParser.isEndMarkerBytes(value)) {
          receivedEndMarker = true;
          sub?.cancel();
          timeout?.cancel();
          if (!completer.isCompleted) completer.complete(records);
          return;
        }
        if (value.length == HourRecordParser.recordSizeV3 ||
            value.length == HourRecordParser.recordSizeV1 ||
            value.length == HourRecordParser.recordSizeV0) {
          _pushHourRecordDebug(value);
          final parsed = HourRecordParser.parse(value);
          if (parsed != null && !parsed.isEndMarker) {
            try {
              records.add(ActivityHour.fromHourRecord(parsed, petId));
            } on ArgumentError catch (e, st) {
              debugPrint('BleService: skipped bad HourRecord: $e\n$st');
            }
          }
        }
      });

      timeout = Timer(BleConfig.syncTimeout, () {
        sub?.cancel();
        if (!completer.isCompleted) completer.complete(records);
      });

      /* Anchor wall clock before requesting data. If this fails, do not read ROM
     * hours — records could carry invalid years and the app must not invent
     * timestamps (e.g. “today at hour 0” = false midnight on first sync). */
      if (!await _syncTimeToTagWithRetry()) {
        await sub.cancel();
        timeout.cancel();
        return [];
      }

      // Shared warmup: allow firmware to close a bucket in bench mode (WALL_TIME_SPEEDUP).
      await Future<void>.delayed(BleConfig.romPreSyncDelay);

      try {
        await _timeCharacteristic!.write(
          BleConfig.romSyncCommand,
          withoutResponse: false,
        );
      } catch (_) {
        await sub.cancel();
        timeout.cancel();
        return [];
      }

      final result = await completer.future;

      /* Tag waits for 7-byte time ACK after end marker (including 0 hour rows). */
      if (receivedEndMarker) {
        await _syncTimeToTagWithRetry();
      }

      return result;
    } finally {
      _romSyncInFlight = null;
    }
  }

  /// Disconnects from the current device.
  Future<void> disconnect() async {
    if (_connectedDevice != null) {
      try {
        _dailyNotifySubscription?.cancel();
        _dailyNotifySubscription = null;
        _dailyCharacteristic = null;
        _timeCharacteristic = null;
        await _connectedDevice!.disconnect();
        await Future<void>.delayed(BleConfig.disconnectDelay);
      } catch (_) {
      } finally {
        _connectedDevice = null;
        _syncCharacteristic = null;
        _connectionStateController.add(false);
      }
    }
  }

  /// Sends a sync command to the device.
  ///
  /// Returns true if command was sent successfully.
  Future<bool> sendSyncCommand(String command) async {
    if (_syncCharacteristic == null) return false;

    try {
      await _syncCharacteristic!.write(
        utf8.encode(command),
        withoutResponse: false,
      );
      return true;
    } catch (_) {
      return false;
    }
  }

  /// Initiates sync operation.
  ///
  /// Returns activity data stream for receiving synchronized data.
  /// For ROM-only tags, returns an empty stream; use debug page "Read from tag" instead.
  Future<Stream<ActivityHour>> startSync() async {
    if (_syncCharacteristic != null) {
      await sendSyncCommand(BleConfig.syncStartCommand);
    }
    return activityDataStream;
  }

  /// Stops the current sync operation.
  Future<bool> stopSync() => sendSyncCommand(BleConfig.syncStopCommand);

  /// IMU calibration: enable notify, subscribe, then send 0x04.
  /// Order matters — the tag may notify `CAL:OK`/`CAL:FAIL` quickly after the
  /// write, so the listener must be active before the write.
  ///
  /// Returns `true` for `CAL:OK`, `false` for `CAL:FAIL`, `null` on
  /// missing characteristic, write error, or timeout.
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

  /// Returns device ID of connected device.
  String? getDeviceId() => _connectedDevice?.remoteId.str;

  /// Resets connection state without disconnecting.
  void resetConnection() {
    _dailyNotifySubscription?.cancel();
    _dailyNotifySubscription = null;
    _connectedDevice = null;
    _syncCharacteristic = null;
    _dailyCharacteristic = null;
    _timeCharacteristic = null;
    _connectionStateController.add(false);
  }

  /// Releases all resources.
  void dispose() {
    _dailyNotifySubscription?.cancel();
    _activityDataController.close();
    _connectionStateController.close();
    _scanResultsController.close();
    _syncProgressController.close();
    _tagDataDebugController.close();
  }
}
