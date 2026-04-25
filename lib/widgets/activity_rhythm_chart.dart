import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:fl_chart/fl_chart.dart';
import 'package:material_design_icons_flutter/material_design_icons_flutter.dart';
import 'package:smart_pet_tag/config/app_config.dart';
import 'package:smart_pet_tag/theme/app_theme.dart';
import 'package:smart_pet_tag/models/activity_hour.dart';

enum ActivityFilter { steps, walk, run, sleep }

typedef ActivityMeta = ({String label, IconData icon, Color color});

Map<ActivityFilter, ActivityMeta> getActivityMeta(String? petType) {
  final walkIcon = petType == 'cat' ? MdiIcons.cat : MdiIcons.dogSide;
  return {
    ActivityFilter.sleep: (
      label: 'Rest',
      icon: Icons.nightlight_round,
      color: AppColors.activitySleep,
    ),
    ActivityFilter.walk: (
      label: 'Walk',
      icon: walkIcon,
      color: AppColors.activityWalk,
    ),
    ActivityFilter.run: (
      label: 'Run',
      icon: Icons.bolt,
      color: AppColors.activityRun,
    ),
    ActivityFilter.steps: (
      label: 'Steps',
      icon: Icons.pets,
      color: AppColors.activitySteps,
    ),
  };
}

class ActivityRhythmChart extends StatefulWidget {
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
  State<ActivityRhythmChart> createState() => _ActivityRhythmChartState();
}

class _ActivityRhythmChartState extends State<ActivityRhythmChart> {
  ActivityFilter _selected = ActivityFilter.steps;

  @override
  Widget build(BuildContext context) {
    if (widget.hourlyData.isEmpty) return _buildEmptyState();

    final meta = getActivityMeta(widget.petType);

    return Container(
      decoration: AppDecorations.card,
      padding: const EdgeInsets.fromLTRB(12, 14, 12, 6),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          _buildFilterRow(meta),
          const SizedBox(height: 10),
          SizedBox(height: widget.height - 56, child: _buildBarChart(meta)),
        ],
      ),
    );
  }

  Widget _buildFilterRow(Map<ActivityFilter, ActivityMeta> meta) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: ActivityFilter.values.map((a) {
        final m = meta[a]!;
        final active = _selected == a;
        final color = active ? m.color : AppColors.textMuted;
        return GestureDetector(
          onTap: () => setState(() => _selected = a),
          child: AnimatedContainer(
            duration: UiConfig.animationFast,
            margin: const EdgeInsets.symmetric(horizontal: 3),
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
            decoration: AppDecorations.chip(color: m.color, active: active),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(m.icon, size: 14, color: color),
                const SizedBox(width: 4),
                Text(
                  m.label,
                  style: AppTextStyles.chipLabel.copyWith(color: color),
                ),
              ],
            ),
          ),
        );
      }).toList(),
    );
  }

  Widget _buildBarChart(Map<ActivityFilter, ActivityMeta> meta) {
    final selectedMeta = meta[_selected]!;
    final isSteps = _selected == ActivityFilter.steps;
    final maxY = isSteps ? _maxSteps() : 60.0;
    final interval = isSteps ? _stepsInterval(maxY) : 15.0;

    final groups = <BarChartGroupData>[];
    for (int h = 0; h < 24; h++) {
      groups.add(_barGroup(h, selectedMeta.color, isSteps));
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
              reservedSize: isSteps ? 36 : 28,
              interval: interval,
              getTitlesWidget: (value, _) {
                if (value == 0 || value == maxY) return const SizedBox.shrink();
                final label = isSteps
                    ? '${value.toInt()}'
                    : '${value.toInt()}m';
                return Text(label, style: AppTextStyles.axisLabel);
              },
            ),
          ),
          rightTitles: const AxisTitles(
            sideTitles: SideTitles(showTitles: false),
          ),
          topTitles: const AxisTitles(
            sideTitles: SideTitles(showTitles: false),
          ),
          bottomTitles: widget.showLabels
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
              final val = _valueForActivity(data);
              final label = isSteps
                  ? '${val.toInt()} steps'
                  : '${selectedMeta.label} ${val.round()} min';
              return BarTooltipItem(
                '${_formatHourFull(h)}  $label',
                AppTextStyles.tooltip,
              );
            },
          ),
        ),
      ),
    );
  }

  double _valueForActivity(ActivityHour data) {
    switch (_selected) {
      case ActivityFilter.sleep:
        return (data.sleepSec + data.restSec) / 60.0;
      case ActivityFilter.walk:
        return data.walkSec / 60.0;
      case ActivityFilter.run:
        return data.runSec / 60.0;
      case ActivityFilter.steps:
        return (data.steps ?? 0).toDouble();
    }
  }

  double _maxSteps() {
    double peak = 0;
    for (final a in widget.hourlyData) {
      peak = math.max(peak, (a.steps ?? 0).toDouble());
    }
    if (peak <= 0) return 100;
    return (peak * 1.2).ceilToDouble();
  }

  double _stepsInterval(double maxY) {
    if (maxY <= 100) return 25;
    if (maxY <= 500) return 100;
    if (maxY <= 2000) return 500;
    return 1000;
  }

  BarChartGroupData _barGroup(int hour, Color color, bool isSteps) {
    final data = _dataForHour(hour);
    final val = data != null ? _valueForActivity(data) : 0.0;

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
    for (final a in widget.hourlyData) {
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
      height: widget.height,
      decoration: AppDecorations.card,
      child: Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              Icons.bar_chart_rounded,
              size: 40,
              color: AppColors.textMuted.withValues(alpha: 0.5),
            ),
            const SizedBox(height: 8),
            const Text(
              'No activity data yet',
              style: TextStyle(color: AppColors.textMuted, fontSize: 14),
            ),
            const SizedBox(height: 4),
            const Text(
              'Sync your tag to see activity',
              style: TextStyle(color: AppColors.textMuted, fontSize: 12),
            ),
          ],
        ),
      ),
    );
  }
}
