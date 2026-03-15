import 'package:flutter/material.dart';
import 'package:fl_chart/fl_chart.dart';
import 'package:smart_pet_tag/theme/app_theme.dart';
import 'package:smart_pet_tag/models/tag_daily_log.dart';

/// Short hour label for x-axis: "0", "6", "12", "18".
String _formatHourLabel(int hour) {
  if (hour == 0) return '0';
  if (hour == 6 || hour == 12 || hour == 18) return '$hour';
  return '';
}

/// Stacked bar chart for decompressed tag daily log: Sleep / Walk / Run per hour (0–23).
class TagDailyActivityChart extends StatelessWidget {
  const TagDailyActivityChart({
    required this.log,
    super.key,
    this.height = 160,
  });

  final TagDailyLog log;
  final double height;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: height,
      child: BarChart(
        BarChartData(
          alignment: BarChartAlignment.spaceAround,
          maxY: 100,
          barTouchData: BarTouchData(
            enabled: true,
            touchTooltipData: BarTouchTooltipData(
              tooltipRoundedRadius: 8,
              getTooltipItem: (group, groupIndex, rod, rodIndex) {
                final hour = group.x.toInt();
                if (hour < 0 || hour >= log.hours.length) return null;
                final slot = log.hours[hour];
                return BarTooltipItem(
                  'Hr $hour: Sleep ${slot.sleepPercent}% · Walk ${slot.walkPercent}% · Run ${slot.runPercent}%\nTurns: ${slot.turns}',
                  const TextStyle(
                    color: Colors.white,
                    fontSize: 11,
                    fontWeight: FontWeight.w500,
                  ),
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
                reservedSize: 20,
                interval: 3,
                getTitlesWidget: (value, meta) {
                  final h = value.toInt();
                  if (h < 0 || h > 23) return const SizedBox.shrink();
                  final text = _formatHourLabel(h);
                  if (text.isEmpty) return const SizedBox.shrink();
                  return SideTitleWidget(
                    axisSide: meta.axisSide,
                    space: 4,
                    child: Text(
                      text,
                      style: const TextStyle(
                        color: AppColors.textMuted,
                        fontSize: 10,
                      ),
                    ),
                  );
                },
              ),
            ),
            leftTitles: AxisTitles(
              sideTitles: SideTitles(
                showTitles: true,
                reservedSize: 28,
                interval: 50,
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
            getDrawingHorizontalLine: (value) =>
                const FlLine(color: AppColors.divider, strokeWidth: 1),
          ),
          borderData: FlBorderData(show: false),
          barGroups: _buildBarGroups(),
        ),
      ),
    );
  }

  List<BarChartGroupData> _buildBarGroups() {
    return List.generate(24, (i) {
      final slot = log.hours[i];
      final s = slot.sleepPercent.toDouble();
      final w = slot.walkPercent.toDouble();
      return BarChartGroupData(
        x: i,
        barRods: [
          BarChartRodData(
            toY: 100,
            width: 8,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(2)),
            rodStackItems: [
              BarChartRodStackItem(0, s, AppColors.activityRest),
              BarChartRodStackItem(s, s + w, AppColors.activityPottering),
              BarChartRodStackItem(s + w, 100, AppColors.activityPlay),
            ],
          ),
        ],
      );
    });
  }
}
