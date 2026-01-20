import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../services/storage_service.dart';
import '../models/pet_model.dart';
import '../models/activity_hour.dart';
import '../widgets/activity_charts.dart';

class ActivityDashboard extends StatefulWidget {
  final Pet pet;
  final StorageService storageService;

  const ActivityDashboard({
    super.key,
    required this.pet,
    required this.storageService,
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

  Future<void> _selectDate() async {
    final DateTime? picked = await showDatePicker(
      context: context,
      initialDate: _selectedDate,
      firstDate: DateTime(2020),
      lastDate: DateTime.now(),
    );

    if (picked != null && picked != _selectedDate) {
      setState(() {
        _selectedDate = picked;
      });
      _loadActivityData();
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(
          '${widget.pet.petName}\'s Activity',
          style: const TextStyle(fontWeight: FontWeight.bold),
        ),
        centerTitle: true,
        backgroundColor: Colors.transparent,
        elevation: 0,
        actions: [
          IconButton(
            icon: const Icon(Icons.calendar_today),
            onPressed: _selectDate,
            tooltip: 'Select Date',
          ),
        ],
      ),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : RefreshIndicator(
              onRefresh: _loadActivityData,
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // Date Selector
                    Center(
                      child: TextButton.icon(
                        onPressed: _selectDate,
                        icon: const Icon(Icons.calendar_today),
                        label: Text(
                          DateFormat('EEEE, MMMM d, y').format(_selectedDate),
                          style: const TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ),

                    const SizedBox(height: 24),

                    // Daily Summary Card
                    ActivitySummaryCard(
                      title: 'Daily Summary',
                      sleep: _dayStats['sleep'] ?? 0.0,
                      rest: _dayStats['rest'] ?? 0.0,
                      walk: _dayStats['walk'] ?? 0.0,
                      run: _dayStats['run'] ?? 0.0,
                    ),

                    const SizedBox(height: 32),

                    // Pie Chart
                    Container(
                      padding: const EdgeInsets.all(24),
                      decoration: BoxDecoration(
                        color: const Color(0xFF1A1A2E),
                        borderRadius: BorderRadius.circular(16),
                      ),
                      child: Column(
                        children: [
                          const Text(
                            'Activity Distribution',
                            style: TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.bold,
                              color: Colors.white,
                            ),
                          ),
                          const SizedBox(height: 32),
                          SizedBox(
                            height: 250,
                            child: _activities.isEmpty
                                ? const Center(
                                    child: Text(
                                      'No data for this date',
                                      style: TextStyle(color: Colors.grey),
                                    ),
                                  )
                                : ActivityPieChart(
                                    sleep: _dayStats['sleep'] ?? 0.0,
                                    rest: _dayStats['rest'] ?? 0.0,
                                    walk: _dayStats['walk'] ?? 0.0,
                                    run: _dayStats['run'] ?? 0.0,
                                  ),
                          ),
                          const SizedBox(height: 24),
                          ActivityLegend(
                            sleep: _dayStats['sleep'] ?? 0.0,
                            rest: _dayStats['rest'] ?? 0.0,
                            walk: _dayStats['walk'] ?? 0.0,
                            run: _dayStats['run'] ?? 0.0,
                          ),
                        ],
                      ),
                    ),

                    const SizedBox(height: 32),

                    // Hourly Breakdown Chart
                    Container(
                      padding: const EdgeInsets.all(24),
                      decoration: BoxDecoration(
                        color: const Color(0xFF1A1A2E),
                        borderRadius: BorderRadius.circular(16),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'Hourly Breakdown',
                            style: TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.bold,
                              color: Colors.white,
                            ),
                          ),
                          const SizedBox(height: 32),
                          SizedBox(
                            height: 300,
                            child: _activities.isEmpty
                                ? const Center(
                                    child: Text(
                                      'No hourly data available',
                                      style: TextStyle(color: Colors.grey),
                                    ),
                                  )
                                : HourlyBarChart(activities: _activities),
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
