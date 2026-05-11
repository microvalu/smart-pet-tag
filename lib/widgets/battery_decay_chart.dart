import 'package:flutter/material.dart';
import 'package:fl_chart/fl_chart.dart';
import 'package:smart_pet_tag/config/app_config.dart';
import 'package:smart_pet_tag/theme/app_theme.dart';
import 'package:smart_pet_tag/services/battery_telemetry.dart';
import 'package:smart_pet_tag/utils/battery_curve.dart';

/// Plots cell mV over time from a [BatteryTelemetry] window. Y-axis is
/// fixed to the CR2477 usable range ([BatteryCurve.emptyMv] →
/// [BatteryCurve.fullMv]) so visual decay rate is comparable across pets
/// and time windows.
class BatteryDecayChart extends StatelessWidget {
  final BatteryTelemetry telemetry;
  final double height;

  const BatteryDecayChart({
    required this.telemetry,
    super.key,
    this.height = 220,
  });

  @override
  Widget build(BuildContext context) {
    final samples = telemetry.samples;
    if (samples.length < 2) {
      return SizedBox(height: height, child: _emptyState());
    }

    final t0Ms = samples.first.time.millisecondsSinceEpoch;
    final spots = [
      for (final s in samples)
        FlSpot(
          (s.time.millisecondsSinceEpoch - t0Ms) / 3600000.0,
          s.mv.toDouble(),
        ),
    ];
    final maxHours = spots.last.x.clamp(1.0, double.infinity);

    return SizedBox(
      height: height,
      child: LineChart(
        LineChartData(
          minX: 0,
          maxX: maxHours,
          minY: BatteryCurve.emptyMv.toDouble(),
          maxY: BatteryCurve.fullMv.toDouble(),
          gridData: AppChart.horizontalGrid(interval: 200),
          borderData: FlBorderData(show: false),
          titlesData: FlTitlesData(
            leftTitles: AxisTitles(
              sideTitles: SideTitles(
                showTitles: true,
                reservedSize: 40,
                interval: 200,
                getTitlesWidget: (value, _) {
                  return Text(
                    '${(value / 1000).toStringAsFixed(1)}V',
                    style: AppTextStyles.axisLabel,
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
                interval: _xAxisInterval(maxHours),
                getTitlesWidget: (value, titleMeta) {
                  if (value < 0 || value > maxHours) {
                    return const SizedBox.shrink();
                  }
                  final t = samples.first.time.add(
                    Duration(milliseconds: (value * 3600000).round()),
                  );
                  return SideTitleWidget(
                    axisSide: titleMeta.axisSide,
                    space: 4,
                    child: Text(
                      _formatTime(t, maxHours),
                      style: AppTextStyles.axisLabel,
                    ),
                  );
                },
              ),
            ),
          ),
          lineBarsData: [
            LineChartBarData(
              spots: spots,
              isCurved: false,
              color: AppColors.primary,
              barWidth: 2,
              dotData: FlDotData(
                show: true,
                getDotPainter: (spot, _, _, _) => FlDotCirclePainter(
                  radius: 2,
                  color: AppColors.primary,
                  strokeWidth: 0,
                ),
              ),
              belowBarData: BarAreaData(
                show: true,
                color: AppColors.primaryLight.withValues(alpha: 0.35),
              ),
            ),
          ],
          lineTouchData: LineTouchData(
            enabled: true,
            touchTooltipData: LineTouchTooltipData(
              tooltipRoundedRadius: UiConfig.radiusSmall,
              tooltipPadding: const EdgeInsets.symmetric(
                horizontal: UiConfig.paddingSmall + UiConfig.paddingMicro,
                vertical: UiConfig.paddingSlim,
              ),
              getTooltipItems: (touchedSpots) => [
                for (final s in touchedSpots)
                  LineTooltipItem(
                    '${s.y.toInt()} mV  •  '
                    '${_formatTime(samples.first.time.add(Duration(milliseconds: (s.x * 3600000).round())), maxHours)}',
                    AppTextStyles.tooltip,
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _emptyState() {
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: UiConfig.paddingMedium,
        vertical: UiConfig.paddingButtonVertical,
      ),
      decoration: AppDecorations.card,
      child: Row(
        children: [
          Icon(
            Icons.show_chart,
            size: 22,
            color: AppColors.textMuted.withValues(alpha: 0.7),
          ),
          const SizedBox(width: UiConfig.paddingSmall + UiConfig.paddingMicro),
          const Expanded(
            child: Text(
              'Need at least two synced hours to draw a decay curve. '
              'Sync the tag and try again.',
              style: AppTextStyles.bodyMedium,
            ),
          ),
        ],
      ),
    );
  }

  static double _xAxisInterval(double maxHours) {
    if (maxHours <= 12) return 2;
    if (maxHours <= 48) return 6;
    if (maxHours <= 168) return 24;
    return 48;
  }

  /// Absolute datetime label for the x-axis. Format depends on the window:
  /// short windows show `HH:mm`, multi-day windows show `MM/dd HH:00`.
  static String _formatTime(DateTime t, double maxHours) {
    final hh = t.hour.toString().padLeft(2, '0');
    final mm = t.minute.toString().padLeft(2, '0');
    if (maxHours <= 24) {
      return '$hh:$mm';
    }
    final mo = t.month.toString().padLeft(2, '0');
    final dd = t.day.toString().padLeft(2, '0');
    return '$mo/$dd $hh:00';
  }
}
