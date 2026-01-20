import 'dart:async';
import 'dart:convert';
import 'package:flutter_blue_plus/flutter_blue_plus.dart';
import '../models/activity_hour.dart';

/// Service managing Bluetooth Low Energy (BLE) communication with pet tags.
///
/// Handles device scanning, connection, command sending, and activity data
/// synchronization via BLE characteristics.
class BleService {
  /// BLE service UUID matching the pet tag device.
  static const String serviceUuid = "4fafc201-1fb5-459e-8fcc-c5c9c331914b";

  /// Characteristic UUID used for both commands and data (WRITE + NOTIFY).
  static const String syncCharacteristicUuid =
      "beb5483e-36e1-4688-b7f5-ea07361b26a8";

  /// Name prefix pattern for filtering pet tag devices during scan.
  static const String smart-pet-tagNamePrefix = "smart-pet-tag-";

  /// Command string to start data synchronization.
  static const String commandSyncStart = "SYNC_START";

  /// Command string to stop data synchronization.
  static const String commandSyncStop = "SYNC_STOP";

  BluetoothDevice? _connectedDevice;
  BluetoothCharacteristic? _syncCharacteristic;

  final Map<String, String> _deviceNameCache = {};

  final _activityDataController = StreamController<ActivityHour>.broadcast();
  final _timestampController = StreamController<int>.broadcast();
  final _connectionStateController = StreamController<bool>.broadcast();
  final _scanResultsController = StreamController<List<ScanResult>>.broadcast();
  final _syncProgressController =
      StreamController<Map<String, dynamic>>.broadcast();

  /// Stream of activity data received from device.
  Stream<ActivityHour> get activityDataStream => _activityDataController.stream;

  /// Stream of timestamp updates.
  Stream<int> get timestampStream => _timestampController.stream;

  /// Stream of connection state changes (true = connected, false = disconnected).
  Stream<bool> get connectionStateStream => _connectionStateController.stream;

  /// Stream of filtered scan results (pet tags only).
  Stream<List<ScanResult>> get scanResultsStream =>
      _scanResultsController.stream;

  /// Stream of sync progress updates.
  Stream<Map<String, dynamic>> get syncProgressStream =>
      _syncProgressController.stream;

  /// Checks if currently connected to a device.
  bool get isConnected => _connectedDevice != null;

  /// Gets the currently connected device, or null if not connected.
  BluetoothDevice? get connectedDevice => _connectedDevice;

  /// Starts scanning for BLE devices, filtering to show only pet tags.
  ///
  /// Filters devices by name prefix [smart-pet-tagNamePrefix] or service UUID.
  /// Scan results are emitted via [scanResultsStream].
  Future<void> startScan() async {
    await FlutterBluePlus.stopScan();

    FlutterBluePlus.scanResults.listen((results) {
      for (var result in results) {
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

      final smart-pet-tags = results.where((result) {
        final advName = result.advertisementData.advName;
        final platformName = result.device.platformName;
        final cachedName = _deviceNameCache[result.device.remoteId.str];

        final name = advName.isNotEmpty
            ? advName
            : (platformName.isNotEmpty ? platformName : (cachedName ?? ''));

        final nameMatches =
            name.isNotEmpty && name.startsWith(smart-pet-tagNamePrefix);

        final serviceUuids = result.advertisementData.serviceUuids;
        final serviceMatches = serviceUuids.any(
          (uuid) => uuid.toString().toLowerCase() == serviceUuid.toLowerCase(),
        );

        return nameMatches || serviceMatches;
      }).toList();

      _scanResultsController.add(smart-pet-tags);
    });

    await FlutterBluePlus.startScan(
      timeout: const Duration(seconds: 10),
      androidUsesFineLocation: true,
    );
  }

  /// Stops scanning for devices.
  Future<void> stopScan() async {
    await FlutterBluePlus.stopScan();
  }

  /// Connects to a BLE device.
  ///
  /// Returns true if connection succeeds, false otherwise.
  /// Caches device name and sets up disconnection listener.
  Future<bool> connectToDevice(BluetoothDevice device) async {
    try {
      await device.connect(timeout: const Duration(seconds: 10));
      _connectedDevice = device;
      _connectionStateController.add(true);

      try {
        final deviceId = device.remoteId.str;
        final platformName = device.platformName;
        if (platformName.isNotEmpty) {
          _deviceNameCache[deviceId] = platformName;
        }
      } catch (e) {
        // Ignore name fetch errors
      }

      device.connectionState.listen((state) {
        if (state == BluetoothConnectionState.disconnected) {
          _connectedDevice = null;
          _connectionStateController.add(false);
        }
      });

      await _discoverAndSubscribe();
      return true;
    } catch (e) {
      _connectionStateController.add(false);
      return false;
    }
  }

  /// Gets cached device name by device ID.
  String? getDeviceName(String deviceId) {
    return _deviceNameCache[deviceId];
  }

  /// Discovers services and subscribes to characteristics.
  Future<void> _discoverAndSubscribe() async {
    if (_connectedDevice == null) return;

    final services = await _connectedDevice!.discoverServices();

    for (final service in services) {
      if (service.uuid.toString().toLowerCase() == serviceUuid.toLowerCase()) {
        for (final characteristic in service.characteristics) {
          final charUuid = characteristic.uuid.toString().toLowerCase();
          if (charUuid == syncCharacteristicUuid.toLowerCase()) {
            _syncCharacteristic = characteristic;
            await characteristic.setNotifyValue(true);
            break;
          }
        }
        break;
      }
    }
  }

  /// Parses activity hour from JSON payload.
  ActivityHour? _parseActivityHour(Map<String, dynamic> json, int petId) {
    try {
      return ActivityHour.fromJson(json, petId);
    } catch (e) {
      return null;
    }
  }

  /// Synchronizes activity data from device.
  ///
  /// Returns a stream of [ActivityHour] objects as they are received.
  /// Handles single records, batches, and sync control messages.
  Stream<ActivityHour> syncActivityData(int petId) async* {
    if (_syncCharacteristic == null) {
      throw Exception('Sync characteristic not initialized');
    }

    await _syncCharacteristic!.setNotifyValue(true);
    await Future.delayed(const Duration(milliseconds: 200));

    await for (final value in _syncCharacteristic!.lastValueStream) {
      if (value.isEmpty) continue;

      try {
        final jsonString = utf8.decode(value);
        final json = jsonDecode(jsonString) as Map<String, dynamic>;

        if (json.containsKey('activities')) {
          final activity = _parseActivityHour(json, petId);
          if (activity != null) {
            _activityDataController.add(activity);
            yield activity;
          }
        } else if (json.containsKey('batch')) {
          final batch = json['batch'] as List;
          for (final item in batch) {
            final activity = _parseActivityHour(
              item as Map<String, dynamic>,
              petId,
            );
            if (activity != null) {
              _activityDataController.add(activity);
              yield activity;
            }
          }
          _syncProgressController.add({'type': 'batch', 'count': batch.length});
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
      } catch (e) {
        // Ignore parsing errors for individual messages
      }
    }
  }

  /// Disconnects from the currently connected device.
  Future<void> disconnect() async {
    if (_connectedDevice != null) {
      try {
        await _connectedDevice!.disconnect();
        await Future.delayed(const Duration(milliseconds: 500));
      } catch (e) {
        // Ignore disconnection errors
      } finally {
        _connectedDevice = null;
        _connectionStateController.add(false);
      }
    }
  }

  /// Sends a sync command to the device.
  ///
  /// [command] should be either [commandSyncStart] or [commandSyncStop].
  /// Returns true if command was sent successfully.
  Future<bool> sendSyncCommand(String command) async {
    if (_syncCharacteristic == null) {
      return false;
    }

    try {
      await _syncCharacteristic!.write(
        utf8.encode(command),
        withoutResponse: false,
      );
      return true;
    } catch (e) {
      return false;
    }
  }

  /// Starts sync operation by sending SYNC_START command.
  ///
  /// Returns the [activityDataStream] for receiving activity data.
  Future<Stream<ActivityHour>> startSync() async {
    if (_syncCharacteristic == null) {
      throw Exception('Sync characteristic not initialized');
    }

    await sendSyncCommand(commandSyncStart);
    return activityDataStream;
  }

  /// Stops sync operation by sending SYNC_STOP command.
  Future<bool> stopSync() async {
    return await sendSyncCommand(commandSyncStop);
  }

  /// Gets the device ID (MAC address) of the connected device.
  String? getDeviceId() {
    return _connectedDevice?.remoteId.str;
  }

  /// Resets connection state without disconnecting.
  ///
  /// Useful when navigating back from a screen.
  void resetConnection() {
    _connectedDevice = null;
    _syncCharacteristic = null;
    _connectionStateController.add(false);
  }

  /// Disposes all stream controllers and resources.
  void dispose() {
    _activityDataController.close();
    _timestampController.close();
    _connectionStateController.close();
    _scanResultsController.close();
    _syncProgressController.close();
  }
}
