import 'package:flutter/material.dart';
import 'package:smart_pet_tag/theme/app_theme.dart';
import 'package:smart_pet_tag/widgets/activity_rhythm_chart.dart';

/// Daily goal card — MLP edition.
///
/// Displays the canonical day-level activity index (0..100) and the two
/// underlying buckets: minutes ACTIVE and minutes REST. There is intentionally
/// no "goal", "step", "walk" or "run" surface here; see `docs/mlp-spec.md`.
class DailyGoalCard extends StatelessWidget {
  final int activityIndex;
  final int activeMinutes;
  final int restMinutes;
  final String? petType;

  const DailyGoalCard({
    required this.activityIndex,
    required this.activeMinutes,
    required this.restMinutes,
    this.petType,
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    final meta = getActivityMeta(petType);
    final activeM = meta[ActivityFilter.active]!;
    final restM = meta[ActivityFilter.rest]!;

    return Container(
      padding: const EdgeInsets.all(20),
      decoration: AppDecorations.card,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Activity Index',
                    style: TextStyle(
                      fontSize: 14,
                      color: AppColors.textSecondary,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    '$activityIndex',
                    style: const TextStyle(
                      fontSize: 48,
                      fontWeight: FontWeight.bold,
                      color: AppColors.textPrimary,
                    ),
                  ),
                  const Text(
                    'out of 100',
                    style: TextStyle(
                      fontSize: 12,
                      color: AppColors.textMuted,
                    ),
                  ),
                ],
              ),
              Container(
                width: 56,
                height: 56,
                decoration: BoxDecoration(
                  color: AppColors.activityIndex.withValues(alpha: 0.1),
                  shape: BoxShape.circle,
                  border: Border.all(color: AppColors.activityIndex, width: 2),
                ),
                child: const Icon(
                  Icons.show_chart,
                  color: AppColors.activityIndex,
                  size: 28,
                ),
              ),
            ],
          ),

          const SizedBox(height: 20),
          const Divider(color: AppColors.divider),
          const SizedBox(height: 16),

          Row(
            mainAxisAlignment: MainAxisAlignment.spaceAround,
            children: [
              _ActivityItem(
                icon: activeM.icon,
                iconColor: activeM.color,
                label: activeM.label,
                value: _formatMinutes(activeMinutes),
              ),
              _ActivityItem(
                icon: restM.icon,
                iconColor: restM.color,
                label: restM.label,
                value: _formatMinutes(restMinutes),
              ),
            ],
          ),
        ],
      ),
    );
  }

  static String _formatMinutes(int minutes) {
    if (minutes < 60) return '${minutes}m';
    final h = minutes ~/ 60;
    final m = minutes % 60;
    if (m == 0) return '${h}h';
    return '${h}h ${m}m';
  }
}

class _ActivityItem extends StatelessWidget {
  final IconData icon;
  final Color iconColor;
  final String label;
  final String value;

  const _ActivityItem({
    required this.icon,
    required this.iconColor,
    required this.label,
    required this.value,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Container(
          width: 44,
          height: 44,
          decoration: BoxDecoration(
            color: iconColor.withValues(alpha: 0.1),
            shape: BoxShape.circle,
          ),
          child: Icon(icon, color: iconColor, size: 22),
        ),
        const SizedBox(height: 6),
        Text(
          label,
          style: const TextStyle(fontSize: 11, color: AppColors.textSecondary),
        ),
        const SizedBox(height: 2),
        Text(
          value,
          style: const TextStyle(
            fontSize: 15,
            fontWeight: FontWeight.bold,
            color: AppColors.textPrimary,
          ),
        ),
      ],
    );
  }
}
