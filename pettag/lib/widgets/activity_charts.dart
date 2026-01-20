import 'package:flutter/material.dart';
import 'package:fl_chart/fl_chart.dart';
import '../models/activity_hour.dart';

class ActivityPieChart extends StatelessWidget {
  final double sleep;
  final double rest;
  final double walk;
  final double run;

  const ActivityPieChart({
    super.key,
    required this.sleep,
    required this.rest,
    required this.walk,
    required this.run,
  });

  @override
  Widget build(BuildContext context) {
    return PieChart(
      PieChartData(
        sections: [
          PieChartSectionData(
            value: sleep * 100,
            title: '${(sleep * 100).toStringAsFixed(0)}%',
            color: const Color(0xFF3B82F6), // Blue - Sleep
            radius: 60,
            titleStyle: const TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.bold,
              color: Colors.white,
            ),
          ),
          PieChartSectionData(
            value: rest * 100,
            title: '${(rest * 100).toStringAsFixed(0)}%',
            color: const Color(0xFF10B981), // Green - Rest
            radius: 60,
            titleStyle: const TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.bold,
              color: Colors.white,
            ),
          ),
          PieChartSectionData(
            value: walk * 100,
            title: '${(walk * 100).toStringAsFixed(0)}%',
            color: const Color(0xFFF59E0B), // Orange - Walk
            radius: 60,
            titleStyle: const TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.bold,
              color: Colors.white,
            ),
          ),
          PieChartSectionData(
            value: run * 100,
            title: '${(run * 100).toStringAsFixed(0)}%',
            color: const Color(0xFFEF4444), // Red - Run
            radius: 60,
            titleStyle: const TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.bold,
              color: Colors.white,
            ),
          ),
        ],
        sectionsSpace: 2,
        centerSpaceRadius: 40,
      ),
    );
  }
}

class ActivityLegend extends StatelessWidget {
  final double sleep;
  final double rest;
  final double walk;
  final double run;

  const ActivityLegend({
    super.key,
    required this.sleep,
    required this.rest,
    required this.walk,
    required this.run,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        _buildLegendItem('Sleep', sleep, const Color(0xFF3B82F6)),
        _buildLegendItem('Rest', rest, const Color(0xFF10B981)),
        _buildLegendItem('Walk', walk, const Color(0xFFF59E0B)),
        _buildLegendItem('Run', run, const Color(0xFFEF4444)),
      ],
    );
  }

  Widget _buildLegendItem(String label, double value, Color color) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          Container(
            width: 16,
            height: 16,
            decoration: BoxDecoration(
              color: color,
              shape: BoxShape.circle,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              label,
              style: const TextStyle(color: Colors.white, fontSize: 14),
            ),
          ),
          Text(
            '${(value * 100).toStringAsFixed(1)}%',
            style: TextStyle(
              color: Colors.grey[400],
              fontSize: 14,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}

class HourlyBarChart extends StatelessWidget {
  final List<ActivityHour> activities;

  const HourlyBarChart({
    super.key,
    required this.activities,
  });

  @override
  Widget build(BuildContext context) {
    if (activities.isEmpty) {
      return const Center(
        child: Text(
          'No activity data available',
          style: TextStyle(color: Colors.grey),
        ),
      );
    }

    return BarChart(
      BarChartData(
        alignment: BarChartAlignment.spaceAround,
        maxY: 100,
        barTouchData: BarTouchData(
          enabled: true,
          touchTooltipData: BarTouchTooltipData(
            tooltipRoundedRadius: 8,
            tooltipBgColor: const Color(0xFF1A1A2E),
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
              getTitlesWidget: (value, meta) {
                if (value.toInt() >= activities.length) return const Text('');
                final hour = activities[value.toInt()].timeString;
                return Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(
                    hour,
                    style: TextStyle(
                      color: Colors.grey[400],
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
              reservedSize: 40,
              getTitlesWidget: (value, meta) {
                return Text(
                  '${value.toInt()}%',
                  style: TextStyle(
                    color: Colors.grey[400],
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
            return FlLine(
              color: Colors.grey[800]!,
              strokeWidth: 1,
            );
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
      return BarChartGroupData(
        x: index,
        barRods: [
          BarChartRodData(
            toY: activity.sleep * 100,
            color: const Color(0xFF3B82F6),
            width: 8,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(4)),
          ),
          BarChartRodData(
            toY: activity.rest * 100,
            color: const Color(0xFF10B981),
            width: 8,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(4)),
          ),
          BarChartRodData(
            toY: activity.walk * 100,
            color: const Color(0xFFF59E0B),
            width: 8,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(4)),
          ),
          BarChartRodData(
            toY: activity.run * 100,
            color: const Color(0xFFEF4444),
            width: 8,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(4)),
          ),
        ],
        barsSpace: 4,
      );
    });
  }
}

class ActivitySummaryCard extends StatelessWidget {
  final String title;
  final double sleep;
  final double rest;
  final double walk;
  final double run;

  const ActivitySummaryCard({
    super.key,
    required this.title,
    required this.sleep,
    required this.rest,
    required this.walk,
    required this.run,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: const Color(0xFF1A1A2E),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: const Color(0xFF6366F1).withOpacity(0.3),
          width: 1,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: const TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.bold,
              color: Colors.white,
            ),
          ),
          const SizedBox(height: 20),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceAround,
            children: [
              _buildStatItem('Sleep', sleep, const Color(0xFF3B82F6)),
              _buildStatItem('Rest', rest, const Color(0xFF10B981)),
              _buildStatItem('Walk', walk, const Color(0xFFF59E0B)),
              _buildStatItem('Run', run, const Color(0xFFEF4444)),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildStatItem(String label, double value, Color color) {
    return Column(
      children: [
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: color.withOpacity(0.2),
            shape: BoxShape.circle,
          ),
          child: Icon(
            _getIconForActivity(label),
            color: color,
            size: 24,
          ),
        ),
        const SizedBox(height: 8),
        Text(
          '${(value * 100).toStringAsFixed(0)}%',
          style: TextStyle(
            fontSize: 16,
            fontWeight: FontWeight.bold,
            color: color,
          ),
        ),
        Text(
          label,
          style: TextStyle(
            fontSize: 12,
            color: Colors.grey[500],
          ),
        ),
      ],
    );
  }

  IconData _getIconForActivity(String activity) {
    switch (activity.toLowerCase()) {
      case 'sleep':
        return Icons.bedtime;
      case 'rest':
        return Icons.chair;
      case 'walk':
        return Icons.directions_walk;
      case 'run':
        return Icons.directions_run;
      default:
        return Icons.timeline;
    }
  }
}
