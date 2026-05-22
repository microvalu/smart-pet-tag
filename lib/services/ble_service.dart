import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:flutter_blue_plus/flutter_blue_plus.dart';
import 'package:smart_pet_tag/config/app_config.dart';
import 'package:smart_pet_tag/models/activity_hour.dart';
import 'package:smart_pet_tag/services/hour_record_parser.dart';

/// Thrown by [BleService.readPostMortem] when the retrieval times out
/// before the tag streams the trailing 64-byte end marker. Distinct from
/// transport failures so the UI can show a "Tag returned partial logs"
/// message and let the user retry without losing the partial content.
class BleSyncStalledPostMortemException implements Exception {
  /// Raw bytes received before the timeout. Includes the header (when
  /// present) and any whole entries that landed; the consumer can decide
  /// whether to parse-best-effort or discard.
  final Uint8List partial;
  const BleSyncStalledPostMortemException(this.partial);

  @override
  String toString() =>
      'Post-mortem retrieval stalled before end marker '
      '(${partial.lengthInBytes} B received).';
}

/// Thrown by [BleService.performRomSync] when the protocol pipeline aborts
/// before the tag clears its buffer — either before any records were
/// received (e.g. the time-set write failed) or after records were
/// received but the post-marker time ACK didn't land.
///
/// The latter case (`partialRecords` non-empty) is the one #85 cares
/// about: the records ARE real data the tag streamed, the tag just
/// doesn't know we got them. The caller (sync screen) is expected to
/// persist [partialRecords] anyway — storage uses
/// `ConflictAlgorithm.replace`, so the tag re-sending the same hours on
/// the next sync is idempotent — and log the sync as failed so the user
/// sees the proximity warning instead of "synced".
class RomSyncException implements Exception {
  /// Short machine-readable cause: `time_ack_failed`, `write_failed`,
  /// `presync_time_failed`. Surfaced verbatim in sync_history.status when
  /// the storage schema lands a richer error column; today the UI just
  /// uses [message] for the user-visible string.
  final String code;
  final String message;
  final List<ActivityHour> partialRecords;

  const RomSyncException(
    this.code,
    this.message, [
    this.partialRecords = const [],
  ]);

  @override
  String toString() =>
      'RomSyncException($code): $message '
      '(${partialRecords.length} partial record(s))';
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

  /// Standard BLE Battery Level characteristic (`0x2A19`). Populated during
  /// service discovery so the app can read the FIRMWARE-COMPUTED live
  /// battery percentage on demand. Falls back to `null` if the tag's GATT
  /// table doesn't expose the Battery Service for any reason. See #45.
  BluetoothCharacteristic? _batteryLevelCharacteristic;

  /// Last successful live battery read (0..100) and the wall time it was
  /// captured at. Survives disconnect so a screen that opens *after* the
  /// SyncScreen disconnects can still surface the freshest value the tag
  /// reported. See [latestBatteryPercent].
  int? _cachedLiveBatteryPct;
  DateTime? _cachedLiveBatteryAt;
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

  /// Scans for a pet tag by ID and returns the matching [ScanResult].
  ///
  /// Listens to [scanResultsStream] for the entire [BleConfig.scanTimeout]
  /// window and short-circuits as soon as the target [tagId] is seen.
  /// Returns `null` only after the timeout expires without a match — empty
  /// emissions while the scan is spinning up are ignored. See #95.
  Future<ScanResult?> scanForTag(String tagId) async {
    await startScan();
    try {
      return await awaitFirstMatch(
        scanResultsStream,
        tagId,
        BleConfig.scanTimeout,
      );
    } finally {
      await stopScan();
    }
  }

  /// Resolves with the first [ScanResult] from [results] whose remote id
  /// equals [tagId], or `null` if no match arrives within [timeout].
  /// Empty batches (which `flutter_blue_plus` emits while the scan spins
  /// up) are ignored — the timeout governs the wait, not the first
  /// emission. See #95.
  @visibleForTesting
  static Future<ScanResult?> awaitFirstMatch(
    Stream<List<ScanResult>> results,
    String tagId,
    Duration timeout,
  ) {
    final completer = Completer<ScanResult?>();
    late StreamSubscription<List<ScanResult>> sub;
    sub = results.listen((batch) {
      for (final r in batch) {
        if (r.device.remoteId.str == tagId && !completer.isCompleted) {
          completer.complete(r);
          return;
        }
      }
    });
    final timer = Timer(timeout, () {
      if (!completer.isCompleted) completer.complete(null);
    });
    return completer.future.whenComplete(() async {
      timer.cancel();
      await sub.cancel();
    });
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
    final batterySvcLower = BleConfig.batteryServiceUuid.toLowerCase();
    final batteryCharLower = BleConfig.batteryLevelCharacteristicUuid
        .toLowerCase();

    // Standard 16-bit UUIDs are sometimes returned in their short form
    // ("180f", "2a19") and sometimes as the full 128-bit form. Match both.
    bool uuidMatchesStandard(String full128, String got) {
      if (got == full128) return true;
      if (full128.length == 36 && got.length == 4) {
        return full128.substring(4, 8) == got;
      }
      return false;
    }

    for (final service in services) {
      final su = service.uuid.toString().toLowerCase();
      final isRomService = su == romSvcLower;
      final isBatteryService = uuidMatchesStandard(batterySvcLower, su);
      if (!isRomService && !isBatteryService) continue;

      for (final characteristic in service.characteristics) {
        final cu = characteristic.uuid.toString().toLowerCase();
        if (isRomService && cu == dataCharLower) {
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
        } else if (isRomService && cu == timeCharLower) {
          _timeCharacteristic = characteristic;
        } else if (isBatteryService &&
            uuidMatchesStandard(batteryCharLower, cu)) {
          _batteryLevelCharacteristic = characteristic;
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
  /// Empty list on failure or timeout.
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

      await _dataCharacteristic!.setNotifyValue(true);
      await Future<void>.delayed(BleConfig.notifySetupDelay);
      if (defaultTargetPlatform == TargetPlatform.android) {
        await Future<void>.delayed(BleConfig.androidRomSyncNotifyExtraDelay);
      }

      sub = _dataCharacteristic!.onValueReceived.listen((value) {
        if (value.isEmpty) return;
        if (HourRecordParser.isEndMarkerBytes(value)) {
          receivedEndMarker = true;
          sub?.cancel();
          timeout?.cancel();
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

      if (!await _syncTimeToTagWithRetry()) {
        await sub.cancel();
        timeout.cancel();
        throw const RomSyncException(
          'presync_time_failed',
          'Pre-sync time write to the tag failed.',
        );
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
        throw const RomSyncException(
          'write_failed',
          'Failed to write the ROM-sync command to the tag.',
        );
      }

      final result = await completer.future;

      if (receivedEndMarker) {
        if (!await _syncTimeToTagWithRetry()) {
          await sub.cancel();
          timeout.cancel();
          _syncProgressController.add({
            'type': 'error',
            'message': 'time_ack_failed',
            'totalRecords': result.length,
          });
          // #85: the records ARE real data; throw so the caller can
          // persist them (storage uses ConflictAlgorithm.replace, so the
          // tag's next-sync resend is idempotent) and log the sync as
          // failed rather than silently dropping every received hour.
          throw RomSyncException(
            'time_ack_failed',
            'The tag did not acknowledge the post-sync time write.',
            List<ActivityHour>.unmodifiable(result),
          );
        }
      }

      _syncProgressController.add({
        'type': 'complete',
        'totalRecords': result.length,
      });

      return result;
    } finally {
      _romSyncInFlight = null;
    }
  }

  /// Reads the tag's post-mortem ring buffer (#26 forensics).
  ///
  /// Sends `0x06` (`BLE_CMD_READ_POSTMORTEM`) on the time characteristic;
  /// the tag streams the file as a sequence of notifies on the data
  /// characteristic — 16-byte header, then up to 510 × 64-byte entries in
  /// chronological order, then a 64-byte all-zero end marker.
  ///
  /// Returns the raw concatenated bytes including the end marker on
  /// success. Throws [BleSyncStalledPostMortemException] if the end
  /// marker doesn't arrive within [BleConfig.postMortemReadTimeout]
  /// (the partial bytes are attached to the exception so the caller
  /// can render a best-effort view).
  ///
  /// Reuses the data characteristic notify subscription, but does NOT
  /// emit `_pushHourRecordDebug` — those debug entries are scoped to the
  /// 15-byte HourRecord shape and post-mortem entries are 64 B.
  Future<Uint8List> readPostMortem({Duration? timeout}) async {
    final dataChar = _dataCharacteristic;
    final timeChar = _timeCharacteristic;
    if (dataChar == null || timeChar == null) {
      throw StateError('Tag is not connected to ROM characteristics.');
    }

    final completer = Completer<Uint8List>();
    final buffer = BytesBuilder();

    StreamSubscription<List<int>>? sub;
    Timer? timer;

    void cleanup() {
      sub?.cancel();
      timer?.cancel();
    }

    await dataChar.setNotifyValue(true);
    await Future<void>.delayed(BleConfig.notifySetupDelay);
    if (defaultTargetPlatform == TargetPlatform.android) {
      await Future<void>.delayed(BleConfig.androidRomSyncNotifyExtraDelay);
    }

    sub = dataChar.onValueReceived.listen((value) {
      if (value.isEmpty) return;
      buffer.add(value);

      // End marker = trailing 64 zero bytes. Cheap check: scan only the
      // last entry-sized window once we've collected enough bytes.
      const entrySize = 64; // BleConfig.postMortemEntrySize
      const headerSize = 16; // BleConfig.postMortemHeaderSize
      if (buffer.length < headerSize + entrySize) return;

      final tail = buffer.toBytes().sublist(buffer.length - entrySize);
      var allZero = true;
      for (final b in tail) {
        if (b != 0) {
          allZero = false;
          break;
        }
      }
      if (allZero) {
        cleanup();
        if (!completer.isCompleted) {
          completer.complete(buffer.toBytes());
        }
      }
    });

    timer = Timer(timeout ?? BleConfig.postMortemReadTimeout, () {
      if (completer.isCompleted) return;
      cleanup();
      completer.completeError(
        BleSyncStalledPostMortemException(buffer.toBytes()),
      );
    });

    try {
      await timeChar.write(
        BleConfig.readPostMortemCommand,
        withoutResponse: false,
      );
    } catch (e) {
      cleanup();
      rethrow;
    }

    return completer.future;
  }

  /// Disconnects from the current device.
  Future<void> disconnect() async {
    if (_connectedDevice != null) {
      try {
        _dataNotifySubscription?.cancel();
        _dataNotifySubscription = null;
        _dataCharacteristic = null;
        _timeCharacteristic = null;
        _batteryLevelCharacteristic = null;
        await _connectedDevice!.disconnect();
        await Future<void>.delayed(BleConfig.disconnectDelay);
      } catch (_) {
      } finally {
        _connectedDevice = null;
        _connectionStateController.add(false);
      }
    }
  }

  /// Reads the firmware-computed live battery percentage from the standard
  /// BLE Battery Level characteristic (`0x2A19`).
  ///
  /// Returns the byte value (0..100) on success, or `null` if the
  /// characteristic isn't present, the read fails, or the response is
  /// malformed. Issue #45 background: HourRecords only carry battery
  /// readings sampled at the hour boundary, so the historical path can
  /// stay 100% for an hour after the cell drops. The firmware's `blebas`
  /// is updated on every connect from the same `battery_read_mv()` +
  /// piecewise curve, so this read is the freshest value available
  /// without changing the wire format.
  Future<int?> readLiveBatteryPercent() async {
    final chr = _batteryLevelCharacteristic;
    if (chr == null) return null;
    try {
      final bytes = await chr.read();
      if (bytes.isEmpty) return null;
      final pct = bytes[0];
      if (pct > 100) return null;
      _cachedLiveBatteryPct = pct;
      _cachedLiveBatteryAt = DateTime.now();
      return pct;
    } catch (_) {
      return null;
    }
  }

  /// Returns the last cached live battery percent if it was captured within
  /// [maxAge]. Useful for screens that open *after* a disconnect (e.g. the
  /// pet detail screen on return from SyncScreen): the live read happened
  /// while connected, but by the time we want to display it the link is
  /// down. Caller still falls back to the HourRecord-derived percentage if
  /// this returns `null`. See #45.
  int? latestBatteryPercent({Duration maxAge = const Duration(minutes: 10)}) {
    final at = _cachedLiveBatteryAt;
    final pct = _cachedLiveBatteryPct;
    if (at == null || pct == null) return null;
    if (DateTime.now().difference(at) > maxAge) return null;
    return pct;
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
