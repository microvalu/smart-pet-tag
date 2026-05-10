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
      // Zz "snooze" glyph — distinguishable from the day/night view
      // toggle's crescent-moon icon (`nightlight_outlined`).
      icon: Icons.snooze,
      color: AppColors.activityRest,
    ),
    ActivityFilter.score: (
      label: 'Motion',
      icon: Icons.show_chart,
      color: AppColors.activityIndex,
    ),
  };
}

/// View mode for [ActivityRhythmChart] — binary toggle between day and
/// night bands. Day defaults because that's the half of the calendar day
/// the user is currently watching from when they open the app.
///
/// Day band:   06:00–17:59  (12 bars)
/// Night band: 18:00–05:59  (12 bars; wraps midnight)
///
/// Per #46: groundwork for a future sleep-quality index — once we can
/// isolate the night band visually, the same `activityRhythmHoursForView`
/// helper is the data slice for sleep-stat aggregations.
enum ActivityRhythmView { day, night }

/// Hours for [view], in left-to-right display order. Top-level / pure so
/// future sleep-quality aggregations can reuse the same slicing logic
/// without instantiating the widget.
///
/// - [ActivityRhythmView.day]   → 6..17 (12 entries)
/// - [ActivityRhythmView.night] → 18..23, 0..5 (12 entries; wraps midnight)
List<int> activityRhythmHoursForView(ActivityRhythmView view) {
  switch (view) {
    case ActivityRhythmView.day:
      return List<int>.generate(12, (i) => i + 6);
    case ActivityRhythmView.night:
      return List<int>.generate(12, (i) => (i + 18) % 24);
  }
}

/// Per-hour **Motion index** (0–100) from the tag — single MLP view; no
/// Active/Rest mode switch on this chart (see `docs/mlp-spec.md`).
///
/// A small day/night switch in the top-right toggles between the daytime
/// band (06:00–17:59) and the nighttime band (18:00–05:59). State is
/// widget-local for now (resets on screen revisit); persistence is a
/// documented v2 follow-up.
class ActivityRhythmChart extends StatefulWidget {
  final List<ActivityHour> hourlyData;
  final String? petType;
  final double height;
  final bool showLabels;
  final ActivityRhythmView initialView;

  const ActivityRhythmChart({
    required this.hourlyData,
    super.key,
    this.petType,
    this.height = 220,
    this.showLabels = true,
    this.initialView = ActivityRhythmView.day,
  });

  @override
  State<ActivityRhythmChart> createState() => _ActivityRhythmChartState();
}

class _ActivityRhythmChartState extends State<ActivityRhythmChart> {
  late ActivityRhythmView _view;

  @override
  void initState() {
    super.initState();
    _view = widget.initialView;
  }

  void _setView(ActivityRhythmView next) {
    if (_view == next) return;
    setState(() => _view = next);
  }

  @override
  Widget build(BuildContext context) {
    if (widget.hourlyData.isEmpty) return _buildEmptyState();

    final meta = getActivityMeta(widget.petType)[ActivityFilter.score]!;
    final hours = activityRhythmHoursForView(_view);

    return Container(
      decoration: AppDecorations.card,
      padding: UiInsets.rhythmHeader,
      child: SizedBox(
        height: widget.height,
        child: Stack(
          children: [
            _buildBarChart(meta.color, hours),
            Positioned(top: 0, right: 0, child: _buildToggle()),
          ],
        ),
      ),
    );
  }

  Widget _buildToggle() {
    return Container(
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(UiConfig.radiusLarge),
        border: Border.all(color: AppColors.divider),
      ),
      padding: const EdgeInsets.all(2),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          _SegmentButton(
            icon: Icons.wb_sunny_outlined,
            label: 'Day',
            tooltip: 'Daytime activity (6 AM–6 PM)',
            selected: _view == ActivityRhythmView.day,
            onTap: () => _setView(ActivityRhythmView.day),
          ),
          _SegmentButton(
            icon: Icons.nightlight_outlined,
            label: 'Night',
            tooltip: 'Nighttime activity (6 PM–6 AM)',
            selected: _view == ActivityRhythmView.night,
            onTap: () => _setView(ActivityRhythmView.night),
          ),
        ],
      ),
    );
  }

  Widget _buildBarChart(Color color, List<int> hours) {
    const maxY = 100.0;
    const interval = 25.0;

    final groups = <BarChartGroupData>[];
    for (int i = 0; i < hours.length; i++) {
      groups.add(_barGroup(i, hours[i], color));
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
          bottomTitles: widget.showLabels
              ? AxisTitles(
                  sideTitles: SideTitles(
                    showTitles: true,
                    reservedSize: 22,
                    getTitlesWidget: (value, titleMeta) {
                      final idx = value.toInt();
                      if (idx < 0 || idx >= hours.length) {
                        return const SizedBox.shrink();
                      }
                      final h = hours[idx];
                      // Both views are 12 bars — every 2nd label keeps
                      // axis tidy without crowding.
                      if (idx % 2 != 0) return const SizedBox.shrink();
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
              final idx = group.x;
              if (idx < 0 || idx >= hours.length) return null;
              final h = hours[idx];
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

  BarChartGroupData _barGroup(int xIndex, int hour, Color color) {
    final data = _dataForHour(hour);
    final val = data != null ? data.activityIndex.toDouble() : 0.0;

    return BarChartGroupData(
      x: xIndex,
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

/// One half of the day/night segmented toggle. Pill-shaped, fills with
/// `AppColors.primary` when selected, transparent otherwise. The whole
/// row of two buttons sits inside a bordered container that gives the
/// "switch" track look.
class _SegmentButton extends StatelessWidget {
  final IconData icon;
  final String label;
  final String tooltip;
  final bool selected;
  final VoidCallback onTap;

  const _SegmentButton({
    required this.icon,
    required this.label,
    required this.tooltip,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final fg = selected ? Colors.white : AppColors.textSecondary;
    return Tooltip(
      message: tooltip,
      child: Material(
        color: selected ? AppColors.primary : Colors.transparent,
        borderRadius: BorderRadius.circular(UiConfig.radiusLarge),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(UiConfig.radiusLarge),
          child: Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: UiConfig.paddingSmall,
              vertical: UiConfig.paddingXSmall,
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon, size: 14, color: fg),
                const SizedBox(width: 4),
                Text(
                  label,
                  style: AppTextStyles.axisLabel.copyWith(
                    color: fg,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
