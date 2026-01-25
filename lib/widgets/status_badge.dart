import 'package:flutter/material.dart';
import 'package:smart_pet_tag/core/theme/app_theme.dart';

/// Badge type for different status indicators.
enum StatusBadgeType { onTrack, syncNeeded, offline, connected }

/// A pill-shaped status badge widget.
///
/// Displays status information like "On Track" or "Sync needed"
/// with appropriate colors and icons.
class StatusBadge extends StatelessWidget {
  final StatusBadgeType type;
  final String? customText;

  const StatusBadge({required this.type, super.key, this.customText});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: _backgroundColor,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: _borderColor, width: 1),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(_icon, size: 14, color: _textColor),
          const SizedBox(width: 4),
          Text(
            customText ?? _defaultText,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w500,
              color: _textColor,
            ),
          ),
        ],
      ),
    );
  }

  Color get _backgroundColor {
    switch (type) {
      case StatusBadgeType.onTrack:
        return AppColors.successLight;
      case StatusBadgeType.syncNeeded:
        return AppColors.warningLight;
      case StatusBadgeType.offline:
        return Colors.grey.shade100;
      case StatusBadgeType.connected:
        return AppColors.successLight;
    }
  }

  Color get _borderColor {
    switch (type) {
      case StatusBadgeType.onTrack:
        return AppColors.successColor.withOpacity(0.3);
      case StatusBadgeType.syncNeeded:
        return AppColors.warningColor.withOpacity(0.3);
      case StatusBadgeType.offline:
        return Colors.grey.shade300;
      case StatusBadgeType.connected:
        return AppColors.successColor.withOpacity(0.3);
    }
  }

  Color get _textColor {
    switch (type) {
      case StatusBadgeType.onTrack:
        return AppColors.successColor;
      case StatusBadgeType.syncNeeded:
        return AppColors.warningColor;
      case StatusBadgeType.offline:
        return Colors.grey.shade600;
      case StatusBadgeType.connected:
        return AppColors.successColor;
    }
  }

  IconData get _icon {
    switch (type) {
      case StatusBadgeType.onTrack:
        return Icons.trending_up;
      case StatusBadgeType.syncNeeded:
        return Icons.bluetooth;
      case StatusBadgeType.offline:
        return Icons.cloud_off;
      case StatusBadgeType.connected:
        return Icons.check_circle;
    }
  }

  String get _defaultText {
    switch (type) {
      case StatusBadgeType.onTrack:
        return 'On Track';
      case StatusBadgeType.syncNeeded:
        return 'Sync needed';
      case StatusBadgeType.offline:
        return 'Offline';
      case StatusBadgeType.connected:
        return 'Connected';
    }
  }
}

/// Battery badge showing battery percentage.
class BatteryBadge extends StatelessWidget {
  final int? percentage;

  const BatteryBadge({super.key, this.percentage});

  @override
  Widget build(BuildContext context) {
    final pct = percentage ?? 0;
    final color = pct > 20 ? AppColors.successColor : AppColors.errorColor;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: color.withOpacity(0.1),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: color.withOpacity(0.3), width: 1),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            pct > 80
                ? Icons.battery_full
                : pct > 50
                ? Icons.battery_5_bar
                : pct > 20
                ? Icons.battery_3_bar
                : Icons.battery_alert,
            size: 16,
            color: color,
          ),
          const SizedBox(width: 4),
          Text(
            '$pct%',
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: color,
            ),
          ),
        ],
      ),
    );
  }
}
