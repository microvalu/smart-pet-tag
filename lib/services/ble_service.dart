import 'dart:async';
import 'dart:convert';
import 'package:flutter_blue_plus/flutter_blue_plus.dart';
import 'package:smart_pet_tag/core/config/app_config.dart';
import 'package:smart_pet_tag/models/activity_hour.dart';

/// Manages Bluetooth Low Energy communication with pet activity tags.
///
/// Handles device scanning, connection management, and activity
/// data synchronization via BLE characteristics.
class BleService {
  BluetoothDevice? _connectedDevice;
  BluetoothCharacteristic? _syncCharacteristic;
  final Map<String, String> _deviceNameCache = {};

  final _activityDataController = StreamController<ActivityHour>.broadcast();
  final _connectionStateController = StreamController<bool>.broadcast();
  final _scanResultsController = StreamController<List<ScanResult>>.broadcast();
  final _syncProgressController =
      StreamController<Map<String, dynamic>>.broadcast();

  /// Stream of activity records received during sync.
  Stream<ActivityHour> get activityDataStream => _activityDataController.stream;

  /// Stream of connection state changes.
  Stream<bool> get connectionStateStream => _connectionStateController.stream;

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
    return results.where((result) {
      final name = _getDeviceDisplayName(result);
      final nameMatches =
          name.isNotEmpty &&
          (name.startsWith(BleConfig.deviceNamePrefix) ||
              name.toLowerCase().contains('pet') ||
              name.toLowerCase().contains('tag'));

      final serviceMatches = result.advertisementData.serviceUuids.any(
        (uuid) =>
            uuid.toString().toLowerCase() ==
            BleConfig.serviceUuid.toLowerCase(),
      );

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

    for (final service in services) {
      if (service.uuid.toString().toLowerCase() ==
          BleConfig.serviceUuid.toLowerCase()) {
        for (final characteristic in service.characteristics) {
          if (characteristic.uuid.toString().toLowerCase() ==
              BleConfig.syncCharacteristicUuid.toLowerCase()) {
            _syncCharacteristic = characteristic;
            await characteristic.setNotifyValue(true);
            return;
          }
        }
      }
    }
  }

  /// Returns cached device name for the given device ID.
  String? getDeviceName(String deviceId) => _deviceNameCache[deviceId];

  /// Streams activity data from the connected device.
  ///
  /// Handles single records, batches, and sync control messages.
  Stream<ActivityHour> syncActivityData(int petId) async* {
    if (_syncCharacteristic == null) {
      throw StateError('Sync characteristic not initialized');
    }

    await _syncCharacteristic!.setNotifyValue(true);
    await Future.delayed(BleConfig.notifySetupDelay);

    await for (final value in _syncCharacteristic!.lastValueStream) {
      if (value.isEmpty) continue;

      try {
        final json = jsonDecode(utf8.decode(value)) as Map<String, dynamic>;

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

  /// Disconnects from the current device.
  Future<void> disconnect() async {
    if (_connectedDevice != null) {
      try {
        await _connectedDevice!.disconnect();
        await Future.delayed(BleConfig.disconnectDelay);
      } catch (_) {
      } finally {
        _connectedDevice = null;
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
  Future<Stream<ActivityHour>> startSync() async {
    if (_syncCharacteristic == null) {
      throw StateError('Sync characteristic not initialized');
    }

    await sendSyncCommand(BleConfig.syncStartCommand);
    return activityDataStream;
  }

  /// Stops the current sync operation.
  Future<bool> stopSync() => sendSyncCommand(BleConfig.syncStopCommand);

  /// Returns device ID of connected device.
  String? getDeviceId() => _connectedDevice?.remoteId.str;

  /// Resets connection state without disconnecting.
  void resetConnection() {
    _connectedDevice = null;
    _syncCharacteristic = null;
    _connectionStateController.add(false);
  }

  /// Releases all resources.
  void dispose() {
    _activityDataController.close();
    _connectionStateController.close();
    _scanResultsController.close();
    _syncProgressController.close();
  }
}
