import 'dart:io';
import 'package:flutter/material.dart';
import 'package:smart_pet_tag/core/theme/app_theme.dart';
import 'package:smart_pet_tag/models/pet_model.dart';
import 'package:smart_pet_tag/widgets/status_badge.dart';

/// A card widget displaying pet information in the pets list.
///
/// Shows pet photo, name, last sync time, and status badges.
class PetListCard extends StatelessWidget {
  final Pet pet;
  final DateTime? lastSyncTime;
  final bool needsSync;
  final VoidCallback onTap;

  const PetListCard({
    required this.pet,
    required this.onTap,
    super.key,
    this.lastSyncTime,
    this.needsSync = false,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: AppDecorations.card,
        child: Row(
          children: [
            // Pet photo with green dot indicator
            Stack(
              children: [
                _buildPetPhoto(),
                Positioned(
                  right: 0,
                  bottom: 0,
                  child: Container(
                    width: 16,
                    height: 16,
                    decoration: BoxDecoration(
                      color: needsSync
                          ? AppColors.warningColor
                          : AppColors.successColor,
                      shape: BoxShape.circle,
                      border: Border.all(color: Colors.white, width: 2),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(width: 16),

            // Pet info
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    pet.petName,
                    style: const TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w600,
                      color: AppColors.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    _formatLastSync(),
                    style: const TextStyle(
                      fontSize: 13,
                      color: AppColors.textSecondary,
                    ),
                  ),
                  const SizedBox(height: 8),
                  // Status badges
                  Wrap(
                    spacing: 8,
                    runSpacing: 4,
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
              size: 24,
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
        borderRadius: BorderRadius.circular(16),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(16),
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
                  style: const TextStyle(
                    fontSize: 32,
                    fontWeight: FontWeight.bold,
                    color: AppColors.primaryColor,
                  ),
                ),
              ),
      ),
    );
  }

  String _formatLastSync() {
    if (lastSyncTime == null) {
      return 'Never synced';
    }

    final now = DateTime.now();
    final diff = now.difference(lastSyncTime!);

    if (diff.inMinutes < 1) {
      return 'Updated just now';
    } else if (diff.inMinutes < 60) {
      return 'Updated ${diff.inMinutes}m ago';
    } else if (diff.inHours < 24) {
      return 'Updated ${diff.inHours}h ago';
    } else if (diff.inDays == 1) {
      return 'Synced yesterday';
    } else {
      return 'Synced ${diff.inDays} days ago';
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
        padding: const EdgeInsets.symmetric(vertical: 16),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: AppColors.textMuted.withOpacity(0.5),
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
              const Icon(Icons.add, color: AppColors.textMuted, size: 20),
            const SizedBox(width: 8),
            Text(
              isScanning ? 'Scanning...' : 'Add another tag',
              style: const TextStyle(
                fontSize: 15,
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
