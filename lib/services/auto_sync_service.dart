import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter_blue_plus/flutter_blue_plus.dart';
import 'package:smart_pet_tag/config/app_config.dart';
import 'package:smart_pet_tag/models/pet_model.dart';
import 'package:smart_pet_tag/services/ble_service.dart';
import 'package:smart_pet_tag/services/storage_service.dart';

/// Status of an individual auto-sync operation.
enum AutoSyncStatus { idle, scanning, connecting, syncing, done, failed }

/// Progress snapshot emitted during auto-sync.
class AutoSyncEvent {
  final AutoSyncStatus status;
  final String? petName;
  final int recordsSynced;
  final String? error;

  const AutoSyncEvent({
    required this.status,
    this.petName,
    this.recordsSynced = 0,
    this.error,
  });

  bool get isActive =>
      status == AutoSyncStatus.scanning ||
      status == AutoSyncStatus.connecting ||
      status == AutoSyncStatus.syncing;
}

/// Foreground auto-sync: periodically scans for registered pet tags and
/// syncs HourRecords automatically when a known tag is nearby.
///
/// Lifecycle: call [start] after login, [stop] on logout or app background.
class AutoSyncService {
  final BleService _bleService;
  final StorageService _storageService;

  Timer? _scanTimer;
  bool _running = false;
  bool _syncing = false;

  /// Per-tag cooldown tracking (tagId -> last sync completion time).
  final Map<String, DateTime> _lastSyncByTag = {};

  final _eventController = StreamController<AutoSyncEvent>.broadcast();

  /// Stream of sync progress events for the UI banner.
  Stream<AutoSyncEvent> get events => _eventController.stream;

  AutoSyncService({
    required BleService bleService,
    required StorageService storageService,
  }) : _bleService = bleService,
       _storageService = storageService;

  /// Starts the periodic auto-sync scan loop.
  void start() {
    if (_running) return;
    _running = true;

    _scheduleScan();
    _scanTimer = Timer.periodic(
      BleConfig.autoSyncScanInterval,
      (_) => _scheduleScan(),
    );
    debugPrint(
      'AutoSync: started (interval=${BleConfig.autoSyncScanInterval})',
    );
  }

  /// Stops the auto-sync loop and cancels any in-progress scan.
  void stop() {
    _running = false;
    _scanTimer?.cancel();
    _scanTimer = null;
    _eventController.add(const AutoSyncEvent(status: AutoSyncStatus.idle));
    debugPrint('AutoSync: stopped');
  }

  /// Whether auto-sync is currently running.
  bool get isRunning => _running;

  Future<void> _scheduleScan() async {
    if (!_running || _syncing) return;
    if (_bleService.isConnected) return;

    try {
      final adapterState = await FlutterBluePlus.adapterState.first;
      if (adapterState != BluetoothAdapterState.on) return;
    } catch (_) {
      return;
    }

    final pets = await _storageService.getAllPets();
    if (pets.isEmpty) return;

    final tagIds = {for (final p in pets) p.tagId: p};

    _eventController.add(const AutoSyncEvent(status: AutoSyncStatus.scanning));

    final found = await _scanForKnownTags(tagIds.keys.toSet());

    if (found == null || !_running) {
      _eventController.add(const AutoSyncEvent(status: AutoSyncStatus.idle));
      return;
    }

    final pet = tagIds[found.device.remoteId.str];
    if (pet == null) {
      _eventController.add(const AutoSyncEvent(status: AutoSyncStatus.idle));
      return;
    }

    await _connectAndSync(found, pet);
  }

  /// Runs a short BLE scan and returns the first registered tag seen
  /// that is within RSSI range and past its cooldown.
  Future<ScanResult?> _scanForKnownTags(Set<String> tagIds) async {
    ScanResult? match;

    final completer = Completer<ScanResult?>();
    Timer? timeout;

    final sub = FlutterBluePlus.scanResults.listen((results) {
      for (final result in results) {
        final id = result.device.remoteId.str;
        if (!tagIds.contains(id)) continue;
        if (result.rssi < BleConfig.autoSyncMinRssi) continue;
        if (_isOnCooldown(id)) continue;

        match = result;
        if (!completer.isCompleted) completer.complete(result);
        return;
      }
    });

    try {
      await FlutterBluePlus.startScan(
        timeout: BleConfig.autoSyncScanDuration,
        androidUsesFineLocation: true,
      );
    } catch (_) {
      sub.cancel();
      if (!completer.isCompleted) completer.complete(null);
      return completer.future;
    }

    timeout = Timer(
      BleConfig.autoSyncScanDuration + const Duration(seconds: 1),
      () {
        if (!completer.isCompleted) completer.complete(match);
      },
    );

    final result = await completer.future;
    timeout.cancel();
    sub.cancel();
    await FlutterBluePlus.stopScan();
    return result;
  }

  bool _isOnCooldown(String tagId) {
    final last = _lastSyncByTag[tagId];
    if (last == null) return false;
    return DateTime.now().difference(last) < BleConfig.autoSyncCooldown;
  }

  Future<void> _connectAndSync(ScanResult result, Pet pet) async {
    if (_syncing) return;
    _syncing = true;

    try {
      _eventController.add(
        AutoSyncEvent(status: AutoSyncStatus.connecting, petName: pet.petName),
      );

      final connected = await _bleService.connectToDevice(result.device);
      if (!connected || !_running) {
        _eventController.add(
          AutoSyncEvent(
            status: AutoSyncStatus.failed,
            petName: pet.petName,
            error: 'Could not connect',
          ),
        );
        return;
      }

      _eventController.add(
        AutoSyncEvent(status: AutoSyncStatus.syncing, petName: pet.petName),
      );

      final records = await _bleService.performRomSync(pet.id!);

      if (records.isNotEmpty) {
        await _storageService.saveActivityDataBatch(records);
        await _storageService.logSyncHistory(
          petId: pet.id!,
          syncStart: DateTime.now(),
          syncEnd: DateTime.now(),
          recordsSynced: records.length,
          status: 'completed',
        );
      }

      _lastSyncByTag[pet.tagId] = DateTime.now();

      _eventController.add(
        AutoSyncEvent(
          status: AutoSyncStatus.done,
          petName: pet.petName,
          recordsSynced: records.length,
        ),
      );

      debugPrint(
        'AutoSync: synced ${records.length} records from ${pet.petName}',
      );
    } catch (e) {
      _eventController.add(
        AutoSyncEvent(
          status: AutoSyncStatus.failed,
          petName: pet.petName,
          error: e.toString(),
        ),
      );
      debugPrint('AutoSync: error for ${pet.petName}: $e');
    } finally {
      try {
        await _bleService.disconnect();
      } catch (_) {}
      _syncing = false;

      await Future<void>.delayed(const Duration(seconds: 4));
      if (_running) {
        _eventController.add(const AutoSyncEvent(status: AutoSyncStatus.idle));
      }
    }
  }

  void dispose() {
    stop();
    _eventController.close();
  }
}
