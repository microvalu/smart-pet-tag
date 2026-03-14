import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_blue_plus/flutter_blue_plus.dart';
import 'package:smart_pet_tag/config/app_config.dart';
import 'package:smart_pet_tag/theme/app_theme.dart';
import 'package:smart_pet_tag/models/activity_hour.dart';
import 'package:smart_pet_tag/models/pet_model.dart';
import 'package:smart_pet_tag/models/sync_progress.dart';
import 'package:smart_pet_tag/services/ble_service.dart';
import 'package:smart_pet_tag/services/storage_service.dart';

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

class _SyncScreenState extends State<SyncScreen> with TickerProviderStateMixin {
  SyncProgress _progress = SyncProgress.idle();
  bool _isConnected = false;
  bool _showInstructionPage = true;
  StreamSubscription<ActivityHour>? _syncSubscription;
  final List<ActivityHour> _syncedData = [];

  late AnimationController _pulseController;
  late AnimationController _waveController;
  late AnimationController _checkController;
  late Animation<double> _pulseAnimation;

  String _statusLine = '';

  @override
  void initState() {
    super.initState();
    _pulseController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1500),
    )..repeat(reverse: true);
    _pulseAnimation = Tween<double>(begin: 0.85, end: 1.0).animate(
      CurvedAnimation(parent: _pulseController, curve: Curves.easeInOut),
    );

    _waveController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2000),
    )..repeat();

    _checkController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 600),
    );
  }

  @override
  void dispose() {
    _syncSubscription?.cancel();
    _pulseController.dispose();
    _waveController.dispose();
    _checkController.dispose();
    super.dispose();
  }

  Future<void> _startSync() async {
    _updateStatus('Searching for ${widget.pet.petName}\'s tag...');
    setState(() {
      _progress = SyncProgress.connecting();
    });

    try {
      BluetoothDevice? device = widget.device;
      bool needsConnection = true;

      if (widget.bleService.isConnected) {
        final connectedDevice = widget.bleService.connectedDevice;
        if (connectedDevice?.remoteId.str == widget.pet.tagId) {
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
        } catch (_) {
          try {
            await widget.bleService.startScan();
            await Future<void>.delayed(const Duration(seconds: 2));
            scanResults = await widget.bleService.scanResultsStream
                .timeout(const Duration(seconds: 8))
                .first;
          } catch (_) {}
        }

        if (scanResults == null || scanResults.isEmpty) {
          throw Exception(
            'Tag not found. Make sure it\'s powered on and nearby.',
          );
        }

        ScanResult? matchingResult;
        try {
          matchingResult = scanResults.firstWhere(
            (r) => r.device.remoteId.str == widget.pet.tagId,
          );
        } catch (_) {
          if (scanResults.isNotEmpty) matchingResult = scanResults.first;
        }

        if (matchingResult == null) {
          throw Exception('Tag not found nearby. Please bring it closer.');
        }
        device = matchingResult.device;
      }

      _updateStatus('Connecting...');

      if (needsConnection) {
        final connected = await widget.bleService.connectToDevice(device);
        if (!connected) {
          throw Exception('Connection failed. Please try again.');
        }
      }

      if (mounted) {
        setState(() => _isConnected = true);
        _updateStatus('Connected! Starting sync...');
      }

      await _syncData();
    } catch (e) {
      setState(() {
        _progress = SyncProgress.error(errorMessage: e.toString());
        _statusLine = '';
      });
    }
  }

  Future<void> _syncData() async {
    setState(() {
      _progress = SyncProgress.syncing(recordsSynced: 0, totalRecords: 0);
    });

    try {
      if (widget.bleService.hasRomDailyCharacteristic) {
        await _syncRomTag();
        return;
      }
      await _syncJsonTag();
    } catch (e) {
      setState(() {
        _progress = SyncProgress.error(
          errorMessage: e.toString(),
          startTime: _progress.startTime,
        );
        _statusLine = '';
      });
      await _logSyncHistory(false);
    }
  }

  Future<void> _syncRomTag() async {
    _updateStatus('Requesting data from tag...');

    await Future<void>.delayed(const Duration(milliseconds: 400));
    _updateStatus('Receiving activity records...');

    final records = await widget.bleService.performRomSync(widget.pet.id!);

    for (final activity in records) {
      await widget.storageService.saveActivityData(activity);
    }

    if (mounted) {
      setState(() {
        _syncedData.addAll(records);
        _progress = SyncProgress.completed(
          recordsSynced: records.length,
          totalRecords: records.length,
          startTime: _progress.startTime,
        );
      });
      _checkController.forward();

      if (records.isEmpty) {
        _updateStatus('Your tag is up to date — no new data to sync.');
      } else {
        _updateStatus(
          'Transferred ${records.length} hour${records.length == 1 ? '' : 's'} '
          'of activity data.',
        );
      }
    }

    await _logSyncHistory(true);

    Future.delayed(const Duration(seconds: 3), () {
      if (mounted) Navigator.pop(context, true);
    });
  }

  Future<void> _syncJsonTag() async {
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
            _updateStatus('Received $recordCount records...');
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
      } else if (update['type'] == 'complete') {
        final total =
            (update['totalRecords'] as int?) ?? _progress.recordsSynced;
        setState(() {
          _progress = SyncProgress.completed(
            recordsSynced: _progress.recordsSynced,
            totalRecords: total,
            startTime: _progress.startTime,
          );
        });
        _checkController.forward();
        _logSyncHistory(true);
        Future.delayed(const Duration(seconds: 2), () {
          if (mounted) Navigator.pop(context, true);
        });
      }
    });
  }

  void _updateStatus(String msg) {
    if (mounted) setState(() => _statusLine = msg);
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
    } catch (_) {}
  }

  Future<void> _cancelSync() async {
    _syncSubscription?.cancel();
    await widget.bleService.stopSync();
    await widget.bleService.disconnect();
    setState(() {
      _progress = SyncProgress.cancelled(startTime: _progress.startTime);
    });
    await _logSyncHistory(false);
    if (mounted) Navigator.pop(context, false);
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
      ),
      body: SafeArea(
        child: _showInstructionPage
            ? _buildInstructionPage()
            : LayoutBuilder(
                builder: (context, constraints) {
                  return SingleChildScrollView(
                    child: ConstrainedBox(
                      constraints: BoxConstraints(
                        minHeight: constraints.maxHeight,
                      ),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 24,
                          vertical: 24,
                        ),
                        child: SizedBox(
                          width: double.infinity,
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            crossAxisAlignment: CrossAxisAlignment.center,
                            children: [
                              Center(child: _buildConnectionBadge()),
                              const SizedBox(height: 48),
                              Center(child: _buildCenterVisual()),
                              const SizedBox(height: 32),
                              Center(
                                child: AnimatedSwitcher(
                                  duration: const Duration(milliseconds: 300),
                                  child: Text(
                                    _statusLine,
                                    key: ValueKey(_statusLine),
                                    style: const TextStyle(
                                      fontSize: 15,
                                      color: AppColors.textSecondary,
                                      height: 1.4,
                                    ),
                                    textAlign: TextAlign.center,
                                  ),
                                ),
                              ),
                              const SizedBox(height: 48),
                              if (_progress.isInProgress) _buildCancelButton(),
                              if (_progress.hasError) _buildRetryButton(),
                            ],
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

  Widget _buildInstructionPage() {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 24),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Container(
            width: 120,
            height: 120,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: AppColors.primaryLight.withOpacity(0.4),
            ),
            child: const Icon(
              Icons.near_me,
              size: 56,
              color: AppColors.primaryColor,
            ),
          ),
          const SizedBox(height: 32),
          Text(
            'Stay near the tag',
            style: const TextStyle(
              fontSize: 22,
              fontWeight: FontWeight.bold,
              color: AppColors.textPrimary,
            ),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 16),
          Text(
            'For a successful sync, keep your phone close to your pet\'s tag. '
            'Bluetooth works best within a few feet.',
            style: const TextStyle(
              fontSize: 16,
              color: AppColors.textSecondary,
              height: 1.5,
            ),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 48),
          SizedBox(
            width: double.infinity,
            child: ElevatedButton(
              onPressed: () {
                setState(() => _showInstructionPage = false);
                _startSync();
              },
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.primaryColor,
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(vertical: 16),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
              child: const Text('Start Sync'),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildConnectionBadge() {
    return AnimatedContainer(
      duration: const Duration(milliseconds: 400),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      decoration: BoxDecoration(
        color: _isConnected ? AppColors.successLight : AppColors.warningLight,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            _isConnected ? Icons.check_circle : Icons.bluetooth_searching,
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
    );
  }

  Widget _buildCenterVisual() {
    // Wrap in a stable-sized container to prevent layout shift when switching
    // between connecting, syncing, and complete states.
    return SizedBox(
      width: 220,
      height: 220,
      child: Center(
        child: _progress.isComplete
            ? _buildCompleteVisual()
            : _progress.hasError
            ? _buildErrorVisual()
            : _progress.status == SyncStatus.syncing
            ? _buildSyncingVisual()
            : _buildConnectingVisual(),
      ),
    );
  }

  Widget _buildConnectingVisual() {
    return ScaleTransition(
      scale: _pulseAnimation,
      child: Container(
        width: 140,
        height: 140,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: AppColors.primaryLight.withOpacity(0.3),
        ),
        child: Center(
          child: Container(
            width: 100,
            height: 100,
            decoration: const BoxDecoration(
              shape: BoxShape.circle,
              color: AppColors.primaryLight,
            ),
            child: const Icon(
              Icons.bluetooth_searching,
              size: 44,
              color: AppColors.primaryColor,
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildSyncingVisual() {
    return SizedBox(
      width: 160,
      height: 160,
      child: AnimatedBuilder(
        animation: _waveController,
        builder: (context, child) {
          return CustomPaint(
            painter: _WaveRingPainter(
              progress: _waveController.value,
              color: AppColors.primaryColor,
            ),
            child: child,
          );
        },
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (_progress.recordsSynced > 0)
                Text(
                  '${_progress.recordsSynced}',
                  style: const TextStyle(
                    fontSize: 22,
                    fontWeight: FontWeight.bold,
                    color: AppColors.textPrimary,
                  ),
                )
              else
                const Text(
                  '...',
                  style: TextStyle(
                    fontSize: 22,
                    fontWeight: FontWeight.bold,
                    color: AppColors.textMuted,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildCompleteVisual() {
    final count = _progress.recordsSynced;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        ScaleTransition(
          scale: CurvedAnimation(
            parent: _checkController,
            curve: Curves.elasticOut,
          ),
          child: Container(
            width: 110,
            height: 110,
            decoration: const BoxDecoration(
              color: AppColors.successLight,
              shape: BoxShape.circle,
            ),
            child: Icon(
              count > 0 ? Icons.check_rounded : Icons.cloud_done_rounded,
              size: 56,
              color: AppColors.successColor,
            ),
          ),
        ),
        const SizedBox(height: 20),
        Text(
          count > 0 ? 'Sync Complete!' : 'All Caught Up!',
          style: const TextStyle(
            fontSize: 22,
            fontWeight: FontWeight.bold,
            color: AppColors.successColor,
          ),
        ),
        if (count > 0) ...[
          const SizedBox(height: 6),
          Text(
            '$count record${count == 1 ? '' : 's'} synced',
            style: const TextStyle(
              fontSize: 15,
              color: AppColors.textSecondary,
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildErrorVisual() {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.center,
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
        const SizedBox(height: 20),
        const Text(
          'Sync Failed',
          style: TextStyle(
            fontSize: 22,
            fontWeight: FontWeight.bold,
            color: AppColors.errorColor,
          ),
        ),
        const SizedBox(height: 8),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 24),
          child: Text(
            _progress.errorMessage ?? 'Unknown error',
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

  Widget _buildCancelButton() {
    return SizedBox(
      width: double.infinity,
      child: OutlinedButton(
        onPressed: _cancelSync,
        style: OutlinedButton.styleFrom(
          foregroundColor: AppColors.errorColor,
          side: const BorderSide(color: AppColors.errorColor),
          padding: const EdgeInsets.symmetric(vertical: 16),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
        ),
        child: const Text('Cancel Sync'),
      ),
    );
  }

  Widget _buildRetryButton() {
    return SizedBox(
      width: double.infinity,
      child: ElevatedButton(
        onPressed: _startSync,
        style: ElevatedButton.styleFrom(
          backgroundColor: AppColors.primaryColor,
          foregroundColor: Colors.white,
          padding: const EdgeInsets.symmetric(vertical: 16),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
        ),
        child: const Text('Try Again'),
      ),
    );
  }
}

/// Animated expanding rings around the sync icon.
class _WaveRingPainter extends CustomPainter {
  final double progress;
  final Color color;

  _WaveRingPainter({required this.progress, required this.color});

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final maxRadius = size.width / 2;

    for (int i = 0; i < 3; i++) {
      final wave = (progress + i / 3.0) % 1.0;
      final radius = maxRadius * (0.4 + 0.6 * wave);
      final opacity = (1.0 - wave).clamp(0.0, 0.35);

      canvas.drawCircle(
        center,
        radius,
        Paint()
          ..color = color.withOpacity(opacity)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.5,
      );
    }
  }

  @override
  bool shouldRepaint(_WaveRingPainter old) => old.progress != progress;
}
