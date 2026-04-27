import 'package:flutter/material.dart';
import 'package:smart_pet_tag/config/app_config.dart';
import 'package:smart_pet_tag/theme/app_theme.dart';
import 'package:smart_pet_tag/widgets/activity_rhythm_chart.dart';

/// Slim two-pill row showing the day's **Active** and **Rest** wall-time
/// totals. The hero score (Motion Index) is rendered in the avatar ring
/// above; this widget only surfaces the supporting MLP buckets.
///
/// There is intentionally no "goal", "step", "walk" or "run" surface here;
/// see `docs/mlp-spec.md`.
class DailyGoalCard extends StatelessWidget {
  final int activeMinutes;
  final int restMinutes;
  final String? petType;

  const DailyGoalCard({
    required this.activeMinutes,
    required this.restMinutes,
    this.petType,
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    final meta = getActivityMeta(petType);
    final active = meta[ActivityFilter.active]!;
    final rest = meta[ActivityFilter.rest]!;

    return Row(
      children: [
        Expanded(
          child: _StatPill(
            icon: active.icon,
            color: active.color,
            label: active.label,
            value: _formatMinutes(activeMinutes),
          ),
        ),
        const SizedBox(width: UiConfig.paddingCompact),
        Expanded(
          child: _StatPill(
            icon: rest.icon,
            color: rest.color,
            label: rest.label,
            value: _formatMinutes(restMinutes),
          ),
        ),
      ],
    );
  }

  static String _formatMinutes(int minutes) {
    if (minutes <= 0) return '0m';
    if (minutes < 60) return '${minutes}m';
    final h = minutes ~/ 60;
    final m = minutes % 60;
    if (m == 0) return '${h}h';
    return '${h}h ${m}m';
  }
}

class _StatPill extends StatelessWidget {
  final IconData icon;
  final Color color;
  final String label;
  final String value;

  const _StatPill({
    required this.icon,
    required this.color,
    required this.label,
    required this.value,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: UiConfig.paddingMedium,
        vertical: UiConfig.paddingCompact,
      ),
      decoration: AppDecorations.card,
      child: Row(
        children: [
          Container(
            width: 36,
            height: 36,
            decoration: AppDecorations.iconCircle(color: color),
            child: Icon(icon, color: color, size: UiConfig.iconMedium),
          ),
          const SizedBox(width: UiConfig.paddingSmall + UiConfig.paddingMicro),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  label,
                  style: AppTextStyles.activityLabel,
                ),
                const SizedBox(height: 1),
                Text(
                  value,
                  style: AppTextStyles.bodyLarge.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
