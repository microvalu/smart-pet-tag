import 'package:flutter/material.dart';
import 'package:fl_chart/fl_chart.dart';
import 'package:smart_pet_tag/config/app_config.dart';
import 'package:smart_pet_tag/theme/app_theme.dart';
import 'package:smart_pet_tag/models/activity_hour.dart';

/// MLP filters — binary motion split + the per-hour Motion Index.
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
  ActivityFilter _selected = ActivityFilter.score;

  @override
  Widget build(BuildContext context) {
    if (widget.hourlyData.isEmpty) return _buildEmptyState();

    final meta = getActivityMeta(widget.petType);

    return Container(
      decoration: AppDecorations.card,
      padding: UiInsets.rhythmHeader,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          _buildFilterRow(meta),
          const SizedBox(height: UiConfig.paddingSmall + UiConfig.paddingMicro),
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
            margin: const EdgeInsets.symmetric(
              horizontal: UiConfig.paddingMicro,
            ),
            padding: UiInsets.badge,
            decoration: AppDecorations.chip(color: m.color, active: active),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(m.icon, size: 14, color: color),
                const SizedBox(width: UiConfig.paddingXSmall),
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
    final isIndex = _selected == ActivityFilter.score;
    final maxY = isIndex ? 100.0 : 60.0;
    final interval = isIndex ? 25.0 : 15.0;

    final groups = <BarChartGroupData>[];
    for (int h = 0; h < 24; h++) {
      groups.add(_barGroup(h, selectedMeta.color));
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
                final label = isIndex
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
              final label = isIndex
                  ? 'Index ${val.round()}'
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
      case ActivityFilter.active:
        return data.activeSec / 60.0;
      case ActivityFilter.rest:
        return data.restSec / 60.0;
      case ActivityFilter.score:
        return data.activityIndex.toDouble();
    }
  }

  BarChartGroupData _barGroup(int hour, Color color) {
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
