import 'dart:math' as math;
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
  bool _showInstruction = true;
  final List<ActivityHour> _syncedData = [];

  late final AnimationController _pulseCtrl;
  late final AnimationController _spinCtrl;
  late final AnimationController _checkCtrl;
  late final Animation<double> _pulse;

  String _status = '';

  @override
  void initState() {
    super.initState();
    _pulseCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1800),
    )..repeat(reverse: true);
    _pulse = Tween<double>(
      begin: 0.92,
      end: 1.0,
    ).animate(CurvedAnimation(parent: _pulseCtrl, curve: Curves.easeInOut));
    _spinCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1400),
    )..repeat();
    _checkCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 600),
    );
  }

  @override
  void dispose() {
    _pulseCtrl.dispose();
    _spinCtrl.dispose();
    _checkCtrl.dispose();
    super.dispose();
  }

  // ---------------------------------------------------------------------------
  // Sync logic
  // ---------------------------------------------------------------------------

  Future<void> _startSync() async {
    _setStatus('Searching for tag…');
    setState(() => _progress = SyncProgress.connecting());

    try {
      BluetoothDevice? device = widget.device;
      bool needsConnect = true;

      if (widget.bleService.isConnected) {
        final cd = widget.bleService.connectedDevice;
        if (cd?.remoteId.str == widget.pet.tagId) {
          device = cd;
          needsConnect = false;
        } else {
          await widget.bleService.disconnect();
        }
      }

      if (device == null || needsConnect) {
        final result = await widget.bleService.scanForTag(widget.pet.tagId);
        if (result == null) throw Exception('Tag not found — is it nearby?');
        device = result.device;
      }

      _setStatus('Connecting…');
      if (needsConnect) {
        final ok = await widget.bleService.connectToDevice(device);
        if (!ok) throw Exception('Connection failed');
      }

      if (!mounted) return;
      setState(() => _isConnected = true);
      _setStatus('Syncing…');

      await _syncData();
    } catch (e) {
      if (mounted) {
        setState(() {
          _progress = SyncProgress.error(errorMessage: e.toString());
          _status = '';
        });
      }
    }
  }

  Future<void> _syncData() async {
    if (!mounted) return;
    setState(() {
      _progress = SyncProgress.syncing(recordsSynced: 0, totalRecords: 0);
    });

    try {
      if (!widget.bleService.hasRomDataCharacteristic) {
        throw Exception('Tag does not expose the MLP data characteristic');
      }
      await _syncRom();
    } on RomSyncException catch (e) {
      // #85 / #86: BleService aborted the sync. If records came through
      // before the abort (typical for the `time_ack_failed` case), save
      // them locally — storage's ConflictAlgorithm.replace makes the
      // tag's next-sync resend idempotent. Then log the sync as an
      // error so we don't claim success when the tag still considers
      // those hours undelivered.
      if (e.partialRecords.isNotEmpty) {
        try {
          await widget.storageService.saveActivityDataBatch(e.partialRecords);
        } catch (_) {
          // Best-effort persistence; if it fails the tag will resend
          // next sync. Don't escalate into the error UI.
        }
      }
      if (mounted) {
        setState(() {
          _progress = SyncProgress.error(
            errorMessage: e.partialRecords.isEmpty
                ? e.message
                : 'Saved ${e.partialRecords.length} hour'
                      "${e.partialRecords.length == 1 ? '' : 's'} "
                      "but the tag didn't acknowledge — will retry next sync.",
            startTime: _progress.startTime,
          );
          _status = '';
        });
        await _logSync(false);
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _progress = SyncProgress.error(
            errorMessage: e.toString(),
            startTime: _progress.startTime,
          );
          _status = '';
        });
        await _logSync(false);
      }
    }
  }

  Future<void> _syncRom() async {
    _setStatus('Receiving data…');
    final records = await widget.bleService.performRomSync(widget.pet.id!);
    await widget.storageService.saveActivityDataBatch(records);

    if (!mounted) return;
    setState(() {
      _syncedData.addAll(records);
      _progress = SyncProgress.completed(
        recordsSynced: records.length,
        totalRecords: records.length,
        startTime: _progress.startTime,
      );
    });
    _checkCtrl.forward();

    if (records.isEmpty) {
      _setStatus(
        'No completed hours on the tag yet — keep it on your pet; '
        'a full hour must finish before data appears. Sync again later.',
      );
    } else {
      final n = records.length;
      _setStatus(
        n == 1 ? 'Synced 1 completed hour' : 'Synced $n completed hours',
      );
    }

    await _logSync(true);

    // Capture live battery (#45): the link is still up here, but the
    // pet-detail screen receives our `Navigator.pop` result *after*
    // potential disconnect. readLiveBatteryPercent caches the value in
    // BleService, so the detail screen can surface it via
    // latestBatteryPercent() even after the link drops. Best-effort —
    // sync result is unaffected if this fails.
    await widget.bleService.readLiveBatteryPercent();

    Future.delayed(const Duration(seconds: 3), () {
      if (mounted) Navigator.pop(context, true);
    });
  }

  void _setStatus(String s) {
    if (mounted) setState(() => _status = s);
  }

  Future<void> _logSync(bool ok) async {
    try {
      await widget.storageService.logSyncHistory(
        petId: widget.pet.id!,
        syncStart: _progress.startTime ?? DateTime.now(),
        syncEnd: DateTime.now(),
        recordsSynced: _progress.recordsSynced,
        status: ok ? 'completed' : 'error',
      );
    } catch (_) {}
  }

  Future<void> _cancel() async {
    await widget.bleService.disconnect();
    if (!mounted) return;
    setState(
      () => _progress = SyncProgress.cancelled(startTime: _progress.startTime),
    );
    await _logSync(false);
    if (mounted) Navigator.pop(context, false);
  }

  // ---------------------------------------------------------------------------
  // UI
  // ---------------------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        leading: IconButton(
          icon: const Icon(Icons.close_rounded, color: AppColors.textSecondary),
          onPressed: () => Navigator.pop(context, false),
        ),
      ),
      body: SafeArea(
        child: AnimatedSwitcher(
          duration: UiConfig.animationNormal,
          child: _showInstruction ? _instructionView() : _syncView(),
        ),
      ),
    );
  }

  // -- Instruction page -------------------------------------------------------

  Widget _instructionView() {
    return Padding(
      key: const ValueKey('instruction'),
      padding: const EdgeInsets.symmetric(horizontal: UiConfig.paddingXLarge),
      child: Column(
        children: [
          const Spacer(flex: 2),
          Container(
            width: 96,
            height: 96,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: AppColors.primaryLight.withValues(alpha: 0.5),
            ),
            child: const Icon(
              Icons.pets_rounded,
              size: 44,
              color: AppColors.primary,
            ),
          ),
          const SizedBox(height: UiConfig.paddingLarge),
          const Text('Ready to sync', style: AppTextStyles.heading2),
          const SizedBox(height: UiConfig.paddingSmall),
          Text(
            'Keep your phone near ${widget.pet.petName}\'s tag',
            style: AppTextStyles.bodyMedium,
            textAlign: TextAlign.center,
          ),
          const Spacer(flex: 3),
          SizedBox(
            width: double.infinity,
            child: ElevatedButton(
              onPressed: () {
                setState(() => _showInstruction = false);
                _startSync();
              },
              child: const Text('Start Sync'),
            ),
          ),
          const SizedBox(height: UiConfig.paddingLarge),
        ],
      ),
    );
  }

  // -- Active sync page -------------------------------------------------------

  Widget _syncView() {
    return SizedBox.expand(
      key: const ValueKey('sync'),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: UiConfig.paddingLarge),
        child: Column(
          children: [
            const SizedBox(height: UiConfig.paddingSmall),
            Center(child: _badge()),
            const Spacer(flex: 2),
            Center(child: _centerVisual()),
            const SizedBox(height: UiConfig.paddingLarge),
            SizedBox(
              width: double.infinity,
              child: AnimatedSwitcher(
                duration: UiConfig.animationFast,
                child: Text(
                  _status,
                  key: ValueKey(_status),
                  style: AppTextStyles.bodyMedium,
                  textAlign: TextAlign.center,
                ),
              ),
            ),
            const Spacer(flex: 3),
            if (_progress.isInProgress)
              _actionButton('Cancel', AppColors.textSecondary, _cancel),
            if (_progress.hasError)
              _actionButton('Try Again', AppColors.primary, _startSync),
            const SizedBox(height: UiConfig.paddingLarge),
          ],
        ),
      ),
    );
  }

  Widget _badge() {
    final connected = _isConnected;
    final color = connected ? AppColors.success : AppColors.textMuted;
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: UiConfig.paddingMedium,
        vertical: UiConfig.paddingSlim,
      ),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(UiConfig.radiusXLarge),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            connected
                ? Icons.bluetooth_connected_rounded
                : Icons.bluetooth_searching_rounded,
            size: 14,
            color: color,
          ),
          const SizedBox(width: UiConfig.paddingSlim),
          Text(
            connected ? 'Connected' : 'Searching…',
            style: AppTextStyles.bodyMedium.copyWith(
              fontWeight: FontWeight.w500,
              color: color,
            ),
          ),
        ],
      ),
    );
  }

  Widget _centerVisual() {
    if (_progress.isComplete) return _completeVisual();
    if (_progress.hasError) return _errorVisual();
    if (_progress.status == SyncStatus.syncing) return _syncingVisual();
    return _connectingVisual();
  }

  Widget _connectingVisual() {
    return ScaleTransition(
      scale: _pulse,
      child: _circle(
        88,
        AppColors.primaryLight,
        Icons.bluetooth_searching_rounded,
        36,
        AppColors.primary,
      ),
    );
  }

  Widget _syncingVisual() {
    return SizedBox(
      width: 120,
      height: 120,
      child: AnimatedBuilder(
        animation: _spinCtrl,
        builder: (_, child) => CustomPaint(
          painter: _ArcPainter(
            progress: _spinCtrl.value,
            color: AppColors.primary,
          ),
          child: child,
        ),
        child: Center(
          child: Text(
            _progress.recordsSynced > 0 ? '${_progress.recordsSynced}' : '…',
            style: AppTextStyles.heading3.copyWith(
              fontWeight: FontWeight.bold,
              color: _progress.recordsSynced > 0
                  ? AppColors.textPrimary
                  : AppColors.textMuted,
            ),
          ),
        ),
      ),
    );
  }

  Widget _completeVisual() {
    final count = _progress.recordsSynced;
    final done = count > 0;
    final mins = DateTime.now().minute;
    return ScaleTransition(
      scale: CurvedAnimation(parent: _checkCtrl, curve: Curves.elasticOut),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          _circle(
            88,
            done ? AppColors.successLight : AppColors.primaryLight,
            done ? Icons.check_rounded : Icons.schedule_rounded,
            40,
            done ? AppColors.success : AppColors.primary,
          ),
          const SizedBox(height: UiConfig.paddingMedium),
          Text(
            done ? 'Done' : 'Recording…',
            style: AppTextStyles.activityValue.copyWith(
              color: done ? AppColors.success : AppColors.primary,
            ),
          ),
          const SizedBox(height: UiConfig.paddingMicro),
          Text(
            done
                ? _summary(count, mins)
                : '~${60 - mins} min until next record',
            style: AppTextStyles.bodySmall,
          ),
        ],
      ),
    );
  }

  Widget _errorVisual() {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        _circle(
          88,
          AppColors.error.withValues(alpha: 0.08),
          Icons.wifi_off_rounded,
          36,
          AppColors.error,
        ),
        const SizedBox(height: UiConfig.paddingMedium),
        Text(
          'Sync failed',
          style: AppTextStyles.activityValue.copyWith(color: AppColors.error),
        ),
        const SizedBox(height: UiConfig.paddingXSmall),
        Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: UiConfig.paddingLarge,
          ),
          child: Text(
            _progress.errorMessage ?? 'Unknown error',
            style: AppTextStyles.bodySmall,
            textAlign: TextAlign.center,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
        ),
      ],
    );
  }

  // -- Helpers ----------------------------------------------------------------

  Widget _circle(
    double size,
    Color bg,
    IconData icon,
    double iconSize,
    Color iconColor,
  ) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(shape: BoxShape.circle, color: bg),
      child: Icon(icon, size: iconSize, color: iconColor),
    );
  }

  Widget _actionButton(String label, Color color, VoidCallback onTap) {
    return SizedBox(
      width: double.infinity,
      child: TextButton(
        onPressed: onTap,
        style: TextButton.styleFrom(
          foregroundColor: color,
          padding: const EdgeInsets.symmetric(
            vertical: UiConfig.paddingButtonVertical,
          ),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(UiConfig.radiusMedium),
          ),
        ),
        child: Text(
          label,
          style: AppTextStyles.bodyLarge.copyWith(fontWeight: FontWeight.w600),
        ),
      ),
    );
  }

  String _summary(int count, int minsIntoHour) {
    final full = count - 1;
    if (full <= 0) return 'Synced $minsIntoHour min of current hour';
    return '$full hr${full > 1 ? 's' : ''} + $minsIntoHour min synced';
  }
}

/// Spinning arc indicator for the syncing state.
class _ArcPainter extends CustomPainter {
  final double progress;
  final Color color;

  _ArcPainter({required this.progress, required this.color});

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final paint = Paint()
      ..color = AppColors.divider
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3
      ..strokeCap = StrokeCap.round;

    canvas.drawOval(rect.deflate(4), paint);

    paint.color = color;
    const sweepAngle = math.pi * 0.8;
    canvas.drawArc(
      rect.deflate(4),
      2 * math.pi * progress - math.pi / 2,
      sweepAngle,
      false,
      paint,
    );
  }

  @override
  bool shouldRepaint(_ArcPainter old) => old.progress != progress;
}
