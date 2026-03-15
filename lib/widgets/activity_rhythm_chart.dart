import 'package:flutter/material.dart';
import 'package:fl_chart/fl_chart.dart';
import 'package:smart_pet_tag/theme/app_theme.dart';
import 'package:smart_pet_tag/models/activity_hour.dart';

/// Area chart showing activity rhythm throughout the day.
///
/// Displays active % (walk+run) over 24h. Tooltip shows steps when available.
class ActivityRhythmChart extends StatelessWidget {
  final List<ActivityHour> hourlyData;
  final double height;
  final bool showLabels;
  final VoidCallback? onHistoryTap;

  const ActivityRhythmChart({
    required this.hourlyData,
    super.key,
    this.height = 180,
    this.showLabels = true,
    this.onHistoryTap,
  });

  @override
  Widget build(BuildContext context) {
    if (hourlyData.isEmpty) {
      return _buildEmptyState();
    }

    return Container(
      height: height,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
      decoration: AppDecorations.card,
      child: LineChart(
        LineChartData(
          gridData: FlGridData(
            show: true,
            drawVerticalLine: false,
            horizontalInterval: 25,
            getDrawingHorizontalLine: (value) =>
                const FlLine(color: AppColors.divider, strokeWidth: 1),
          ),
          titlesData: FlTitlesData(
            leftTitles: const AxisTitles(
              sideTitles: SideTitles(showTitles: false),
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
                      reservedSize: 28,
                      interval: 6,
                      getTitlesWidget: (value, meta) {
                        final hour = value.toInt();
                        final text = _formatHourLabel(hour, short: true);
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
                  )
                : const AxisTitles(sideTitles: SideTitles(showTitles: false)),
          ),
          borderData: FlBorderData(show: false),
          minX: 0,
          maxX: 23,
          minY: 0,
          maxY: 100,
          lineBarsData: [
            // Total activity line (combined)
            LineChartBarData(
              spots: _buildActivitySpots(),
              isCurved: true,
              curveSmoothness: 0.3,
              color: AppColors.chartLine,
              barWidth: 2,
              isStrokeCapRound: true,
              dotData: const FlDotData(show: false),
              belowBarData: BarAreaData(show: true, color: AppColors.chartFill),
            ),
          ],
          lineTouchData: LineTouchData(
            enabled: true,
            touchTooltipData: LineTouchTooltipData(
              tooltipBorder: const BorderSide(color: AppColors.divider),
              tooltipRoundedRadius: 8,
              getTooltipItems: (spots) {
                return spots.asMap().entries.map((entry) {
                  final spot = entry.value;
                  final hour = spot.x.toInt();
                  final stepsStr = _stepsForHour(hour);
                  final text = stepsStr != null
                      ? '${spot.y.toInt()}% active, $stepsStr steps'
                      : '${spot.y.toInt()}% active';
                  return LineTooltipItem(
                    text,
                    const TextStyle(
                      color: AppColors.textPrimary,
                      fontSize: 12,
                      fontWeight: FontWeight.w500,
                    ),
                  );
                }).toList();
              },
            ),
          ),
        ),
      ),
    );
  }

  /// Short format for x-axis: "12a", "6a", "12p", "6p" to fit in tight space.
  static String _formatHourLabel(int hour, {bool short = false}) {
    if (hour == 0) return short ? '12a' : '12am';
    if (hour == 12) return short ? '12p' : '12pm';
    if (hour < 12) return short ? '${hour}a' : '${hour}am';
    return short ? '${hour - 12}p' : '${hour - 12}pm';
  }

  String? _stepsForHour(int hour) {
    for (final activity in hourlyData) {
      if (activity.dateTime.hour == hour &&
          activity.steps != null &&
          activity.steps! > 0) {
        return '${activity.steps}';
      }
    }
    return null;
  }

  List<FlSpot> _buildActivitySpots() {
    final Map<int, double> hourlyActivity = {};

    for (final activity in hourlyData) {
      final hour = activity.dateTime.hour;
      final activePercent = (activity.walk + activity.run) * 100;
      hourlyActivity[hour] = activePercent.clamp(0, 100);
    }

    final spots = <FlSpot>[];
    for (int i = 0; i < 24; i++) {
      spots.add(FlSpot(i.toDouble(), hourlyActivity[i] ?? 0));
    }

    return spots;
  }

  Widget _buildEmptyState() {
    return Container(
      height: height,
      decoration: AppDecorations.card,
      child: Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              Icons.show_chart,
              size: 40,
              color: AppColors.textMuted.withOpacity(0.5),
            ),
            const SizedBox(height: 8),
            const Text(
              'No activity data yet',
              style: TextStyle(color: AppColors.textMuted, fontSize: 14),
            ),
          ],
        ),
      ),
    );
  }
}

/// Stacked area chart for detailed activity breakdown.
class StackedActivityChart extends StatelessWidget {
  final List<ActivityHour> hourlyData;
  final double height;

  const StackedActivityChart({
    required this.hourlyData,
    super.key,
    this.height = 200,
  });

  @override
  Widget build(BuildContext context) {
    if (hourlyData.isEmpty) {
      return Container(
        height: height,
        decoration: AppDecorations.card,
        child: const Center(
          child: Text(
            'No activity data available',
            style: TextStyle(color: AppColors.textMuted),
          ),
        ),
      );
    }

    return Container(
      height: height,
      padding: const EdgeInsets.all(16),
      decoration: AppDecorations.card,
      child: LineChart(
        LineChartData(
          gridData: FlGridData(
            show: true,
            drawVerticalLine: false,
            horizontalInterval: 20,
            getDrawingHorizontalLine: (value) =>
                const FlLine(color: AppColors.divider, strokeWidth: 1),
          ),
          titlesData: FlTitlesData(
            leftTitles: AxisTitles(
              sideTitles: SideTitles(
                showTitles: true,
                reservedSize: 40,
                interval: 20,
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
                interval: 6,
                getTitlesWidget: (value, meta) {
                  final hour = value.toInt();
                  final text = ActivityRhythmChart._formatHourLabel(
                    hour,
                    short: true,
                  );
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
          ),
          borderData: FlBorderData(show: false),
          minX: 0,
          maxX: 23,
          minY: 0,
          maxY: 100,
          lineBarsData: [
            _buildLineBar(_buildSleepSpots(), AppColors.activityRest),
            _buildLineBar(_buildActiveSpots(), AppColors.activityPlay),
          ],
        ),
      ),
    );
  }

  LineChartBarData _buildLineBar(List<FlSpot> spots, Color color) {
    return LineChartBarData(
      spots: spots,
      isCurved: true,
      curveSmoothness: 0.3,
      color: color,
      barWidth: 2,
      isStrokeCapRound: true,
      dotData: const FlDotData(show: false),
      belowBarData: BarAreaData(show: true, color: color.withOpacity(0.2)),
    );
  }

  List<FlSpot> _buildSleepSpots() {
    final Map<int, double> data = {};
    for (final activity in this.hourlyData) {
      final hour = activity.dateTime.hour;
      data[hour] = (activity.sleep + activity.rest) * 100;
    }
    return _buildSpots(data);
  }

  List<FlSpot> _buildActiveSpots() {
    final Map<int, double> data = {};
    for (final activity in this.hourlyData) {
      final hour = activity.dateTime.hour;
      data[hour] = (activity.walk + activity.run) * 100;
    }
    return _buildSpots(data);
  }

  List<FlSpot> _buildSpots(Map<int, double> data) {
    final spots = <FlSpot>[];
    for (int i = 0; i < 24; i++) {
      spots.add(FlSpot(i.toDouble(), data[i] ?? 0));
    }
    return spots;
  }
}
