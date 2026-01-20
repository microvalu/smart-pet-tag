import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_blue_plus/flutter_blue_plus.dart';
import '../services/ble_service.dart';
import '../services/storage_service.dart';
import '../models/pet_model.dart';
import '../models/activity_hour.dart';
import '../models/sync_progress.dart';

class SyncScreen extends StatefulWidget {
  final Pet pet;
  final BluetoothDevice? device;
  final BleService bleService;
  final StorageService storageService;

  const SyncScreen({
    super.key,
    required this.pet,
    this.device,
    required this.bleService,
    required this.storageService,
  });

  @override
  State<SyncScreen> createState() => _SyncScreenState();
}

class _SyncScreenState extends State<SyncScreen> {
  SyncProgress _progress = SyncProgress.idle();
  bool _isConnected = false;
  StreamSubscription<ActivityHour>? _syncSubscription;
  List<ActivityHour> _syncedData = [];

  @override
  void initState() {
    super.initState();
    _startSync();
  }

  @override
  void dispose() {
    _syncSubscription?.cancel();
    super.dispose();
  }

  Future<void> _startSync() async {
    setState(() {
      _progress = SyncProgress.connecting();
    });

    try {
      BluetoothDevice? device = widget.device;
      bool needsConnection = true;
      
      if (widget.bleService.isConnected) {
        final connectedDevice = widget.bleService.connectedDevice;
        final connectedDeviceId = connectedDevice?.remoteId.str;
        if (connectedDeviceId == widget.pet.tagId) {
          device = connectedDevice;
          needsConnection = false;
        } else {
          await widget.bleService.disconnect();
        }
      }
      
      if (device == null || needsConnection) {
        await widget.bleService.startScan();

        List<ScanResult>? scanResults;
        try {
          await Future.delayed(const Duration(seconds: 2));
          scanResults = await widget.bleService.scanResultsStream
              .timeout(const Duration(seconds: 10))
              .first;
        } catch (e) {
          try {
            await widget.bleService.startScan();
            await Future.delayed(const Duration(seconds: 2));
            scanResults = await widget.bleService.scanResultsStream
                .timeout(const Duration(seconds: 8))
                .first;
          } catch (e2) {
            // Ignore retry failures
          }
        }

        if (scanResults == null || scanResults.isEmpty) {
          throw Exception('No devices found. Please ensure the tag is powered on and nearby.');
        }

        ScanResult? matchingResult;
        try {
          matchingResult = scanResults.firstWhere(
            (result) => result.device.remoteId.str == widget.pet.tagId,
          );
        } catch (e) {
          if (scanResults.isNotEmpty) {
            matchingResult = scanResults.first;
          }
        }
        
        if (matchingResult == null) {
          throw Exception('Device not found. Please ensure the tag is powered on and nearby.');
        }
        
        device = matchingResult.device;
      }

      if (needsConnection) {
        final connected = await widget.bleService.connectToDevice(device);
        if (!connected) {
          throw Exception('Failed to connect to device. Please try again.');
        }
      }

      setState(() {
        _isConnected = true;
      });

      await _syncData();

    } catch (e) {
      setState(() {
        _progress = SyncProgress.error(errorMessage: e.toString());
      });
    }
  }

  Future<void> _syncData() async {
    setState(() {
      _progress = SyncProgress.syncing(
        recordsSynced: 0,
        totalRecords: 0,
      );
    });

    try {
      int recordCount = 0;

      await Future.delayed(const Duration(milliseconds: 300));

      _syncSubscription = widget.bleService
          .syncActivityData(widget.pet.id!)
          .listen((activity) async {
        await widget.storageService.saveActivityData(activity);

        setState(() {
          _syncedData.add(activity);
          recordCount++;
          _progress = SyncProgress.syncing(
            recordsSynced: recordCount,
            totalRecords: recordCount,
            startTime: _progress.startTime,
          );
        });
      });

      await Future.delayed(const Duration(milliseconds: 200));

      await widget.bleService.sendSyncCommand(BleService.commandSyncStart);

      widget.bleService.syncProgressStream.listen((update) {
        if (update['type'] == 'start' && update.containsKey('totalRecords')) {
          setState(() {
            _progress = SyncProgress.syncing(
              recordsSynced: _progress.recordsSynced,
              totalRecords: update['totalRecords'] as int,
              startTime: _progress.startTime,
            );
          });
        } else if (update['type'] == 'complete') {
          setState(() {
            _progress = SyncProgress.completed(
              recordsSynced: _progress.recordsSynced,
              totalRecords: update['totalRecords'] ?? _progress.recordsSynced,
              startTime: _progress.startTime,
            );
          });

          _logSyncHistory(true);
          
          // Auto-close after 2 seconds
          Future.delayed(const Duration(seconds: 2), () {
            if (mounted) {
              Navigator.pop(context, true);
            }
          });
        }
      });

    } catch (e) {
      setState(() {
        _progress = SyncProgress.error(
          errorMessage: e.toString(),
          startTime: _progress.startTime,
        );
      });
      await _logSyncHistory(false);
    }
  }

  Future<void> _logSyncHistory(bool success) async {
    try {
      await widget.storageService.logSyncHistory(
        petId: widget.pet.id!,
        syncStart: _progress.startTime ?? DateTime.now(),
        syncEnd: DateTime.now(),
        recordsSynced: _progress.recordsSynced,
        status: success ? 'completed' : 'error',
      );
    } catch (e) {
      // Ignore logging errors
    }
  }

  Future<void> _cancelSync() async {
    _syncSubscription?.cancel();
    await widget.bleService.stopSync();
    await widget.bleService.disconnect();
    
    setState(() {
      _progress = SyncProgress.cancelled(startTime: _progress.startTime);
    });

    await _logSyncHistory(false);

    if (mounted) {
      Navigator.pop(context, false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Sync Activity Data'),
        centerTitle: true,
        backgroundColor: Colors.transparent,
        elevation: 0,
      ),
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              // Connection Status
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                decoration: BoxDecoration(
                  color: _isConnected
                      ? Colors.green.withOpacity(0.2)
                      : Colors.orange.withOpacity(0.2),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      _isConnected ? Icons.check_circle : Icons.sync,
                      color: _isConnected ? Colors.green : Colors.orange,
                      size: 16,
                    ),
                    const SizedBox(width: 8),
                    Text(
                      _isConnected ? 'Connected' : 'Connecting...',
                      style: TextStyle(
                        color: _isConnected ? Colors.green : Colors.orange,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),

              const SizedBox(height: 48),

              // Progress Indicator
              if (_progress.isInProgress)
                Column(
                  children: [
                    CircularProgressIndicator(
                      value: _progress.totalRecords > 0 ? _progress.progress : null,
                      strokeWidth: 6,
                    ),
                    const SizedBox(height: 24),
                    Text(
                      '${_progress.recordsSynced} / ${_progress.totalRecords > 0 ? _progress.totalRecords : "?"} records',
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w600,
                        color: Colors.grey[300],
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      '${_progress.progressPercent}%',
                      style: const TextStyle(
                        fontSize: 24,
                        fontWeight: FontWeight.bold,
                        color: Color(0xFF6366F1),
                      ),
                    ),
                  ],
                )
              else if (_progress.isComplete)
                Column(
                  children: [
                    Icon(
                      Icons.check_circle,
                      size: 64,
                      color: Colors.green,
                    ),
                    const SizedBox(height: 24),
                    Text(
                      'Sync Complete!',
                      style: TextStyle(
                        fontSize: 24,
                        fontWeight: FontWeight.bold,
                        color: Colors.green,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'Synced ${_progress.recordsSynced} records',
                      style: TextStyle(
                        fontSize: 16,
                        color: Colors.grey[400],
                      ),
                    ),
                  ],
                )
              else if (_progress.hasError)
                Column(
                  children: [
                    Icon(
                      Icons.error,
                      size: 64,
                      color: Colors.red,
                    ),
                    const SizedBox(height: 24),
                    Text(
                      'Sync Failed',
                      style: TextStyle(
                        fontSize: 24,
                        fontWeight: FontWeight.bold,
                        color: Colors.red,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      _progress.errorMessage ?? 'Unknown error',
                      style: TextStyle(
                        fontSize: 14,
                        color: Colors.grey[400],
                      ),
                      textAlign: TextAlign.center,
                    ),
                  ],
                )
              else
                const CircularProgressIndicator(),

              const SizedBox(height: 48),

              // Status Message
              Text(
                _getStatusMessage(),
                style: TextStyle(
                  fontSize: 16,
                  color: Colors.grey[400],
                ),
                textAlign: TextAlign.center,
              ),

              const SizedBox(height: 48),

              // Cancel Button (only if in progress)
              if (_progress.isInProgress)
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton(
                    onPressed: _cancelSync,
                    style: OutlinedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(vertical: 16),
                      side: const BorderSide(color: Colors.red),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    child: const Text(
                      'Cancel Sync',
                      style: TextStyle(color: Colors.red),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  String _getStatusMessage() {
    switch (_progress.status) {
      case SyncStatus.connecting:
        return 'Connecting to ${widget.pet.tagName}...';
      case SyncStatus.syncing:
        return 'Syncing activity data...';
      case SyncStatus.completed:
        return 'Activity data synced successfully!';
      case SyncStatus.error:
        return 'Error: ${_progress.errorMessage}';
      case SyncStatus.cancelled:
        return 'Sync cancelled';
      default:
        return 'Preparing sync...';
    }
  }
}
