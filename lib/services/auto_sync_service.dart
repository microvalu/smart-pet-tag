import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter_blue_plus/flutter_blue_plus.dart';
import 'package:smart_pet_tag/config/app_config.dart';
import 'package:smart_pet_tag/models/pet_model.dart';
import 'package:smart_pet_tag/services/ble_service.dart';
import 'package:smart_pet_tag/services/storage_service.dart';
import 'package:smart_pet_tag/utils/battery_curve.dart';

enum AutoSyncStatus { idle, scanning, connecting, syncing, done, failed }

class AutoSyncEvent {
  final AutoSyncStatus status;
  final String? petName;
  final String? tagId;
  final int recordsSynced;
  final String? error;

  /// When true, the banner should not show (e.g. sync triggered by opening pet profile).
  final bool silent;

  const AutoSyncEvent({
    required this.status,
    this.petName,
    this.tagId,
    this.recordsSynced = 0,
    this.error,
    this.silent = false,
  });

  bool get isActive =>
      status == AutoSyncStatus.scanning ||
      status == AutoSyncStatus.connecting ||
      status == AutoSyncStatus.syncing;
}

/// Foreground auto-sync: scans for registered pet tags and syncs
/// HourRecords automatically when a known tag is nearby.
///
/// On [start], immediately attempts to sync any tag whose last sync
/// was more than 1 hour ago (or never synced). After that, falls back
/// to periodic scanning every [BleConfig.autoSyncScanInterval].
class AutoSyncService {
  final BleService _bleService;
  final StorageService _storageService;

  Timer? _scanTimer;
  bool _running = false;
  bool _syncing = false;

  final Map<String, DateTime> _lastSyncByTag = {};

  final _eventController = StreamController<AutoSyncEvent>.broadcast();

  Stream<AutoSyncEvent> get events => _eventController.stream;

  AutoSyncService({
    required BleService bleService,
    required StorageService storageService,
  }) : _bleService = bleService,
       _storageService = storageService;

  static const _needsSyncThreshold = Duration(hours: 1);

  void start() {
    if (_running) return;
    _running = true;

    _immediateSync();
    _scanTimer = Timer.periodic(
      BleConfig.autoSyncScanInterval,
      (_) => _scheduleScan(),
    );
    debugPrint(
      'AutoSync: started (interval=${BleConfig.autoSyncScanInterval})',
    );
  }

  void stop() {
    _running = false;
    _scanTimer?.cancel();
    _scanTimer = null;
    _eventController.add(const AutoSyncEvent(status: AutoSyncStatus.idle));
    debugPrint('AutoSync: stopped');
  }

  bool get isRunning => _running;

  /// Trigger sync for a specific pet immediately (e.g. when user opens pet profile).
  /// Bypasses cooldown. Runs in background; progress via [events].
  /// When [silent] is true, events are emitted but the banner should not show.
  Future<void> syncPetNow(Pet pet, {bool silent = false}) async {
    if (pet.id == null) return;
    if (!pet.isCalibrated) return;
    if (_syncing) return;

    try {
      final adapterState = await FlutterBluePlus.adapterState.first;
      if (adapterState != BluetoothAdapterState.on) return;
    } catch (_) {
      return;
    }

    _eventController.add(
      AutoSyncEvent(status: AutoSyncStatus.scanning, silent: silent),
    );

    final found = await _scanForKnownTags({
      pet.tagId,
    }, forceBypassCooldown: true);

    if (found == null) {
      _eventController.add(
        AutoSyncEvent(status: AutoSyncStatus.idle, silent: silent),
      );
      return;
    }

    if (found.device.remoteId.str != pet.tagId) {
      _eventController.add(
        AutoSyncEvent(status: AutoSyncStatus.idle, silent: silent),
      );
      return;
    }

    await _connectAndSync(found, pet, silent: silent);
  }

  /// On app open: find tags that need syncing (>1hr or never) and
  /// immediately attempt to connect.
  Future<void> _immediateSync() async {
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

    final needsSync = <Pet>[];
    for (final pet in pets) {
      if (pet.id == null) continue;
      if (!pet.isCalibrated) continue;
      final lastSync = await _storageService.getLastSyncTime(pet.id!);
      if (lastSync == null ||
          DateTime.now().difference(lastSync) > _needsSyncThreshold) {
        needsSync.add(pet);
      }
    }

    if (needsSync.isEmpty) {
      debugPrint('AutoSync: all tags up to date');
      return;
    }

    debugPrint('AutoSync: ${needsSync.length} tag(s) need sync, scanning...');

    final tagIds = {for (final p in needsSync) p.tagId: p};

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

    await _connectAndSync(found, pet, silent: false);
  }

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

    final calibrated = pets.where((p) => p.isCalibrated).toList();
    if (calibrated.isEmpty) return;
    final tagIds = {for (final p in calibrated) p.tagId: p};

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

    await _connectAndSync(found, pet, silent: false);
  }

  Future<ScanResult?> _scanForKnownTags(
    Set<String> tagIds, {
    bool forceBypassCooldown = false,
  }) async {
    ScanResult? match;

    final completer = Completer<ScanResult?>();
    Timer? timeout;

    final sub = FlutterBluePlus.scanResults.listen((results) {
      for (final result in results) {
        final id = result.device.remoteId.str;
        if (!tagIds.contains(id)) continue;
        if (result.rssi < BleConfig.autoSyncMinRssi) continue;
        if (!forceBypassCooldown && _isOnCooldown(id)) continue;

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

  Future<void> _connectAndSync(
    ScanResult result,
    Pet pet, {
    bool silent = false,
  }) async {
    if (_syncing) return;
    if (!pet.isCalibrated) return;
    _syncing = true;

    try {
      _eventController.add(
        AutoSyncEvent(
          status: AutoSyncStatus.connecting,
          petName: pet.petName,
          tagId: pet.tagId,
          silent: silent,
        ),
      );

      final connected = await _bleService.connectToDevice(result.device);
      if (!connected || !_running) {
        _eventController.add(
          AutoSyncEvent(
            status: AutoSyncStatus.failed,
            petName: pet.petName,
            tagId: pet.tagId,
            error: 'Could not connect',
            silent: silent,
          ),
        );
        return;
      }

      _eventController.add(
        AutoSyncEvent(
          status: AutoSyncStatus.syncing,
          petName: pet.petName,
          tagId: pet.tagId,
          silent: silent,
        ),
      );

      final records = await _bleService.performRomSync(pet.id!);

      if (records.isNotEmpty) {
        await _storageService.saveActivityDataBatch(records);
      }

      final liveMv = BatteryCurve.millivoltsFromPercent(
        _bleService.latestBatteryPercent(),
      );
      await _storageService.logSyncHistory(
        petId: pet.id!,
        syncStart: DateTime.now(),
        syncEnd: DateTime.now(),
        recordsSynced: records.length,
        status: 'completed',
        batteryMv: liveMv,
      );

      // Only apply cooldown when data was actually received.
      // If 0 records were synced (common right after fresh clock anchor),
      // allow a future attempt once data accumulates.
      if (records.isNotEmpty) {
        _lastSyncByTag[pet.tagId] = DateTime.now();
      }

      _eventController.add(
        AutoSyncEvent(
          status: AutoSyncStatus.done,
          petName: pet.petName,
          tagId: pet.tagId,
          recordsSynced: records.length,
          silent: silent,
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
          tagId: pet.tagId,
          error: e.toString(),
          silent: silent,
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
