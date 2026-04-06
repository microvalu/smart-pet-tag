import 'dart:async';
import 'package:flutter/material.dart';
import 'package:smart_pet_tag/services/ble_service.dart';
import 'package:smart_pet_tag/theme/app_theme.dart';

enum _CalibState { ready, running, success, failed }

class CalibrationSheet extends StatefulWidget {
  final BleService bleService;

  const CalibrationSheet({required this.bleService, super.key});

  /// Shows the calibration sheet. Returns `true` on success, `false` on fail, `null` if cancelled.
  static Future<bool?> show({
    required BuildContext context,
    required BleService bleService,
  }) {
    return showModalBottomSheet<bool>(
      context: context,
      isDismissible: false,
      enableDrag: false,
      backgroundColor: Colors.transparent,
      builder: (_) => CalibrationSheet(bleService: bleService),
    );
  }

  @override
  State<CalibrationSheet> createState() => _CalibrationSheetState();
}

class _CalibrationSheetState extends State<CalibrationSheet> {
  _CalibState _state = _CalibState.ready;
  double _progress = 0;
  Timer? _timer;
  int _elapsed = 0;
  static const int _durationSec = 5;

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _startCalibration() async {
    setState(() {
      _state = _CalibState.running;
      _progress = 0;
      _elapsed = 0;
    });

    _timer = Timer.periodic(const Duration(milliseconds: 100), (t) {
      _elapsed += 100;
      if (mounted) {
        setState(() {
          _progress = (_elapsed / (_durationSec * 1000)).clamp(0.0, 1.0);
        });
      }
      if (_elapsed >= _durationSec * 1000) {
        t.cancel();
      }
    });

    final sent = await widget.bleService.sendCalibrateCommand();
    if (!sent) {
      _timer?.cancel();
      if (mounted) {
        setState(() {
          _state = _CalibState.failed;
          _progress = 0;
        });
      }
      return;
    }

    final result = await widget.bleService.waitForCalibrationResult(
      timeout: const Duration(seconds: 10),
    );

    _timer?.cancel();

    if (!mounted) return;

    if (result == true) {
      setState(() {
        _state = _CalibState.success;
        _progress = 1;
      });
      await Future<void>.delayed(const Duration(milliseconds: 800));
      if (mounted) Navigator.pop(context, true);
    } else {
      setState(() {
        _state = _CalibState.failed;
        _progress = 0;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(top: 80),
      decoration: const BoxDecoration(
        color: AppColors.card,
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
      child: SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Center(
              child: Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: AppColors.divider,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            const SizedBox(height: 24),
            Icon(
              _state == _CalibState.success
                  ? Icons.check_circle
                  : _state == _CalibState.failed
                      ? Icons.error
                      : Icons.straighten,
              size: 48,
              color: _state == _CalibState.success
                  ? AppColors.success
                  : _state == _CalibState.failed
                      ? AppColors.error
                      : AppColors.primary,
            ),
            const SizedBox(height: 16),
            Text(
              _state == _CalibState.ready
                  ? 'Calibrate Tag'
                  : _state == _CalibState.running
                      ? 'Calibrating…'
                      : _state == _CalibState.success
                          ? 'Calibration Complete'
                          : 'Calibration Failed',
              style: const TextStyle(
                fontSize: 20,
                fontWeight: FontWeight.w600,
                color: AppColors.textPrimary,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              _state == _CalibState.ready
                  ? 'Place the tag on a flat surface in upright position and keep it still.'
                  : _state == _CalibState.running
                      ? 'Keep the tag still…'
                      : _state == _CalibState.success
                          ? 'The tag is ready to use.'
                          : 'Please try again. Make sure the tag is still and connected.',
              style: const TextStyle(
                fontSize: 14,
                color: AppColors.textSecondary,
              ),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 24),
            if (_state == _CalibState.running || _state == _CalibState.success)
              ClipRRect(
                borderRadius: BorderRadius.circular(8),
                child: LinearProgressIndicator(
                  value: _progress,
                  minHeight: 8,
                  backgroundColor: AppColors.surface,
                  valueColor: AlwaysStoppedAnimation(
                    _state == _CalibState.success
                        ? AppColors.success
                        : AppColors.primary,
                  ),
                ),
              ),
            const SizedBox(height: 24),
            if (_state == _CalibState.ready)
              SizedBox(
                width: double.infinity,
                child: ElevatedButton(
                  onPressed: _startCalibration,
                  child: const Text('Start Calibration'),
                ),
              ),
            if (_state == _CalibState.failed) ...[
              SizedBox(
                width: double.infinity,
                child: ElevatedButton(
                  onPressed: _startCalibration,
                  child: const Text('Retry'),
                ),
              ),
              const SizedBox(height: 8),
              SizedBox(
                width: double.infinity,
                child: TextButton(
                  onPressed: () => Navigator.pop(context, false),
                  child: const Text('Skip'),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
