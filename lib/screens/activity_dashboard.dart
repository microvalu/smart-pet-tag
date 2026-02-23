import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:smart_pet_tag/core/theme/app_theme.dart';
import 'package:smart_pet_tag/services/storage_service.dart';
import 'package:smart_pet_tag/models/pet_model.dart';
import 'package:smart_pet_tag/models/activity_hour.dart';
import 'package:smart_pet_tag/widgets/activity_charts.dart';
import 'package:smart_pet_tag/widgets/activity_rhythm_chart.dart';

class ActivityDashboard extends StatefulWidget {
  final Pet pet;
  final StorageService storageService;

  const ActivityDashboard({
    required this.pet,
    required this.storageService,
    super.key,
  });

  @override
  State<ActivityDashboard> createState() => _ActivityDashboardState();
}

class _ActivityDashboardState extends State<ActivityDashboard> {
  DateTime _selectedDate = DateTime.now();
  List<ActivityHour> _activities = [];
  Map<String, double> _dayStats = {
    'sleep': 0.0,
    'rest': 0.0,
    'walk': 0.0,
    'run': 0.0,
  };
  bool _isLoading = true;

  @override
  void initState() {
    super.initState();
    _initializeDate();
  }

  Future<void> _initializeDate() async {
    try {
      final latestActivity = await widget.storageService.getLatestActivity(
        widget.pet.id!,
      );

      if (latestActivity != null) {
        setState(() {
          _selectedDate = latestActivity.dateTime;
        });
      }
    } catch (e) {
      // Use today's date if error occurs
    }

    _loadActivityData();
  }

  Future<void> _loadActivityData() async {
    setState(() {
      _isLoading = true;
    });

    try {
      // Load activities for selected date
      final activities = await widget.storageService.getActivitiesForDate(
        widget.pet.id!,
        _selectedDate,
      );

      final stats = await widget.storageService.getActivityStats(
        widget.pet.id!,
        DateTime(_selectedDate.year, _selectedDate.month, _selectedDate.day),
        DateTime(
          _selectedDate.year,
          _selectedDate.month,
          _selectedDate.day,
          23,
          59,
          59,
        ),
      );

      setState(() {
        _activities = activities;
        _dayStats = stats;
        _isLoading = false;
      });
    } catch (e) {
      setState(() {
        _isLoading = false;
      });
    }
  }

  void _goToPreviousDay() {
    final prev = DateTime(
      _selectedDate.year,
      _selectedDate.month,
      _selectedDate.day - 1,
    );
    if (prev.isBefore(DateTime(2020, 1, 1))) return;
    setState(() => _selectedDate = prev);
    _loadActivityData();
  }

  void _goToNextDay() {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final next = DateTime(
      _selectedDate.year,
      _selectedDate.month,
      _selectedDate.day + 1,
    );
    if (next.isAfter(today)) return;
    setState(() => _selectedDate = next);
    _loadActivityData();
  }

  bool _isAtFirstDate() {
    final d = DateTime(
      _selectedDate.year,
      _selectedDate.month,
      _selectedDate.day,
    );
    return d.isBefore(DateTime(2020, 1, 2));
  }

  bool _isTodaySelected() {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final current = DateTime(
      _selectedDate.year,
      _selectedDate.month,
      _selectedDate.day,
    );
    return current.isAtSameMomentAs(today);
  }

  // Convert old activity names to new display names
  double get _restValue =>
      (_dayStats['sleep'] ?? 0.0) + (_dayStats['rest'] ?? 0.0);
  double get _potteringValue => _dayStats['rest'] ?? 0.0;
  double get _playValue =>
      (_dayStats['walk'] ?? 0.0) + (_dayStats['run'] ?? 0.0);

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.backgroundColor,
      appBar: AppBar(
        backgroundColor: AppColors.backgroundColor,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back, color: AppColors.textPrimary),
          onPressed: () => Navigator.pop(context),
        ),
        title: Text(
          '${widget.pet.petName}\'s Activity',
          style: const TextStyle(
            fontWeight: FontWeight.w600,
            color: AppColors.textPrimary,
          ),
        ),
        centerTitle: true,
      ),
      body: _isLoading
          ? const Center(
              child: CircularProgressIndicator(color: AppColors.primaryColor),
            )
          : RefreshIndicator(
              onRefresh: _loadActivityData,
              color: AppColors.primaryColor,
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(24),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // Date selector – left/right move, no calendar
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 10,
                      ),
                      decoration: BoxDecoration(
                        color: AppColors.cardColor,
                        borderRadius: BorderRadius.circular(20),
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withOpacity(0.04),
                            blurRadius: 8,
                            offset: const Offset(0, 2),
                          ),
                        ],
                      ),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          IconButton(
                            icon: const Icon(
                              Icons.chevron_left,
                              color: AppColors.primaryColor,
                            ),
                            onPressed: _isAtFirstDate()
                                ? null
                                : _goToPreviousDay,
                            tooltip: 'Previous day',
                            padding: EdgeInsets.zero,
                            constraints: const BoxConstraints(
                              minWidth: 40,
                              minHeight: 40,
                            ),
                          ),
                          Expanded(
                            child: Text(
                              DateFormat('EEE, MMM d').format(_selectedDate),
                              textAlign: TextAlign.center,
                              style: const TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w600,
                                color: AppColors.textPrimary,
                              ),
                            ),
                          ),
                          IconButton(
                            icon: Icon(
                              Icons.chevron_right,
                              color: _isTodaySelected()
                                  ? AppColors.textMuted
                                  : AppColors.primaryColor,
                            ),
                            onPressed: _isTodaySelected() ? null : _goToNextDay,
                            tooltip: 'Next day',
                            padding: EdgeInsets.zero,
                            constraints: const BoxConstraints(
                              minWidth: 40,
                              minHeight: 40,
                            ),
                          ),
                        ],
                      ),
                    ),

                    const SizedBox(height: 32),

                    // Activity Pie Chart Card
                    Container(
                      padding: const EdgeInsets.all(24),
                      decoration: AppDecorations.card,
                      child: Column(
                        children: [
                          SizedBox(
                            height: 200,
                            child: _activities.isEmpty
                                ? Center(
                                    child: Column(
                                      mainAxisAlignment:
                                          MainAxisAlignment.center,
                                      children: [
                                        Icon(
                                          Icons.pie_chart_outline,
                                          size: 48,
                                          color: AppColors.textMuted
                                              .withOpacity(0.5),
                                        ),
                                        const SizedBox(height: 12),
                                        const Text(
                                          'No data for this date',
                                          style: TextStyle(
                                            color: AppColors.textMuted,
                                            fontSize: 14,
                                          ),
                                        ),
                                      ],
                                    ),
                                  )
                                : ActivityPieChart(
                                    sleep: _restValue,
                                    rest: _potteringValue,
                                    walk: _playValue / 2,
                                    run: _playValue / 2,
                                  ),
                          ),
                          const SizedBox(height: 24),
                          // Legend with new names
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceAround,
                            children: [
                              _LegendItem(
                                color: AppColors.restColor,
                                label: 'Rest',
                                value:
                                    '${(_restValue * 100).toStringAsFixed(1)}%',
                              ),
                              _LegendItem(
                                color: AppColors.potteringColor,
                                label: 'Pottering',
                                value:
                                    '${(_potteringValue * 100).toStringAsFixed(1)}%',
                              ),
                              _LegendItem(
                                color: AppColors.playColor,
                                label: 'Play',
                                value:
                                    '${(_playValue * 100).toStringAsFixed(1)}%',
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),

                    const SizedBox(height: 24),

                    // Hourly Breakdown - Area Chart
                    Container(
                      padding: const EdgeInsets.all(24),
                      decoration: AppDecorations.card,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'Hourly Breakdown',
                            style: TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.bold,
                              color: AppColors.textPrimary,
                            ),
                          ),
                          const SizedBox(height: 24),
                          SizedBox(
                            height: 200,
                            child: _activities.isEmpty
                                ? Center(
                                    child: Column(
                                      mainAxisAlignment:
                                          MainAxisAlignment.center,
                                      children: [
                                        Icon(
                                          Icons.show_chart,
                                          size: 40,
                                          color: AppColors.textMuted
                                              .withOpacity(0.5),
                                        ),
                                        const SizedBox(height: 8),
                                        const Text(
                                          'No hourly data available',
                                          style: TextStyle(
                                            color: AppColors.textMuted,
                                            fontSize: 14,
                                          ),
                                        ),
                                      ],
                                    ),
                                  )
                                : StackedActivityChart(
                                    hourlyData: _activities,
                                    height: 200,
                                  ),
                          ),
                        ],
                      ),
                    ),

                    const SizedBox(height: 32),
                  ],
                ),
              ),
            ),
    );
  }
}

class _LegendItem extends StatelessWidget {
  final Color color;
  final String label;
  final String value;

  const _LegendItem({
    required this.color,
    required this.label,
    required this.value,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 12,
          height: 12,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
        const SizedBox(width: 6),
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              label,
              style: const TextStyle(
                fontSize: 12,
                color: AppColors.textSecondary,
              ),
            ),
            Text(
              value,
              style: const TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w600,
                color: AppColors.textPrimary,
              ),
            ),
          ],
        ),
      ],
    );
  }
}
