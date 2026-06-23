import 'dart:io';
import 'package:flutter/material.dart';
import 'package:smart_pet_tag/config/app_config.dart';
import 'package:smart_pet_tag/theme/app_theme.dart';
import 'package:smart_pet_tag/models/pet_model.dart';
import 'package:smart_pet_tag/widgets/status_badge.dart';

/// A card widget displaying pet information in the pets list.
///
/// Shows pet photo, name, last sync time, and status badges.
class PetListCard extends StatelessWidget {
  final Pet pet;
  final DateTime? lastSyncTime;
  final bool needsSync;
  final bool isConnected;
  final VoidCallback onTap;

  const PetListCard({
    required this.pet,
    required this.onTap,
    super.key,
    this.lastSyncTime,
    this.needsSync = false,
    this.isConnected = false,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: UiInsets.cardCompact,
        decoration: AppDecorations.card,
        child: Row(
          children: [
            _buildPetPhoto(),
            const SizedBox(width: UiConfig.paddingMedium),

            // Pet info
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Text(pet.petName, style: AppTextStyles.appBarTitle),
                      const SizedBox(width: 6),
                      Container(
                        width: 9,
                        height: 9,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: isConnected
                              ? AppColors.success
                              : AppColors.warning,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: UiConfig.paddingXSmall),
                  Text(_formatLastSync(), style: AppTextStyles.bodyMedium),
                  const SizedBox(height: UiConfig.paddingSmall),
                  Wrap(
                    spacing: UiConfig.paddingSmall,
                    runSpacing: UiConfig.paddingXSmall,
                    children: [
                      const StatusBadge(type: StatusBadgeType.onTrack),
                      if (needsSync)
                        const StatusBadge(type: StatusBadgeType.syncNeeded),
                    ],
                  ),
                ],
              ),
            ),

            // Arrow icon
            const Icon(
              Icons.chevron_right,
              color: AppColors.textMuted,
              size: UiConfig.iconLarge,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildPetPhoto() {
    return Container(
      width: 80,
      height: 80,
      decoration: BoxDecoration(
        color: AppColors.primaryLight,
        borderRadius: BorderRadius.circular(UiConfig.radiusLarge),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(UiConfig.radiusLarge),
        child: pet.imagePath != null && File(pet.imagePath!).existsSync()
            ? Image.file(
                File(pet.imagePath!),
                fit: BoxFit.cover,
                width: 80,
                height: 80,
              )
            : Center(
                child: Text(
                  pet.petName.isNotEmpty ? pet.petName[0].toUpperCase() : '?',
                  style: AppTextStyles.metric.copyWith(
                    color: AppColors.primary,
                  ),
                ),
              ),
      ),
    );
  }

  String _formatLastSync() {
    if (lastSyncTime == null) {
      return 'Last synced: Never';
    }

    final now = DateTime.now();
    final diff = now.difference(lastSyncTime!);

    if (diff.inMinutes < 1) {
      return 'Last synced: Just now';
    } else if (diff.inMinutes < 60) {
      return 'Last synced: ${diff.inMinutes}m ago';
    } else if (diff.inHours < 24) {
      return 'Last synced: ${diff.inHours}h ago';
    } else if (diff.inDays == 1) {
      return 'Last synced: Yesterday';
    } else {
      return 'Last synced: ${diff.inDays} days ago';
    }
  }
}

/// Dashed button for adding a new pet tag.
class AddTagButton extends StatelessWidget {
  final VoidCallback onTap;
  final bool isScanning;

  const AddTagButton({required this.onTap, super.key, this.isScanning = false});

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: isScanning ? null : onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: UiConfig.paddingMedium),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(UiConfig.radiusLarge),
          border: Border.all(
            color: AppColors.textMuted.withValues(alpha: 0.5),
            width: 1.5,
            style: BorderStyle.solid,
          ),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            if (isScanning)
              const SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  valueColor: AlwaysStoppedAnimation(AppColors.textMuted),
                ),
              )
            else
              const Icon(
                Icons.add,
                color: AppColors.textMuted,
                size: UiConfig.iconMedium,
              ),
            const SizedBox(width: 8),
            Text(
              isScanning ? 'Scanning...' : 'Add another tag',
              style: AppTextStyles.bodyMedium.copyWith(
                color: AppColors.textMuted,
                fontWeight: FontWeight.w500,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Bottom CTA shown on the pets list when at least one registered tag is
/// running a firmware version older than the latest Firestore manifest.
/// Replaces [AddTagButton] in that condition; tapping routes to the OTA
/// flow for the stale tag.
class SoftwareUpdateButton extends StatelessWidget {
  final VoidCallback onTap;

  const SoftwareUpdateButton({required this.onTap, super.key});

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: UiConfig.paddingMedium),
        decoration: BoxDecoration(
          color: AppColors.primary,
          borderRadius: BorderRadius.circular(UiConfig.radiusLarge),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const Icon(
              Icons.system_update_alt_rounded,
              color: Colors.white,
              size: UiConfig.iconMedium,
            ),
            const SizedBox(width: 8),
            Text(
              'Software update',
              style: AppTextStyles.bodyMedium.copyWith(
                color: Colors.white,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
