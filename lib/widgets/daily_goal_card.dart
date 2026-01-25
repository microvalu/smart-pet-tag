import 'package:flutter/material.dart';
import 'package:smart_pet_tag/core/theme/app_theme.dart';

/// Card showing daily activity goal and breakdown.
///
/// Displays overall goal percentage and time spent in each activity category.
class DailyGoalCard extends StatelessWidget {
  final int goalPercentage;
  final int restMinutes;
  final int potteringMinutes;
  final int playMinutes;

  const DailyGoalCard({
    required this.goalPercentage,
    required this.restMinutes,
    required this.potteringMinutes,
    required this.playMinutes,
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: AppDecorations.card,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Daily Goal header with pulse icon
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
              // Activity pulse icon
              Container(
                width: 56,
                height: 56,
                decoration: BoxDecoration(
                  color: AppColors.ringColor.withOpacity(0.1),
                  shape: BoxShape.circle,
                  border: Border.all(color: AppColors.ringColor, width: 2),
                ),
                child: const Icon(
                  Icons.show_chart,
                  color: AppColors.ringColor,
                  size: 28,
                ),
              ),
            ],
          ),

          const SizedBox(height: 20),
          const Divider(color: AppColors.divider),
          const SizedBox(height: 16),

          // Activity breakdown
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceAround,
            children: [
              _ActivityItem(
                icon: Icons.nightlight_round,
                iconColor: AppColors.restColor,
                label: 'Rest',
                value: '${restMinutes}m',
              ),
              _ActivityItem(
                icon: Icons.pets,
                iconColor: AppColors.potteringColor,
                label: 'Pottering',
                value: '${potteringMinutes}m',
              ),
              _ActivityItem(
                icon: Icons.bolt,
                iconColor: AppColors.playColor,
                label: 'Play',
                value: '${playMinutes}m',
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
          width: 48,
          height: 48,
          decoration: BoxDecoration(
            color: iconColor.withOpacity(0.1),
            shape: BoxShape.circle,
          ),
          child: Icon(icon, color: iconColor, size: 24),
        ),
        const SizedBox(height: 8),
        Text(
          label,
          style: const TextStyle(fontSize: 12, color: AppColors.textSecondary),
        ),
        const SizedBox(height: 2),
        Text(
          value,
          style: const TextStyle(
            fontSize: 16,
            fontWeight: FontWeight.bold,
            color: AppColors.textPrimary,
          ),
        ),
      ],
    );
  }
}
