import 'package:flutter/material.dart';
import 'package:fl_chart/fl_chart.dart';
import 'package:smart_pet_tag/theme/app_theme.dart';
import 'package:smart_pet_tag/models/activity_hour.dart';

/// Short hour label for chart x-axis to avoid overflow: "12a", "6a", "12p", "6p".
String _formatHourShort(int hour) {
  if (hour == 0) return '12a';
  if (hour == 12) return '12p';
  if (hour < 12) return '${hour}a';
  return '${hour - 12}p';
}

/// Pie chart with two slices: REST and ACTIVE.
///
/// Aligns with firmware v3 (MLP) two-state model. Inputs are wall-time
/// fractions in 0..1; see `docs/mlp-spec.md`.
class ActivityPieChart extends StatelessWidget {
  /// Rest fraction (0.0-1.0).
  final double rest;

  /// Active fraction (0.0-1.0).
  final double active;

  const ActivityPieChart({
    required this.rest,
    required this.active,
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    final total = rest + active;
    if (total == 0) {
      return Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              Icons.pie_chart_outline,
              size: 48,
              color: AppColors.textMuted.withValues(alpha: 0.5),
            ),
            const SizedBox(height: 12),
            const Text(
              'No activity data',
              style: TextStyle(color: AppColors.textMuted),
            ),
          ],
        ),
      );
    }

    return PieChart(
      PieChartData(
        sections: [
          PieChartSectionData(
            value: rest * 100,
            title: rest > 0.05 ? '${(rest * 100).toStringAsFixed(0)}%' : '',
            color: AppColors.activityRest,
            radius: 50,
            titleStyle: const TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.bold,
              color: Colors.white,
            ),
          ),
          PieChartSectionData(
            value: active * 100,
            title: active > 0.05 ? '${(active * 100).toStringAsFixed(0)}%' : '',
            color: AppColors.activityActive,
            radius: 50,
            titleStyle: const TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.bold,
              color: Colors.white,
            ),
          ),
        ],
        sectionsSpace: 2,
        centerSpaceRadius: 50,
        centerSpaceColor: AppColors.card,
      ),
    );
  }
}

/// Two-row legend: Rest, Active.
class ActivityLegend extends StatelessWidget {
  final double rest;
  final double active;

  const ActivityLegend({required this.rest, required this.active, super.key});

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        _buildLegendItem('Rest', rest, AppColors.activityRest),
        _buildLegendItem('Active', active, AppColors.activityActive),
      ],
    );
  }

  Widget _buildLegendItem(String label, double value, Color color) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        children: [
          Container(
            width: 14,
            height: 14,
            decoration: BoxDecoration(color: color, shape: BoxShape.circle),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              label,
              style: const TextStyle(
                color: AppColors.textPrimary,
                fontSize: 14,
              ),
            ),
          ),
          Text(
            '${(value * 100).toStringAsFixed(1)}%',
            style: const TextStyle(
              color: AppColors.textSecondary,
              fontSize: 14,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}

/// Per-hour bar chart of the activity index (0..100).
class HourlyBarChart extends StatelessWidget {
  final List<ActivityHour> activities;

  const HourlyBarChart({required this.activities, super.key});

  @override
  Widget build(BuildContext context) {
    if (activities.isEmpty) {
      return Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              Icons.bar_chart,
              size: 40,
              color: AppColors.textMuted.withValues(alpha: 0.5),
            ),
            const SizedBox(height: 8),
            const Text(
              'No activity data available',
              style: TextStyle(color: AppColors.textMuted),
            ),
          ],
        ),
      );
    }

    return BarChart(
      BarChartData(
        alignment: BarChartAlignment.spaceAround,
        maxY: 100,
        barTouchData: BarTouchData(
          enabled: true,
          touchTooltipData: AppChart.tooltip(
            getItem: (group, groupIndex, rod, rodIndex) {
              return BarTooltipItem(
                'Index ${rod.toY.round()}',
                AppTextStyles.tooltip,
              );
            },
          ),
        ),
        titlesData: FlTitlesData(
          show: true,
          rightTitles: const AxisTitles(
            sideTitles: SideTitles(showTitles: false),
          ),
          topTitles: const AxisTitles(
            sideTitles: SideTitles(showTitles: false),
          ),
          bottomTitles: AxisTitles(
            sideTitles: SideTitles(
              showTitles: true,
              reservedSize: 28,
              interval: 4,
              getTitlesWidget: (value, meta) {
                final index = value.toInt();
                if (index >= activities.length) return const SizedBox.shrink();
                final hour = activities[index].dateTime.hour;
                final text = _formatHourShort(hour);
                return SideTitleWidget(
                  axisSide: meta.axisSide,
                  space: 6,
                  child: SizedBox(
                    width: 32,
                    child: Center(
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          text,
                          style: const TextStyle(
                            color: AppColors.textMuted,
                            fontSize: 10,
                          ),
                          textAlign: TextAlign.center,
                        ),
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
          leftTitles: AxisTitles(
            sideTitles: SideTitles(
              showTitles: true,
              reservedSize: 32,
              interval: 25,
              getTitlesWidget: (value, meta) {
                return Text(
                  '${value.toInt()}',
                  style: const TextStyle(
                    color: AppColors.textMuted,
                    fontSize: 10,
                  ),
                );
              },
            ),
          ),
        ),
        gridData: AppChart.horizontalGrid(interval: 25),
        borderData: FlBorderData(show: false),
        barGroups: _buildBarGroups(),
      ),
    );
  }

  List<BarChartGroupData> _buildBarGroups() {
    return List.generate(activities.length, (index) {
      final activity = activities[index];
      return BarChartGroupData(
        x: index,
        barRods: [
          BarChartRodData(
            toY: activity.activityIndex.toDouble(),
            color: AppColors.activityIndex,
            width: 8,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(4)),
          ),
        ],
      );
    });
  }
}

/// Summary card with two stat items: Rest, Active.
class ActivitySummaryCard extends StatelessWidget {
  final String title;
  final double rest;
  final double active;
  final int? activityIndex;

  const ActivitySummaryCard({
    required this.title,
    required this.rest,
    required this.active,
    this.activityIndex,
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
          Text(
            title,
            style: const TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.bold,
              color: AppColors.textPrimary,
            ),
          ),
          const SizedBox(height: 20),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceAround,
            children: [
              _buildStatItem(
                'Rest',
                rest,
                AppColors.activityRest,
                Icons.nightlight_round,
              ),
              _buildStatItem(
                'Active',
                active,
                AppColors.activityActive,
                Icons.bolt,
              ),
              if (activityIndex != null)
                _buildStatItem(
                  'Index',
                  activityIndex!.toDouble(),
                  AppColors.activityIndex,
                  Icons.show_chart,
                  isIndex: true,
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildStatItem(
    String label,
    double value,
    Color color,
    IconData icon, {
    bool isIndex = false,
  }) {
    return Column(
      children: [
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: color.withValues(alpha: 0.1),
            shape: BoxShape.circle,
          ),
          child: Icon(icon, color: color, size: 24),
        ),
        const SizedBox(height: 8),
        Text(
          isIndex ? '${value.toInt()}' : '${(value * 100).toStringAsFixed(0)}%',
          style: TextStyle(
            fontSize: 16,
            fontWeight: FontWeight.bold,
            color: color,
          ),
        ),
        Text(
          label,
          style: const TextStyle(fontSize: 12, color: AppColors.textSecondary),
        ),
      ],
    );
  }
}
