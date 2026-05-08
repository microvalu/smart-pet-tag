import 'package:flutter/material.dart';
import 'package:flutter_blue_plus/flutter_blue_plus.dart';
import 'package:smart_pet_tag/config/app_config.dart';
import 'package:smart_pet_tag/models/pet_model.dart';
import 'package:smart_pet_tag/theme/app_theme.dart';

/// Bottom sheet card showing BLE scan results for pet tags.
class ScanCard extends StatelessWidget {
  final bool isScanning;
  final List<ScanResult> scanResults;
  final List<Pet> pets;
  final VoidCallback onStopScan;
  final void Function(BluetoothDevice) onRegisterNewPet;
  final String Function(ScanResult) getDeviceName;

  /// Wall-clock start of the current scan session. Within
  /// [BleConfig.scanEmptyStateGrace] of this timestamp the header reads
  /// "Searching…" instead of "No tags found", so the card doesn't flash a
  /// misleading empty-state in the moment between scan-end and a successful
  /// connect. Null disables the grace (e.g. external callers that didn't
  /// kick off the session).
  final DateTime? scanSessionStart;

  const ScanCard({
    required this.isScanning,
    required this.scanResults,
    required this.pets,
    required this.onStopScan,
    required this.onRegisterNewPet,
    required this.getDeviceName,
    this.scanSessionStart,
    super.key,
  });

  String _headerTitle() {
    if (scanResults.isNotEmpty) {
      final n = scanResults.length;
      return '$n tag${n > 1 ? 's' : ''} found';
    }
    if (isScanning) return 'Scanning for tags...';
    final start = scanSessionStart;
    if (start != null &&
        DateTime.now().difference(start) < BleConfig.scanEmptyStateGrace) {
      return 'Searching…';
    }
    return 'No tags found';
  }

  bool _isWithinGrace() {
    final start = scanSessionStart;
    return start != null &&
        DateTime.now().difference(start) < BleConfig.scanEmptyStateGrace;
  }

  @override
  Widget build(BuildContext context) {
    const cardHeight = 280.0;

    return AnimatedPositioned(
      duration: const Duration(milliseconds: 300),
      curve: Curves.easeOutCubic,
      bottom:
          (isScanning || scanResults.isNotEmpty || _isWithinGrace())
              ? 0
              : -cardHeight,
      left: 0,
      right: 0,
      height: cardHeight,
      child: Container(
        margin: const EdgeInsets.fromLTRB(
          UiConfig.paddingMedium,
          0,
          UiConfig.paddingMedium,
          UiConfig.paddingMedium,
        ),
        decoration: BoxDecoration(
          color: AppColors.card,
          borderRadius: BorderRadius.circular(UiConfig.radiusXLarge),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.15),
              blurRadius: 20,
              offset: const Offset(0, -4),
            ),
          ],
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              padding: const EdgeInsets.symmetric(
                horizontal: UiConfig.paddingLarge,
                vertical: UiConfig.paddingMedium,
              ),
              child: Row(
                children: [
                  SizedBox(
                    width: UiConfig.iconMedium,
                    height: UiConfig.iconMedium,
                    child: isScanning
                        ? const CircularProgressIndicator(
                            strokeWidth: 2,
                            color: AppColors.primary,
                          )
                        : const Icon(
                            Icons.bluetooth_searching,
                            color: AppColors.primary,
                            size: 20,
                          ),
                  ),
                  const SizedBox(width: UiConfig.paddingMedium),
                  Expanded(
                    child: Text(_headerTitle(), style: AppTextStyles.heading3),
                  ),
                ],
              ),
            ),
            const Divider(height: 1),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.only(top: 12),
                child: scanResults.isEmpty
                    ? _buildEmptyScanState()
                    : _buildScanResultsList(),
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(UiConfig.paddingLarge),
              child: SizedBox(
                width: double.infinity,
                child: OutlinedButton(
                  onPressed: onStopScan,
                  style: OutlinedButton.styleFrom(
                    foregroundColor: AppColors.textSecondary,
                    side: const BorderSide(color: AppColors.divider),
                    padding: const EdgeInsets.symmetric(
                      vertical: UiConfig.paddingButtonVertical,
                    ),
                  ),
                  child: const Text('Cancel'),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildEmptyScanState() {
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(
            Icons.bluetooth_searching,
            size: 40,
            color: AppColors.textMuted.withValues(alpha: 0.5),
          ),
          const SizedBox(height: UiConfig.paddingSmall),
          const Text(
            'Looking for nearby tags...',
            style: AppTextStyles.bodyMedium,
          ),
        ],
      ),
    );
  }

  Widget _buildScanResultsList() {
    return ListView.builder(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.symmetric(horizontal: UiConfig.paddingLarge),
      itemCount: scanResults.length,
      itemBuilder: (context, index) => _ScanResultCard(
        result: scanResults[index],
        isRegistered: pets.any(
          (p) => p.tagId == scanResults[index].device.remoteId.str,
        ),
        deviceName: getDeviceName(scanResults[index]),
        onTap: () => onRegisterNewPet(scanResults[index].device),
      ),
    );
  }
}

class _ScanResultCard extends StatelessWidget {
  final ScanResult result;
  final bool isRegistered;
  final String deviceName;
  final VoidCallback onTap;

  const _ScanResultCard({
    required this.result,
    required this.isRegistered,
    required this.deviceName,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final hasBoundedHeight = constraints.maxHeight.isFinite;
          return Container(
            width: 120,
            height: hasBoundedHeight ? constraints.maxHeight : null,
            margin: const EdgeInsets.only(right: UiConfig.paddingMedium),
            padding: const EdgeInsets.symmetric(
              horizontal: UiConfig.paddingSmall,
              vertical: UiConfig.paddingSmall,
            ),
            decoration: BoxDecoration(
              color: isRegistered ? AppColors.successLight : AppColors.surface,
              borderRadius: BorderRadius.circular(UiConfig.radiusLarge),
              border: Border.all(
                color: isRegistered
                    ? AppColors.success.withValues(alpha: 0.3)
                    : AppColors.divider,
              ),
            ),
            child: Column(
              mainAxisSize: hasBoundedHeight
                  ? MainAxisSize.max
                  : MainAxisSize.min,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(
                  isRegistered ? Icons.check_circle : Icons.pets,
                  color: isRegistered ? AppColors.success : AppColors.primary,
                  size: UiConfig.iconLarge,
                ),
                const SizedBox(height: 6),
                Flexible(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Text(
                        deviceName.length > 8
                            ? '${deviceName.substring(0, 8)}...'
                            : deviceName,
                        style: AppTextStyles.chipLabel.copyWith(
                          color: isRegistered
                              ? AppColors.success
                              : AppColors.textPrimary,
                        ),
                        textAlign: TextAlign.center,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                      if (isRegistered) ...[
                        const SizedBox(height: 2),
                        Text(
                          'Registered',
                          style: AppTextStyles.axisLabel.copyWith(
                            color: AppColors.success,
                            fontWeight: FontWeight.w500,
                          ),
                          overflow: TextOverflow.ellipsis,
                          maxLines: 1,
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}
