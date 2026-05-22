import 'dart:async';
import 'package:flutter/material.dart';
import 'package:smart_pet_tag/config/app_config.dart';
import 'package:smart_pet_tag/services/ble_service.dart';
import 'package:smart_pet_tag/theme/app_theme.dart';

enum _ConnState { scanning, connected, failed }

class TagConnectionSheet extends StatefulWidget {
  final String tagId;
  final BleService bleService;

  const TagConnectionSheet({
    required this.tagId,
    required this.bleService,
    super.key,
  });

  /// Shows the connection sheet. Returns `true` if connected, `null` if cancelled.
  /// Skips the sheet entirely if already connected to the target tag.
  static Future<bool?> show({
    required BuildContext context,
    required String tagId,
    required BleService bleService,
  }) async {
    if (bleService.isConnected &&
        bleService.connectedDevice?.remoteId.str == tagId) {
      return true;
    }

    return showModalBottomSheet<bool>(
      context: context,
      isDismissible: true,
      enableDrag: true,
      backgroundColor: Colors.transparent,
      builder: (_) => TagConnectionSheet(tagId: tagId, bleService: bleService),
    );
  }

  @override
  State<TagConnectionSheet> createState() => _TagConnectionSheetState();
}

class _TagConnectionSheetState extends State<TagConnectionSheet>
    with SingleTickerProviderStateMixin {
  _ConnState _state = _ConnState.scanning;
  String _statusText = 'Looking for your tag…';
  late final AnimationController _pulseCtrl;
  late final Animation<double> _pulse;

  // Reserve room for the tallest content each slot can hold, regardless
  // of which state is active. Keeping these as constants (rather than
  // measuring) is fine — they're scoped to one widget and tuned for a
  // single bodyMedium line + a standard Material button.
  static const double _secondaryTextSlotHeight =
      UiConfig.paddingSmall + 20; // small gap + one line of bodyMedium
  static const double _actionSlotHeight = 48; // ElevatedButton default height

  @override
  void initState() {
    super.initState();
    _pulseCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1600),
    )..repeat(reverse: true);
    _pulse = Tween<double>(
      begin: 0.9,
      end: 1.1,
    ).animate(CurvedAnimation(parent: _pulseCtrl, curve: Curves.easeInOut));
    _connect();
  }

  @override
  void dispose() {
    _pulseCtrl.dispose();
    super.dispose();
  }

  Future<void> _connect() async {
    try {
      if (widget.bleService.isConnected) {
        final cd = widget.bleService.connectedDevice;
        if (cd?.remoteId.str == widget.tagId) {
          _onConnected();
          return;
        }
        await widget.bleService.disconnect();
      }

      if (!mounted) return;
      setState(() {
        _state = _ConnState.scanning;
        _statusText = 'Scanning for tag…';
      });

      final result = await widget.bleService.scanForTag(widget.tagId);
      if (result == null) {
        if (mounted) {
          setState(() {
            _state = _ConnState.failed;
            _statusText = 'Tag not found — make sure it\'s nearby';
          });
        }
        return;
      }

      if (mounted) setState(() => _statusText = 'Connecting…');

      final ok = await widget.bleService.connectToDevice(result.device);
      if (!ok) {
        if (mounted) {
          setState(() {
            _state = _ConnState.failed;
            _statusText = 'Connection failed';
          });
        }
        return;
      }

      _onConnected();
    } catch (e) {
      if (mounted) {
        setState(() {
          _state = _ConnState.failed;
          _statusText = 'Error: $e';
        });
      }
    }
  }

  void _onConnected() {
    if (!mounted) return;
    setState(() {
      _state = _ConnState.connected;
      _statusText = 'Connected';
    });
    Future.delayed(const Duration(milliseconds: 600), () {
      if (mounted) Navigator.pop(context, true);
    });
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(top: 80),
      decoration: const BoxDecoration(
        color: AppColors.card,
        borderRadius: BorderRadius.vertical(
          top: Radius.circular(UiConfig.radiusXLarge),
        ),
      ),
      padding: UiInsets.sheetBody,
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
                  borderRadius: BorderRadius.circular(UiConfig.radiusHandle),
                ),
              ),
            ),
            const SizedBox(height: UiConfig.paddingXLarge),
            ScaleTransition(
              scale: _state == _ConnState.scanning
                  ? _pulse
                  : const AlwaysStoppedAnimation(1.0),
              child: Container(
                width: 80,
                height: 80,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: _state == _ConnState.connected
                      ? AppColors.successLight
                      : _state == _ConnState.failed
                      ? AppColors.errorLight
                      : AppColors.primaryLight,
                ),
                child: Icon(
                  _state == _ConnState.connected
                      ? Icons.bluetooth_connected
                      : _state == _ConnState.failed
                      ? Icons.bluetooth_disabled
                      : Icons.bluetooth_searching,
                  size: 36,
                  color: _state == _ConnState.connected
                      ? AppColors.success
                      : _state == _ConnState.failed
                      ? AppColors.error
                      : AppColors.primary,
                ),
              ),
            ),
            const SizedBox(
              height: UiConfig.paddingLarge - UiConfig.paddingXSmall,
            ),
            Text(
              _statusText,
              style: AppTextStyles.bodyLarge.copyWith(
                fontWeight: FontWeight.w500,
              ),
              textAlign: TextAlign.center,
            ),
            // Fixed-height secondary-text slot. Reserved across all
            // states so the sheet doesn't resize between scanning/
            // connected/failed — only its content swaps.
            SizedBox(
              height: _secondaryTextSlotHeight,
              child: _state == _ConnState.scanning
                  ? const Padding(
                      padding: EdgeInsets.only(top: UiConfig.paddingSmall),
                      child: Text(
                        'Keep your phone near the tag',
                        style: AppTextStyles.bodyMedium,
                      ),
                    )
                  : const SizedBox.shrink(),
            ),
            const SizedBox(height: UiConfig.paddingLarge),
            // Fixed-height action slot, same idea — empty when there's
            // no button for the current state (e.g. the brief connected
            // moment before auto-dismiss).
            SizedBox(
              height: _actionSlotHeight,
              width: double.infinity,
              child: switch (_state) {
                _ConnState.failed => ElevatedButton(
                  onPressed: _connect,
                  child: const Text('Try Again'),
                ),
                _ConnState.scanning => TextButton(
                  onPressed: () => Navigator.pop(context),
                  child: const Text('Cancel'),
                ),
                _ConnState.connected => const SizedBox.shrink(),
              },
            ),
          ],
        ),
      ),
    );
  }
}
