import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_blue_plus/flutter_blue_plus.dart';
import 'package:smart_pet_tag/core/config/app_config.dart';
import 'package:smart_pet_tag/core/theme/app_theme.dart';
import 'package:smart_pet_tag/models/activity_hour.dart';
import 'package:smart_pet_tag/models/pet_model.dart';
import 'package:smart_pet_tag/models/sync_progress.dart';
import 'package:smart_pet_tag/services/ble_service.dart';
import 'package:smart_pet_tag/services/storage_service.dart';
import 'package:smart_pet_tag/widgets/debug_tag_data_popup.dart';

class SyncScreen extends StatefulWidget {
  final Pet pet;
  final BluetoothDevice? device;
  final BleService bleService;
  final StorageService storageService;

  const SyncScreen({
    required this.pet,
    required this.bleService,
    required this.storageService,
    super.key,
    this.device,
  });

  @override
  State<SyncScreen> createState() => _SyncScreenState();
}

class _SyncScreenState extends State<SyncScreen>
    with SingleTickerProviderStateMixin {
  SyncProgress _progress = SyncProgress.idle();
  bool _isConnected = false;
  bool _isRomTag = false; // ROM tag: use Debug to read daily log
  StreamSubscription<ActivityHour>? _syncSubscription;
  final List<ActivityHour> _syncedData = [];
  late AnimationController _animationController;

  @override
  void initState() {
    super.initState();
    _animationController = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 2),
    )..repeat();
    _startSync();
  }

  @override
  void dispose() {
    _syncSubscription?.cancel();
    _animationController.dispose();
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
          await Future<void>.delayed(const Duration(seconds: 2));
          scanResults = await widget.bleService.scanResultsStream
              .timeout(const Duration(seconds: 10))
              .first;
        } catch (e) {
          try {
            await widget.bleService.startScan();
            await Future<void>.delayed(const Duration(seconds: 2));
            scanResults = await widget.bleService.scanResultsStream
                .timeout(const Duration(seconds: 8))
                .first;
          } catch (e2) {
            // Ignore retry failures
          }
        }

        if (scanResults == null || scanResults.isEmpty) {
          throw Exception(
            'No devices found. Please ensure the tag is powered on and nearby.',
          );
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
          throw Exception(
            'Device not found. Please ensure the tag is powered on and nearby.',
          );
        }

        device = matchingResult.device;
      }

      if (needsConnection) {
        final connected = await widget.bleService.connectToDevice(device);
        if (!connected) {
          throw Exception('Failed to connect to device. Please try again.');
        }
      }

      if (mounted) {
        setState(() {
          _isConnected = true;
        });
      }

      await _syncData();
    } catch (e) {
      setState(() {
        _progress = SyncProgress.error(errorMessage: e.toString());
      });
    }
  }

  Future<void> _syncData() async {
    setState(() {
      _progress = SyncProgress.syncing(recordsSynced: 0, totalRecords: 0);
    });

    try {
      // Send current date/time to ROM tag so it knows latest sync (same as Python gateway).
      if (widget.bleService.hasRomTimeCharacteristic) {
        await widget.bleService.syncTimeToTag();
      }

      int recordCount = 0;

      await Future<void>.delayed(const Duration(milliseconds: 300));

      _syncSubscription = widget.bleService
          .syncActivityData(widget.pet.id!)
          .listen((activity) async {
            await widget.storageService.saveActivityData(activity);

            if (mounted) {
              setState(() {
                _syncedData.add(activity);
                recordCount++;
                _progress = SyncProgress.syncing(
                  recordsSynced: recordCount,
                  totalRecords: recordCount,
                  startTime: _progress.startTime,
                );
              });
            }
          });

      await Future<void>.delayed(const Duration(milliseconds: 200));

      await widget.bleService.sendSyncCommand(BleConfig.syncStartCommand);

      widget.bleService.syncProgressStream.listen((update) {
        if (!mounted) return;

        if (update['type'] == 'start' && update.containsKey('totalRecords')) {
          setState(() {
            _progress = SyncProgress.syncing(
              recordsSynced: _progress.recordsSynced,
              totalRecords: update['totalRecords'] as int,
              startTime: _progress.startTime,
            );
          });
        } else if (update['type'] == 'rom_tag') {
          setState(() {
            _isRomTag = true;
            _progress = SyncProgress.completed(
              recordsSynced: 0,
              totalRecords: 0,
              startTime: _progress.startTime,
            );
          });
          _logSyncHistory(true);
          // Do not auto-close so user can tap Debug → Read from tag
        } else if (update['type'] == 'complete') {
          setState(() {
            _progress = SyncProgress.completed(
              recordsSynced: _progress.recordsSynced,
              totalRecords:
                  (update['totalRecords'] as int?) ?? _progress.recordsSynced,
              startTime: _progress.startTime,
            );
          });

          _logSyncHistory(true);

          // Auto-close after 2 seconds only for normal sync (not ROM tag)
          if (!_isRomTag) {
            Future.delayed(const Duration(seconds: 2), () {
              if (mounted) {
                Navigator.pop(context, true);
              }
            });
          }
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
      backgroundColor: AppColors.backgroundColor,
      appBar: AppBar(
        backgroundColor: AppColors.backgroundColor,
        leading: IconButton(
          icon: const Icon(Icons.close, color: AppColors.textPrimary),
          onPressed: () => Navigator.pop(context, false),
        ),
        title: const Text(
          'Sync Activity Data',
          style: TextStyle(
            color: AppColors.textPrimary,
            fontWeight: FontWeight.w600,
          ),
        ),
        centerTitle: true,
        leadingWidth: 48,
        actions: [
          IconButton(
            icon: const Icon(Icons.bug_report_outlined),
            onPressed: () => DebugTagDataPopup.show(context, widget.bleService),
            color: AppColors.textSecondary,
            tooltip: 'Show tag data (debug)',
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) {
            return SingleChildScrollView(
              child: ConstrainedBox(
                constraints: BoxConstraints(minHeight: constraints.maxHeight),
                child: Center(
                  child: SizedBox(
                    width: double.infinity,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 24,
                        vertical: 24,
                      ),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.center,
                        children: [
                          // Connection Status Badge
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 16,
                              vertical: 8,
                            ),
                            decoration: BoxDecoration(
                              color: _isConnected
                                  ? AppColors.successLight
                                  : AppColors.warningLight,
                              borderRadius: BorderRadius.circular(20),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  _isConnected
                                      ? Icons.check_circle
                                      : Icons.bluetooth_searching,
                                  color: _isConnected
                                      ? AppColors.successColor
                                      : AppColors.warningColor,
                                  size: 16,
                                ),
                                const SizedBox(width: 8),
                                Text(
                                  _isConnected ? 'Connected' : 'Connecting...',
                                  style: TextStyle(
                                    color: _isConnected
                                        ? AppColors.successColor
                                        : AppColors.warningColor,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 60),
                          if (_progress.isInProgress)
                            _buildSyncingUI()
                          else if (_progress.isComplete)
                            _buildCompleteUI()
                          else if (_progress.hasError)
                            _buildErrorUI()
                          else
                            _buildConnectingUI(),
                          const SizedBox(height: 48),
                          Text(
                            _getStatusMessage(),
                            style: const TextStyle(
                              fontSize: 16,
                              color: AppColors.textSecondary,
                            ),
                            textAlign: TextAlign.center,
                          ),
                          const SizedBox(height: 48),
                          if (_progress.isInProgress)
                            SizedBox(
                              width: double.infinity,
                              child: OutlinedButton(
                                onPressed: _cancelSync,
                                style: OutlinedButton.styleFrom(
                                  foregroundColor: AppColors.errorColor,
                                  side: const BorderSide(
                                    color: AppColors.errorColor,
                                  ),
                                  padding: const EdgeInsets.symmetric(
                                    vertical: 16,
                                  ),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(12),
                                  ),
                                ),
                                child: const Text('Cancel Sync'),
                              ),
                            ),
                          if (_progress.hasError)
                            SizedBox(
                              width: double.infinity,
                              child: ElevatedButton(
                                onPressed: _startSync,
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: AppColors.primaryColor,
                                  foregroundColor: Colors.white,
                                  padding: const EdgeInsets.symmetric(
                                    vertical: 16,
                                  ),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(12),
                                  ),
                                ),
                                child: const Text('Try Again'),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _buildConnectingUI() {
    return const Column(
      children: [
        SizedBox(
          width: 100,
          height: 100,
          child: CircularProgressIndicator(
            strokeWidth: 4,
            color: AppColors.primaryColor,
          ),
        ),
        SizedBox(height: 24),
        Text(
          'Searching for tag...',
          style: TextStyle(
            fontSize: 18,
            fontWeight: FontWeight.w600,
            color: AppColors.textPrimary,
          ),
        ),
      ],
    );
  }

  Widget _buildSyncingUI() {
    final progress = _progress.totalRecords > 0 ? _progress.progress : 0.0;

    return Column(
      children: [
        // Progress ring
        SizedBox(
          width: 140,
          height: 140,
          child: Stack(
            children: [
              // Background ring
              const SizedBox.expand(
                child: CircularProgressIndicator(
                  value: 1,
                  strokeWidth: 8,
                  color: AppColors.divider,
                ),
              ),
              // Progress ring
              SizedBox.expand(
                child: CircularProgressIndicator(
                  value: progress,
                  strokeWidth: 8,
                  color: AppColors.primaryColor,
                  strokeCap: StrokeCap.round,
                ),
              ),
              // Percentage in center
              Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      '${_progress.progressPercent}%',
                      style: const TextStyle(
                        fontSize: 32,
                        fontWeight: FontWeight.bold,
                        color: AppColors.textPrimary,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 24),
        Text(
          '${_progress.recordsSynced} / ${_progress.totalRecords > 0 ? _progress.totalRecords : "?"} records',
          style: const TextStyle(fontSize: 16, color: AppColors.textSecondary),
        ),
      ],
    );
  }

  Widget _buildCompleteUI() {
    return Column(
      children: [
        Container(
          width: 100,
          height: 100,
          decoration: const BoxDecoration(
            color: AppColors.successLight,
            shape: BoxShape.circle,
          ),
          child: const Icon(
            Icons.check,
            size: 56,
            color: AppColors.successColor,
          ),
        ),
        const SizedBox(height: 24),
        Text(
          _isRomTag ? 'ROM tag connected' : 'Sync Complete!',
          style: const TextStyle(
            fontSize: 24,
            fontWeight: FontWeight.bold,
            color: AppColors.successColor,
          ),
        ),
        const SizedBox(height: 8),
        Text(
          _isRomTag
              ? 'Use the bug icon above to read daily log'
              : 'Synced ${_progress.recordsSynced} records',
          style: const TextStyle(fontSize: 16, color: AppColors.textSecondary),
          textAlign: TextAlign.center,
        ),
      ],
    );
  }

  Widget _buildErrorUI() {
    return Column(
      children: [
        Container(
          width: 100,
          height: 100,
          decoration: BoxDecoration(
            color: AppColors.errorColor.withOpacity(0.1),
            shape: BoxShape.circle,
          ),
          child: const Icon(
            Icons.error_outline,
            size: 56,
            color: AppColors.errorColor,
          ),
        ),
        const SizedBox(height: 24),
        const Text(
          'Sync Failed',
          style: TextStyle(
            fontSize: 24,
            fontWeight: FontWeight.bold,
            color: AppColors.errorColor,
          ),
        ),
        const SizedBox(height: 8),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 24),
          child: Text(
            _progress.errorMessage ?? 'Unknown error occurred',
            style: const TextStyle(
              fontSize: 14,
              color: AppColors.textSecondary,
            ),
            textAlign: TextAlign.center,
          ),
        ),
      ],
    );
  }

  String _getStatusMessage() {
    switch (_progress.status) {
      case SyncStatus.connecting:
        return 'Connecting to ${widget.pet.tagName}...';
      case SyncStatus.syncing:
        return 'Syncing activity data...';
      case SyncStatus.completed:
        return _isRomTag
            ? 'Tap the bug icon to open Debug and read daily log from tag.'
            : 'Activity data synced successfully!';
      case SyncStatus.error:
        return '';
      case SyncStatus.cancelled:
        return 'Sync cancelled';
      default:
        return 'Preparing sync...';
    }
  }
}
