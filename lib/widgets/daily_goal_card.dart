import 'package:flutter/material.dart';
import 'package:smart_pet_tag/theme/app_theme.dart';
import 'package:smart_pet_tag/widgets/activity_rhythm_chart.dart';

class DailyGoalCard extends StatelessWidget {
  final int goalPercentage;
  final int sleepMinutes;
  final int walkMinutes;
  final int runMinutes;
  final int? totalSteps;
  final String? petType;

  const DailyGoalCard({
    required this.goalPercentage,
    required this.sleepMinutes,
    required this.walkMinutes,
    required this.runMinutes,
    this.totalSteps,
    this.petType,
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    final meta = getActivityMeta(petType);
    final sleepM = meta[ActivityFilter.sleep]!;
    final walkM = meta[ActivityFilter.walk]!;
    final runM = meta[ActivityFilter.run]!;
    final stepsM = meta[ActivityFilter.steps]!;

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
                    'Daily Goal',
                    style: TextStyle(
                      fontSize: 14,
                      color: AppColors.textSecondary,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    '$goalPercentage%',
                    style: const TextStyle(
                      fontSize: 48,
                      fontWeight: FontWeight.bold,
                      color: AppColors.textPrimary,
                    ),
                  ),
                ],
              ),
              Container(
                width: 56,
                height: 56,
                decoration: BoxDecoration(
                  color: AppColors.ring.withValues(alpha: 0.1),
                  shape: BoxShape.circle,
                  border: Border.all(color: AppColors.ring, width: 2),
                ),
                child: const Icon(
                  Icons.show_chart,
                  color: AppColors.ring,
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
                icon: stepsM.icon,
                iconColor: stepsM.color,
                label: stepsM.label,
                value: totalSteps != null
                    ? (totalSteps! >= 1000
                          ? '${(totalSteps! / 1000).toStringAsFixed(1)}k'
                          : '$totalSteps')
                    : '—',
              ),
              _ActivityItem(
                icon: walkM.icon,
                iconColor: walkM.color,
                label: walkM.label,
                value: '${walkMinutes}m',
              ),
              _ActivityItem(
                icon: runM.icon,
                iconColor: runM.color,
                label: runM.label,
                value: '${runMinutes}m',
              ),
              _ActivityItem(
                icon: sleepM.icon,
                iconColor: sleepM.color,
                label: sleepM.label,
                value: '${sleepMinutes}m',
              ),
            ],
          ),
        ],
      ),
    );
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
