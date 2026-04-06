import 'dart:async';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:smart_pet_tag/theme/app_theme.dart';
import 'package:smart_pet_tag/services/ble_service.dart';
import 'package:smart_pet_tag/services/storage_service.dart';
import 'package:smart_pet_tag/services/auto_sync_service.dart';
import 'package:smart_pet_tag/models/pet_model.dart';
import 'package:smart_pet_tag/models/activity_hour.dart';
import 'package:smart_pet_tag/widgets/profile_photo_ring.dart';
import 'package:smart_pet_tag/widgets/edit_profile_sheet.dart';
import 'package:smart_pet_tag/widgets/date_navigator.dart';
import 'package:smart_pet_tag/widgets/daily_goal_card.dart';
import 'package:smart_pet_tag/widgets/activity_rhythm_chart.dart';
import 'package:smart_pet_tag/screens/sync_screen.dart';
import 'package:smart_pet_tag/widgets/tag_connection_sheet.dart';
import 'package:smart_pet_tag/widgets/calibration_sheet.dart';

class PetDetailScreen extends StatefulWidget {
  final Pet pet;
  final BleService bleService;
  final StorageService storageService;
  final AutoSyncService? autoSyncService;

  const PetDetailScreen({
    required this.pet,
    required this.bleService,
    required this.storageService,
    super.key,
    this.autoSyncService,
  });

  @override
  State<PetDetailScreen> createState() => _PetDetailScreenState();
}

class _PetDetailScreenState extends State<PetDetailScreen> {
  late Pet _pet;
  DateTime? _lastSyncTime;
  List<ActivityHour> _todayActivities = [];
  List<ActivityHour> _latestActivities = [];
  DateTime _displayDate = DateTime.now();
  int? _batteryPercentage;
  bool _isLoading = true;
  bool _isLoadingDate = false;
  double _swipeDelta = 0;
  StreamSubscription<AutoSyncEvent>? _autoSyncSub;

  @override
  void initState() {
    super.initState();
    _pet = widget.pet;
    _loadData();
    _checkCalibration();
    _autoSyncSub = widget.autoSyncService?.events.listen(_onAutoSyncEvent);
  }

  @override
  void dispose() {
    _autoSyncSub?.cancel();
    super.dispose();
  }

  void _onAutoSyncEvent(AutoSyncEvent event) {
    if (event.status == AutoSyncStatus.done &&
        (event.tagId == _pet.tagId || event.petName == _pet.petName) &&
        mounted) {
      _refreshAfterSync();
    }
  }

  Future<void> _refreshAfterSync() async {
    if (!mounted) return;
    try {
      _lastSyncTime = await widget.storageService.getLastSyncTime(_pet.id!);
      await _loadActivitiesForDate(_displayDate);
    } catch (_) {}
  }

  Future<void> _checkCalibration() async {
    if (_pet.isCalibrated) return;

    await Future<void>.delayed(const Duration(milliseconds: 500));
    if (!mounted) return;

    final connected = await TagConnectionSheet.show(
      context: context,
      tagId: _pet.tagId,
      bleService: widget.bleService,
    );

    if (connected != true || !mounted) return;

    final autoSync = widget.autoSyncService;
    final wasRunning = autoSync?.isRunning ?? false;
    if (wasRunning) autoSync?.stop();

    try {
      if (!mounted) return;
      final calResult = await CalibrationSheet.show(
        context: context,
        bleService: widget.bleService,
      );

      if (calResult == true && _pet.id != null) {
        final calibrated = _pet.copyWith(calibratedAt: DateTime.now());
        await widget.storageService.updatePet(calibrated);
        if (mounted) setState(() => _pet = calibrated);
      }
    } finally {
      if (wasRunning) autoSync?.start();
    }
  }

  Future<void> _loadData() async {
    setState(() => _isLoading = true);

    try {
      // Get last sync time
      _lastSyncTime = await widget.storageService.getLastSyncTime(_pet.id!);

      // Try to load today's activities first
      final today = DateTime.now();
      var activities = await widget.storageService.getActivitiesForDate(
        _pet.id!,
        today,
      );

      // If no activities for today, find the latest date with data
      if (activities.isEmpty) {
        final allActivities = await widget.storageService.getActivityData(
          _pet.id!,
        );
        if (allActivities.isNotEmpty) {
          // Get the most recent date
          final latestActivity = allActivities.first;
          final latestDate = latestActivity.dateTime;
          _displayDate = DateTime(
            latestDate.year,
            latestDate.month,
            latestDate.day,
          );
          activities = await widget.storageService.getActivitiesForDate(
            _pet.id!,
            _displayDate,
          );
          _latestActivities = allActivities.take(24).toList();
        }
      } else {
        _displayDate = today;
        _latestActivities = activities;
      }

      _batteryPercentage = _deriveBatteryPercentage(activities);

      setState(() {
        _todayActivities = activities;
        _isLoading = false;
      });
    } catch (e) {
      setState(() => _isLoading = false);
    }
  }

  Future<void> _loadActivitiesForDate(DateTime date) async {
    if (_isLoadingDate) return;
    setState(() => _isLoadingDate = true);
    try {
      final activities = await widget.storageService.getActivitiesForDate(
        _pet.id!,
        date,
      );
      if (!mounted) return;
      _batteryPercentage = _deriveBatteryPercentage(activities);
      setState(() {
        _todayActivities = activities;
        _latestActivities = activities;
        _isLoadingDate = false;
      });
    } catch (e) {
      if (mounted) setState(() => _isLoadingDate = false);
    }
  }

  void _onDateChanged(DateTime newDate) {
    setState(() => _displayDate = newDate);
    _loadActivitiesForDate(newDate);
  }

  /// Derives battery percentage from the most recent activity with batteryMv.
  /// 2000mV = 100% (nominal full). Linear scale down to 1600mV = 0%.
  int? _deriveBatteryPercentage(List<ActivityHour> activities) {
    for (final a in activities.reversed) {
      if (a.batteryMv != null) {
        const deadMv = 1600;
        const fullMv = 2000;
        final pct = ((a.batteryMv! - deadMv) / (fullMv - deadMv) * 100)
            .clamp(0, 100)
            .round();
        return pct;
      }
    }
    return null;
  }

  int _calculateGoalPercentage() {
    if (_todayActivities.isEmpty) return 0;
    int activeSeconds = 0;
    for (final a in _todayActivities) {
      activeSeconds += a.walkSec + a.runSec;
    }
    final activeMinutes = activeSeconds / 60.0;
    return ((activeMinutes / 120) * 100).clamp(0, 100).round();
  }

  int _sumMinutes(int Function(ActivityHour) selector) {
    if (_todayActivities.isEmpty) return 0;
    int totalSec = 0;
    for (final a in _todayActivities) {
      totalSec += selector(a);
    }
    return (totalSec / 60).round();
  }

  int get _totalSteps {
    int sum = 0;
    for (final a in _todayActivities) {
      sum += a.steps ?? 0;
    }
    return sum;
  }

  String _formatLastSync() {
    if (_lastSyncTime == null) return 'Never synced';

    final now = DateTime.now();
    final diff = now.difference(_lastSyncTime!);

    if (diff.inMinutes < 1) {
      return 'Last synced: Just now';
    } else if (diff.inMinutes < 60) {
      return 'Last synced: ${diff.inMinutes}m ago';
    } else if (diff.inHours < 24) {
      final time = DateFormat('h:mm a').format(_lastSyncTime!);
      return 'Last synced: Today $time';
    } else if (diff.inDays == 1) {
      final time = DateFormat('h:mm a').format(_lastSyncTime!);
      return 'Last synced: Yesterday $time';
    } else {
      final date = DateFormat('MMM d, h:mm a').format(_lastSyncTime!);
      return 'Last synced: $date';
    }
  }

  Future<void> _syncPet() async {
    final connected = await TagConnectionSheet.show(
      context: context,
      tagId: _pet.tagId,
      bleService: widget.bleService,
    );
    if (connected != true || !mounted) return;

    final autoSync = widget.autoSyncService;
    final wasAutoSyncRunning = autoSync?.isRunning ?? false;
    if (wasAutoSyncRunning) autoSync?.stop();

    try {
      final result = await Navigator.push<bool>(
        context,
        MaterialPageRoute<bool>(
          builder: (context) => SyncScreen(
            pet: _pet,
            bleService: widget.bleService,
            storageService: widget.storageService,
          ),
        ),
      );

      if (result == true && mounted) {
        await _loadData();
      }
    } finally {
      if (wasAutoSyncRunning) autoSync?.start();
    }
  }

  Future<void> _editPetProfile() async {
    final result = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (context) => EditProfileSheet(
        pet: _pet,
        storageService: widget.storageService,
        bleService: widget.bleService,
        onSaved: (updatedPet) {
          setState(() {
            _pet = updatedPet;
          });
        },
      ),
    );

    if (result == true && mounted) {
      final updated = await widget.storageService.getPet(_pet.id!);
      if (updated == null) {
        if (mounted) Navigator.pop(context);
        return;
      }
      setState(() {
        _pet = updated;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        backgroundColor: AppColors.background,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back, color: AppColors.textPrimary),
          onPressed: () => Navigator.pop(context),
        ),
        title: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              _pet.petName,
              style: const TextStyle(
                color: AppColors.textPrimary,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(width: 8),
            StreamBuilder<bool>(
              stream: widget.bleService.connectionStateStream,
              builder: (context, snap) {
                final connected =
                    snap.data == true &&
                    widget.bleService.connectedDevice?.remoteId.str ==
                        _pet.tagId;
                return Container(
                  width: 9,
                  height: 9,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: connected ? AppColors.success : AppColors.warning,
                  ),
                );
              },
            ),
          ],
        ),
        centerTitle: true,
      ),
      body: _isLoading
          ? const Center(
              child: CircularProgressIndicator(color: AppColors.primary),
            )
          : GestureDetector(
              onHorizontalDragUpdate: (details) {
                if (!_isLoadingDate) {
                  setState(() => _swipeDelta += details.delta.dx);
                }
              },
              onHorizontalDragEnd: (_) {
                if (_isLoadingDate) return;
                const threshold = 80.0;
                if (_swipeDelta < -threshold) {
                  final now = DateTime.now();
                  final today = DateTime(now.year, now.month, now.day);
                  final next = DateTime(
                    _displayDate.year,
                    _displayDate.month,
                    _displayDate.day + 1,
                  );
                  if (!next.isAfter(today)) _onDateChanged(next);
                } else if (_swipeDelta > threshold) {
                  final prev = DateTime(
                    _displayDate.year,
                    _displayDate.month,
                    _displayDate.day - 1,
                  );
                  if (!prev.isBefore(DateTime(2020, 1, 1))) {
                    _onDateChanged(prev);
                  }
                }
                setState(() => _swipeDelta = 0);
              },
              child: SingleChildScrollView(
                padding: const EdgeInsets.symmetric(horizontal: 24),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // Profile Photo Section
                    const SizedBox(height: 16),
                    Center(
                      child: ProfilePhotoRing(
                        imagePath: _pet.imagePath,
                        fallbackText: _pet.petName,
                        size: 120,
                        batteryPercentage: _batteryPercentage,
                        onEditTap: _editPetProfile,
                      ),
                    ),

                    // Date header with swipe hint
                    const SizedBox(height: 32),
                    DateNavigator(
                      selectedDate: _displayDate,
                      onDateChanged: _onDateChanged,
                      enabled: !_isLoadingDate,
                    ),
                    Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: Center(
                        child: Text(
                          _formatLastSync(),
                          style: const TextStyle(
                            fontSize: 13,
                            color: AppColors.textSecondary,
                          ),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ),

                    const SizedBox(height: 12),
                    SizedBox(
                      width: double.infinity,
                      child: OutlinedButton.icon(
                        onPressed: _syncPet,
                        icon: const Icon(Icons.sync, size: 18),
                        label: const Text('Sync Activity Data'),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: AppColors.primary,
                          side: const BorderSide(color: AppColors.primary),
                          padding: const EdgeInsets.symmetric(vertical: 12),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                      ),
                    ),

                    // Daily Goal Card
                    const SizedBox(height: 16),
                    DailyGoalCard(
                      goalPercentage: _calculateGoalPercentage(),
                      sleepMinutes: _sumMinutes((a) => a.sleepSec + a.restSec),
                      walkMinutes: _sumMinutes((a) => a.walkSec),
                      runMinutes: _sumMinutes((a) => a.runSec),
                      totalSteps: _totalSteps,
                      petType: _pet.petType,
                    ),

                    // Activity Rhythm Section
                    const SizedBox(height: 24),
                    const Text(
                      'Activity Rhythm',
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w600,
                        color: AppColors.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 12),
                    ActivityRhythmChart(
                      hourlyData: _latestActivities.isNotEmpty
                          ? _latestActivities
                          : _todayActivities,
                      height: 180,
                      petType: _pet.petType,
                    ),

                    const SizedBox(height: 32),
                  ],
                ),
              ),
            ),
    );
  }
}
