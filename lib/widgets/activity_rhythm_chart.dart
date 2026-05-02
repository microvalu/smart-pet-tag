import 'package:flutter/material.dart';
import 'package:fl_chart/fl_chart.dart';
import 'package:smart_pet_tag/config/app_config.dart';
import 'package:smart_pet_tag/theme/app_theme.dart';
import 'package:smart_pet_tag/models/activity_hour.dart';

/// MLP chart metadata — Active / Rest / Motion index colors and labels.
/// [ActivityRhythmChart] shows **Motion index only**; [DailyGoalCard] still
/// uses Active vs Rest for the day summary.
enum ActivityFilter { active, rest, score }

typedef ActivityMeta = ({String label, IconData icon, Color color});

Map<ActivityFilter, ActivityMeta> getActivityMeta(String? petType) {
  return {
    ActivityFilter.active: (
      label: 'Active',
      icon: Icons.bolt,
      color: AppColors.activityActive,
    ),
    ActivityFilter.rest: (
      label: 'Rest',
      icon: Icons.nightlight_round,
      color: AppColors.activityRest,
    ),
    ActivityFilter.score: (
      label: 'Motion',
      icon: Icons.show_chart,
      color: AppColors.activityIndex,
    ),
  };
}

/// Per-hour **Motion index** (0–100) from the tag — single MLP view; no
/// Active/Rest mode switch on this chart (see `docs/mlp-spec.md`).
class ActivityRhythmChart extends StatelessWidget {
  final List<ActivityHour> hourlyData;
  final String? petType;
  final double height;
  final bool showLabels;

  const ActivityRhythmChart({
    required this.hourlyData,
    super.key,
    this.petType,
    this.height = 220,
    this.showLabels = true,
  });

  @override
  Widget build(BuildContext context) {
    if (hourlyData.isEmpty) return _buildEmptyState();

    final meta = getActivityMeta(petType)[ActivityFilter.score]!;

    return Container(
      decoration: AppDecorations.card,
      padding: UiInsets.rhythmHeader,
      child: SizedBox(height: height, child: _buildBarChart(meta.color)),
    );
  }

  Widget _buildBarChart(Color color) {
    const maxY = 100.0;
    const interval = 25.0;

    final groups = <BarChartGroupData>[];
    for (int h = 0; h < 24; h++) {
      groups.add(_barGroup(h, color));
    }

    return BarChart(
      BarChartData(
        alignment: BarChartAlignment.spaceAround,
        maxY: maxY,
        barGroups: groups,
        gridData: AppChart.horizontalGrid(interval: interval),
        borderData: FlBorderData(show: false),
        titlesData: FlTitlesData(
          leftTitles: AxisTitles(
            sideTitles: SideTitles(
              showTitles: true,
              reservedSize: 28,
              interval: interval,
              getTitlesWidget: (value, _) {
                if (value == 0 || value == maxY) return const SizedBox.shrink();
                return Text('${value.toInt()}', style: AppTextStyles.axisLabel);
              },
            ),
          ),
          rightTitles: const AxisTitles(
            sideTitles: SideTitles(showTitles: false),
          ),
          topTitles: const AxisTitles(
            sideTitles: SideTitles(showTitles: false),
          ),
          bottomTitles: showLabels
              ? AxisTitles(
                  sideTitles: SideTitles(
                    showTitles: true,
                    reservedSize: 22,
                    getTitlesWidget: (value, titleMeta) {
                      final h = value.toInt();
                      if (h % 3 != 0) return const SizedBox.shrink();
                      return SideTitleWidget(
                        axisSide: titleMeta.axisSide,
                        space: 4,
                        child: Text(
                          _formatHour(h),
                          style: AppTextStyles.axisLabel,
                        ),
                      );
                    },
                  ),
                )
              : const AxisTitles(sideTitles: SideTitles(showTitles: false)),
        ),
        barTouchData: BarTouchData(
          enabled: true,
          touchTooltipData: AppChart.tooltip(
            getItem: (group, groupIndex, rod, rodIndex) {
              final h = group.x;
              final data = _dataForHour(h);
              if (data == null) return null;
              final val = data.activityIndex.toDouble();
              return BarTooltipItem(
                '${_formatHourFull(h)}  Index ${val.round()}',
                AppTextStyles.tooltip,
              );
            },
          ),
        ),
      ),
    );
  }

  BarChartGroupData _barGroup(int hour, Color color) {
    final data = _dataForHour(hour);
    final val = data != null ? data.activityIndex.toDouble() : 0.0;

    return BarChartGroupData(
      x: hour,
      barRods: [
        BarChartRodData(
          toY: val,
          width: 7,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(3)),
          color: val > 0 ? color : Colors.transparent,
        ),
      ],
    );
  }

  ActivityHour? _dataForHour(int hour) {
    for (final a in hourlyData) {
      if (a.dateTime.hour == hour) return a;
    }
    return null;
  }

  static String _formatHour(int h) {
    if (h == 0) return '12a';
    if (h == 12) return '12p';
    if (h < 12) return '${h}a';
    return '${h - 12}p';
  }

  static String _formatHourFull(int h) {
    if (h == 0) return '12 AM';
    if (h == 12) return '12 PM';
    if (h < 12) return '$h AM';
    return '${h - 12} PM';
  }

  Widget _buildEmptyState() {
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: UiConfig.paddingMedium,
        vertical: UiConfig.paddingButtonVertical,
      ),
      decoration: AppDecorations.card,
      child: Row(
        children: [
          Icon(
            Icons.bar_chart_rounded,
            size: 22,
            color: AppColors.textMuted.withValues(alpha: 0.7),
          ),
          const SizedBox(width: UiConfig.paddingSmall + UiConfig.paddingMicro),
          const Expanded(
            child: Text(
              'No activity yet — sync your tag to populate this chart.',
              style: AppTextStyles.bodyMedium,
            ),
          ),
        ],
      ),
    );
  }
}
