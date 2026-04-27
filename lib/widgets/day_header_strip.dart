import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:smart_pet_tag/config/app_config.dart';
import 'package:smart_pet_tag/theme/app_theme.dart';

/// Compact strip for **which calendar day** is shown: prev/next stepping
/// and a single date label. Last sync stays on [PersistentSyncBar] below.
class DayHeaderStrip extends StatelessWidget {
  final DateTime selectedDate;
  final ValueChanged<DateTime> onDateChanged;

  /// When true, both stepper buttons are dimmed (used during loading).
  final bool enabled;

  const DayHeaderStrip({
    required this.selectedDate,
    required this.onDateChanged,
    this.enabled = true,
    super.key,
  });

  static final _minDate = DateTime(2020, 1, 1);

  bool get _atFirstDate {
    final d = DateTime(selectedDate.year, selectedDate.month, selectedDate.day);
    return !d.isAfter(
      DateTime(_minDate.year, _minDate.month, _minDate.day),
    );
  }

  bool get _isToday {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final cur = DateTime(
      selectedDate.year,
      selectedDate.month,
      selectedDate.day,
    );
    return cur.isAtSameMomentAs(today);
  }

  void _prev() {
    final prev = DateTime(
      selectedDate.year,
      selectedDate.month,
      selectedDate.day - 1,
    );
    if (prev.isBefore(_minDate)) return;
    onDateChanged(prev);
  }

  void _next() {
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
    final dateLabel = _isToday
        ? 'Today, ${DateFormat('MMM d').format(selectedDate)}'
        : DateFormat('EEE, MMM d').format(selectedDate);

    return Container(
      padding: const EdgeInsets.all(UiConfig.paddingXSmall),
      decoration: AppDecorations.card,
      child: Row(
        children: [
          _IconStep(
            icon: Icons.chevron_left,
            tooltip: 'Previous day',
            enabled: enabled && !_atFirstDate,
            onTap: _prev,
          ),
          Expanded(
            child: Text(
              dateLabel,
              textAlign: TextAlign.center,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppTextStyles.bodyMedium.copyWith(
                fontWeight: FontWeight.w600,
                color: AppColors.textPrimary,
              ),
            ),
          ),
          _IconStep(
            icon: Icons.chevron_right,
            tooltip: 'Next day',
            enabled: enabled && !_isToday,
            onTap: _next,
          ),
        ],
      ),
    );
  }
}

class _IconStep extends StatelessWidget {
  final IconData icon;
  final String tooltip;
  final bool enabled;
  final VoidCallback onTap;

  const _IconStep({
    required this.icon,
    required this.tooltip,
    required this.enabled,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return IconButton(
      tooltip: tooltip,
      onPressed: enabled ? onTap : null,
      padding: EdgeInsets.zero,
      visualDensity: VisualDensity.compact,
      constraints: const BoxConstraints(minWidth: 36, minHeight: 36),
      icon: Icon(
        icon,
        size: 20,
        color: enabled ? AppColors.textSecondary : AppColors.textMuted,
      ),
    );
  }
}
