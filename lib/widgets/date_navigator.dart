import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:smart_pet_tag/config/app_config.dart';
import 'package:smart_pet_tag/theme/app_theme.dart';

/// Date navigation bar with previous/next day buttons.
///
/// Calls [onDateChanged] when the user selects a different date.
/// Disables previous when at [minDate], next when at today.
class DateNavigator extends StatelessWidget {
  final DateTime selectedDate;
  final ValueChanged<DateTime> onDateChanged;

  /// When true, both buttons are disabled (e.g. during loading).
  final bool enabled;

  const DateNavigator({
    required this.selectedDate,
    required this.onDateChanged,
    this.enabled = true,
    super.key,
  });

  static final _minDate = DateTime(2020, 1, 1);

  bool get _isAtFirstDate {
    final d = DateTime(selectedDate.year, selectedDate.month, selectedDate.day);
    return d.isBefore(
      DateTime(_minDate.year, _minDate.month, _minDate.day + 1),
    );
  }

  bool get _isTodaySelected {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final current = DateTime(
      selectedDate.year,
      selectedDate.month,
      selectedDate.day,
    );
    return current.isAtSameMomentAs(today);
  }

  void _goToPreviousDay() {
    final prev = DateTime(
      selectedDate.year,
      selectedDate.month,
      selectedDate.day - 1,
    );
    if (prev.isBefore(_minDate)) return;
    onDateChanged(prev);
  }

  void _goToNextDay() {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final next = DateTime(
      selectedDate.year,
      selectedDate.month,
      selectedDate.day + 1,
    );
    if (next.isAfter(today)) return;
    onDateChanged(next);
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: UiConfig.paddingCompact,
        vertical: UiConfig.paddingSmall + UiConfig.paddingMicro,
      ),
      decoration: BoxDecoration(
        color: AppColors.card,
        borderRadius: BorderRadius.circular(UiConfig.radiusXLarge),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: UiShadow.cardAlpha),
            blurRadius: UiShadow.cardBlurRadius,
            offset: UiShadow.cardOffset,
          ),
        ],
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          IconButton(
            icon: Icon(
              Icons.chevron_left,
              color: (!enabled || _isAtFirstDate)
                  ? AppColors.textMuted
                  : AppColors.primary,
            ),
            onPressed: (!enabled || _isAtFirstDate) ? null : _goToPreviousDay,
            tooltip: 'Previous day',
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints(minWidth: 40, minHeight: 40),
          ),
          Expanded(
            child: Text(
              _isTodaySelected
                  ? 'Today, ${DateFormat('MMM d').format(selectedDate)}'
                  : DateFormat('EEE, MMM d').format(selectedDate),
              textAlign: TextAlign.center,
              style: AppTextStyles.bodyMedium.copyWith(
                fontWeight: FontWeight.w600,
                color: AppColors.textPrimary,
              ),
            ),
          ),
          IconButton(
            icon: Icon(
              Icons.chevron_right,
              color: (!enabled || _isTodaySelected)
                  ? AppColors.textMuted
                  : AppColors.primary,
            ),
            onPressed: (!enabled || _isTodaySelected) ? null : _goToNextDay,
            tooltip: 'Next day',
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints(minWidth: 40, minHeight: 40),
          ),
        ],
      ),
    );
  }
}
