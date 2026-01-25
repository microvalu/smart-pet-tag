import 'dart:io';
import 'package:flutter/material.dart';
import 'package:smart_pet_tag/core/theme/app_theme.dart';

/// A circular profile photo with a colored ring border.
///
/// Used in the pet detail screen to display the pet's photo
/// with an accent ring around it.
class ProfilePhotoRing extends StatelessWidget {
  final String? imagePath;
  final String fallbackText;
  final double size;
  final Color ringColor;
  final double ringWidth;
  final VoidCallback? onEditTap;
  final int? batteryPercentage;

  const ProfilePhotoRing({
    required this.fallbackText,
    super.key,
    this.imagePath,
    this.size = 140,
    this.ringColor = AppColors.ringColor,
    this.ringWidth = 4,
    this.onEditTap,
    this.batteryPercentage,
  });

  @override
  Widget build(BuildContext context) {
    return Stack(
      clipBehavior: Clip.none,
      children: [
        // Ring border
        Container(
          width: size + ringWidth * 2,
          height: size + ringWidth * 2,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            border: Border.all(color: ringColor, width: ringWidth),
          ),
          child: Padding(
            padding: EdgeInsets.all(ringWidth),
            child: ClipOval(child: _buildImage()),
          ),
        ),

        // Edit button (bottom right)
        if (onEditTap != null)
          Positioned(
            right: 0,
            bottom: 0,
            child: GestureDetector(
              onTap: onEditTap,
              child: Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(
                  color: AppColors.primaryColor,
                  shape: BoxShape.circle,
                  border: Border.all(color: Colors.white, width: 2),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withOpacity(0.1),
                      blurRadius: 4,
                      offset: const Offset(0, 2),
                    ),
                  ],
                ),
                child: const Icon(Icons.edit, color: Colors.white, size: 18),
              ),
            ),
          ),

        // Battery indicator (top right)
        if (batteryPercentage != null)
          Positioned(
            right: -8,
            top: 8,
            child: _BatteryIndicator(percentage: batteryPercentage!),
          ),
      ],
    );
  }

  Widget _buildImage() {
    if (imagePath != null && File(imagePath!).existsSync()) {
      return Image.file(
        File(imagePath!),
        fit: BoxFit.cover,
        width: size,
        height: size,
      );
    }

    return Container(
      width: size,
      height: size,
      color: AppColors.primaryLight,
      child: Center(
        child: Text(
          fallbackText.isNotEmpty ? fallbackText[0].toUpperCase() : '?',
          style: TextStyle(
            fontSize: size * 0.4,
            fontWeight: FontWeight.bold,
            color: AppColors.primaryColor,
          ),
        ),
      ),
    );
  }
}

class _BatteryIndicator extends StatelessWidget {
  final int percentage;

  const _BatteryIndicator({required this.percentage});

  @override
  Widget build(BuildContext context) {
    final color = percentage > 20
        ? AppColors.successColor
        : AppColors.errorColor;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.1),
            blurRadius: 4,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            percentage > 80
                ? Icons.battery_full
                : percentage > 50
                ? Icons.battery_5_bar
                : percentage > 20
                ? Icons.battery_3_bar
                : Icons.battery_alert,
            size: 14,
            color: color,
          ),
          const SizedBox(width: 2),
          Text(
            '$percentage%',
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w600,
              color: color,
            ),
          ),
        ],
      ),
    );
  }
}
