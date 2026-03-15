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

/// Pie chart with 2 categories: Sleep (sleep+rest), Active (walk+run).
///
/// Aligns with firmware v2.2 3-category model; rest collapses into Sleep for display.
class ActivityPieChart extends StatelessWidget {
  /// Sleep + rest combined (0.0-1.0).
  final double sleep;

  /// Walk + run combined (0.0-1.0).
  final double active;

  const ActivityPieChart({
    required this.sleep,
    required this.active,
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    final total = sleep + active;
    if (total == 0) {
      return Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              Icons.pie_chart_outline,
              size: 48,
              color: AppColors.textMuted.withOpacity(0.5),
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
            value: sleep * 100,
            title: sleep > 0.05 ? '${(sleep * 100).toStringAsFixed(0)}%' : '',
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
            color: AppColors.activityPlay,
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

/// Legend for 2 categories: Sleep, Active.
class ActivityLegend extends StatelessWidget {
  final double sleep;
  final double active;

  const ActivityLegend({required this.sleep, required this.active, super.key});

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        _buildLegendItem('Sleep', sleep, AppColors.activityRest),
        _buildLegendItem('Active', active, AppColors.activityPlay),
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

/// Bar chart with 2 bars per hour: Sleep, Active.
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
              color: AppColors.textMuted.withOpacity(0.5),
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
          touchTooltipData: BarTouchTooltipData(tooltipRoundedRadius: 8),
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
              reservedSize: 40,
              getTitlesWidget: (value, meta) {
                return Text(
                  '${value.toInt()}%',
                  style: const TextStyle(
                    color: AppColors.textMuted,
                    fontSize: 10,
                  ),
                );
              },
            ),
          ),
        ),
        gridData: FlGridData(
          show: true,
          drawVerticalLine: false,
          horizontalInterval: 25,
          getDrawingHorizontalLine: (value) {
            return const FlLine(color: AppColors.divider, strokeWidth: 1);
          },
        ),
        borderData: FlBorderData(show: false),
        barGroups: _buildBarGroups(),
      ),
    );
  }

  List<BarChartGroupData> _buildBarGroups() {
    return List.generate(activities.length, (index) {
      final activity = activities[index];
      final sleepVal = (activity.sleep + activity.rest) * 100;
      final activeVal = (activity.walk + activity.run) * 100;
      return BarChartGroupData(
        x: index,
        barRods: [
          BarChartRodData(
            toY: sleepVal,
            color: AppColors.activityRest,
            width: 8,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(4)),
          ),
          BarChartRodData(
            toY: activeVal,
            color: AppColors.activityPlay,
            width: 8,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(4)),
          ),
        ],
        barsSpace: 4,
      );
    });
  }
}

/// Summary card with 2 stat items: Sleep, Active.
class ActivitySummaryCard extends StatelessWidget {
  final String title;
  final double sleep;
  final double active;
  final int? totalSteps;

  const ActivitySummaryCard({
    required this.title,
    required this.sleep,
    required this.active,
    this.totalSteps,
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
                'Sleep',
                sleep,
                AppColors.activityRest,
                Icons.nightlight_round,
              ),
              _buildStatItem(
                'Active',
                active,
                AppColors.activityPlay,
                Icons.bolt,
              ),
              if (totalSteps != null)
                _buildStatItem(
                  'Steps',
                  totalSteps!.toDouble(),
                  AppColors.ring,
                  Icons.pets,
                  isSteps: true,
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
    bool isSteps = false,
  }) {
    return Column(
      children: [
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: color.withOpacity(0.1),
            shape: BoxShape.circle,
          ),
          child: Icon(icon, color: color, size: 24),
        ),
        const SizedBox(height: 8),
        Text(
          isSteps ? '${value.toInt()}' : '${(value * 100).toStringAsFixed(0)}%',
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
