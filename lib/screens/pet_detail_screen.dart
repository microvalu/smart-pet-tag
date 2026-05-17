import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:smart_pet_tag/config/app_config.dart';
import 'package:smart_pet_tag/theme/app_theme.dart';
import 'package:smart_pet_tag/services/ble_service.dart';
import 'package:smart_pet_tag/services/storage_service.dart';
import 'package:smart_pet_tag/services/postmortem_log_service.dart';
import 'package:smart_pet_tag/utils/battery_curve.dart';
import 'package:smart_pet_tag/models/pet_model.dart';
import 'package:smart_pet_tag/models/activity_hour.dart';
import 'package:smart_pet_tag/widgets/app_env_chip.dart';
import 'package:smart_pet_tag/widgets/app_snackbars.dart';
import 'package:smart_pet_tag/widgets/profile_photo_ring.dart';
import 'package:smart_pet_tag/widgets/edit_profile_sheet.dart';
import 'package:smart_pet_tag/widgets/day_header_strip.dart';
import 'package:smart_pet_tag/widgets/daily_goal_card.dart';
import 'package:smart_pet_tag/widgets/activity_rhythm_chart.dart';
import 'package:smart_pet_tag/widgets/persistent_sync_bar.dart';
import 'package:smart_pet_tag/screens/firmware_update_screen.dart';
import 'package:smart_pet_tag/screens/sync_screen.dart';
import 'package:smart_pet_tag/screens/postmortem_viewer_screen.dart';
import 'package:smart_pet_tag/services/firmware_channel_service.dart';
import 'package:smart_pet_tag/services/firmware_release_service.dart';
import 'package:smart_pet_tag/services/firmware_release_source.dart';
import 'package:smart_pet_tag/widgets/tag_connection_sheet.dart';
import 'package:smart_pet_tag/widgets/calibration_sheet.dart';

class PetDetailScreen extends StatefulWidget {
  final Pet pet;
  final BleService bleService;
  final StorageService storageService;

  const PetDetailScreen({
    required this.pet,
    required this.bleService,
    required this.storageService,
    super.key,
  });

  @override
  State<PetDetailScreen> createState() => _PetDetailScreenState();
}

class _PetDetailScreenState extends State<PetDetailScreen> {
  late Pet _pet;
  DateTime? _lastSyncTime;
  List<ActivityHour> _todayActivities = [];
  // Activities for `_displayDate + 1d`, used by the rhythm chart's night
  // view so post-midnight bars (00:00–05:59) source from the right
  // calendar day. Loaded alongside `_todayActivities` (#64).
  List<ActivityHour> _nextDayActivities = [];
  DateTime _displayDate = DateTime.now();
  int? _batteryPercentage;
  bool _isLoading = true;
  bool _isLoadingDate = false;
  bool _isFetchingPostMortem = false;
  double _swipeDelta = 0;
  final PostMortemLogService _postMortemService = PostMortemLogService();

  @override
  void initState() {
    super.initState();
    _pet = widget.pet;
    _loadData();
    _checkCalibration();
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

    final calResult = await CalibrationSheet.show(
      context: context,
      bleService: widget.bleService,
    );

    if (calResult == true && _pet.id != null) {
      final calibrated = _pet.copyWith(calibratedAt: DateTime.now());
      await widget.storageService.updatePet(calibrated);
      if (mounted) setState(() => _pet = calibrated);
    }
  }

  Future<void> _loadData() async {
    setState(() => _isLoading = true);

    try {
      // Get last sync time
      _lastSyncTime = await widget.storageService.getLastSyncTime(_pet.id!);
      if (!mounted) return;

      _batteryPercentage = await _resolveBatteryPercentage();
      if (!mounted) return;

      // Try to load today's activities first
      final today = DateTime.now();
      var activities = await widget.storageService.getActivitiesForDate(
        _pet.id!,
        today,
      );
      if (!mounted) return;

      // If no activities for today, find the latest date with data
      if (activities.isEmpty) {
        final allActivities = await widget.storageService.getActivityData(
          _pet.id!,
        );
        if (!mounted) return;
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
          if (!mounted) return;
        }
      } else {
        _displayDate = today;
      }

      final nextDayActivities = await _loadNextDayActivities(_displayDate);
      if (!mounted) return;

      _batteryPercentage ??= _deriveBatteryPercentage(activities);

      if (!mounted) return;
      setState(() {
        _todayActivities = activities;
        _nextDayActivities = nextDayActivities;
        _isLoading = false;
      });
    } catch (e) {
      if (mounted) setState(() => _isLoading = false);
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
      final nextDayActivities = await _loadNextDayActivities(date);
      if (!mounted) return;
      _batteryPercentage = await _resolveBatteryPercentage();
      if (!mounted) return;
      setState(() {
        _todayActivities = activities;
        _nextDayActivities = nextDayActivities;
        _isLoadingDate = false;
      });
    } catch (e) {
      if (mounted) setState(() => _isLoadingDate = false);
    }
  }

  /// Loads the calendar day immediately after [date], for the rhythm
  /// chart's night view (#64). Always loaded — the user can flip to
  /// Night at any time, and the query is cheap.
  Future<List<ActivityHour>> _loadNextDayActivities(DateTime date) {
    final nextDay = DateTime(
      date.year,
      date.month,
      date.day,
    ).add(const Duration(days: 1));
    return widget.storageService.getActivitiesForDate(_pet.id!, nextDay);
  }

  void _onDateChanged(DateTime newDate) {
    setState(() => _displayDate = newDate);
    _loadActivitiesForDate(newDate);
  }

  /// Derives battery percentage from the most recent activity with batteryMv.
  /// See [BatteryCurve] for the CR2477 mV → % mapping (piecewise per #45).
  int? _deriveBatteryPercentage(List<ActivityHour> activities) {
    for (final a in activities.reversed) {
      final pct = _percentageFromBatteryMv(a.batteryMv);
      if (pct != null) return pct;
    }
    return null;
  }

  int? _percentageFromBatteryMv(int? batteryMv) =>
      BatteryCurve.percentFromMillivolts(batteryMv);

  /// Single source of truth for what the battery pill shows.
  ///
  /// Order of preference (#45):
  ///   1. The firmware's live BLE Battery Level read cached in BleService
  ///      from the most recent connection. HourRecords only carry battery
  ///      sampled at the hour boundary, so this is the freshest value the
  ///      tag has reported.
  ///   2. The most recent HourRecord's `batteryMv`, mapped through the
  ///      piecewise CR2477 curve.
  ///   3. `null` (the pill renders "--%" / `Icons.battery_unknown`).
  Future<int?> _resolveBatteryPercentage() async {
    final livePct = widget.bleService.latestBatteryPercent();
    if (livePct != null) return livePct;
    final mv = await widget.storageService.getLatestBatteryMv(_pet.id!);
    return _percentageFromBatteryMv(mv);
  }

  int _sumMinutes(int Function(ActivityHour) selector) {
    if (_todayActivities.isEmpty) return 0;
    int totalSec = 0;
    for (final a in _todayActivities) {
      totalSec += selector(a);
    }
    return (totalSec / 60).round();
  }

  /// Day-level Motion Index: round(sum(activeSec) * 100 / sum(totalSec)).
  /// This is the canonical MLP day score; see `docs/mlp-spec.md`.
  int get _dayActivityIndex {
    if (_todayActivities.isEmpty) return 0;
    int activeSec = 0;
    int totalSec = 0;
    for (final a in _todayActivities) {
      activeSec += a.activeSec;
      totalSec += a.totalSec;
    }
    if (totalSec <= 0) return 0;
    return ((activeSec * 100 + totalSec ~/ 2) ~/ totalSec).clamp(0, 100);
  }

  Future<void> _syncPet() async {
    final connected = await TagConnectionSheet.show(
      context: context,
      tagId: _pet.tagId,
      bleService: widget.bleService,
    );
    if (connected != true || !mounted) return;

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
  }

  /// Pulls the post-mortem ring from the connected tag, parses it, persists
  /// the rendered text under `<docs>/pet_logs/<petId>/<bootCount>.log`, and
  /// pushes the viewer screen on top. Used for #26 forensics: when a tag
  /// has had a hang event, this is how the dev or field tester reads what
  /// the firmware was doing in the minutes before silence.
  Future<void> _fetchPostMortem() async {
    if (_isFetchingPostMortem) return;
    final connected = widget.bleService.isPetTagConnected(_pet.tagId);
    if (!connected) {
      // Try to connect first; the user wants logs from THIS tag.
      final ok = await TagConnectionSheet.show(
        context: context,
        tagId: _pet.tagId,
        bleService: widget.bleService,
      );
      if (ok != true || !mounted) return;
    }

    setState(() => _isFetchingPostMortem = true);
    try {
      final bytes = await widget.bleService.readPostMortem();
      final parsed = _postMortemService.parse(bytes);
      File? saved;
      if (_pet.id != null) {
        saved = await _postMortemService.saveLog(_pet.id!, parsed);
      }
      if (!mounted) return;
      await Navigator.push<void>(
        context,
        MaterialPageRoute<void>(
          builder: (_) => PostMortemViewerScreen(
            log: parsed,
            petName: _pet.petName,
            sourceFile: saved,
          ),
        ),
      );
    } on BleSyncStalledPostMortemException catch (e) {
      if (!mounted) return;
      AppSnackBars.showWarning(
        context,
        'Tag returned partial logs (${e.partial.lengthInBytes} B). '
        'Move closer and try again.',
      );
    } on PostMortemParseException catch (e) {
      if (!mounted) return;
      AppSnackBars.showError(context, 'Could not parse log: ${e.message}');
    } catch (e) {
      if (!mounted) return;
      AppSnackBars.showError(context, 'Log retrieval failed: $e');
    } finally {
      if (mounted) setState(() => _isFetchingPostMortem = false);
    }
  }

  /// Opens the OTA firmware update flow. Requires an active BLE
  /// connection — the screen reads the current firmware version from the
  /// tag's DIS and uses the connected device's remote-id as the DFU
  /// target. Services are instantiated lazily here rather than threaded
  /// down from `main.dart` because OTA is a leaf flow with no callers.
  Future<void> _openFirmwareUpdate() async {
    final device = widget.bleService.connectedDevice;
    if (device == null) {
      AppSnackBars.showError(
        context,
        'Connect to the tag first, then try again.',
      );
      return;
    }
    await Navigator.of(context).push(
      MaterialPageRoute<bool>(
        builder: (_) => FirmwareUpdateScreen(
          bleService: widget.bleService,
          channelService: FirmwareChannelService(),
          releaseService: FirmwareReleaseService(
            source: FirebaseFirmwareReleaseSource(),
            channelService: FirmwareChannelService(),
          ),
          deviceAddress: device.remoteId.str,
        ),
      ),
    );
  }

  /// Lists previously saved post-mortem logs for this pet (newest first)
  /// and pushes the viewer for whichever the user picks. No BLE traffic.
  Future<void> _viewSavedPostMortems() async {
    if (_pet.id == null) return;
    final files = await _postMortemService.listLogs(_pet.id!);
    if (!mounted) return;
    if (files.isEmpty) {
      AppSnackBars.showInfo(
        context,
        'No saved logs yet — pull "Get tag logs" while connected to capture one.',
      );
      return;
    }
    final picked = await showModalBottomSheet<File>(
      context: context,
      backgroundColor: AppColors.background,
      builder: (ctx) => SafeArea(
        child: ListView.separated(
          shrinkWrap: true,
          itemCount: files.length,
          separatorBuilder: (_, _) => const Divider(height: 1),
          itemBuilder: (_, i) {
            final f = files[i];
            final boot = p.basenameWithoutExtension(f.path);
            return ListTile(
              leading: const Icon(Icons.description_outlined),
              title: Text('Boot #${int.tryParse(boot) ?? boot}'),
              subtitle: Text(
                f.path,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              onTap: () => Navigator.pop(ctx, f),
            );
          },
        ),
      ),
    );
    if (picked == null || !mounted) return;
    final text = await picked.readAsString();
    if (!mounted) return;
    // We saved the rendered text only; re-parsing the raw file would
    // require keeping the bytes. For v1, we re-render the saved .log via
    // a synthetic PostMortemFile — but since we don't have the binary,
    // we'd lose structure. Cheaper for v1: just show raw text in a
    // simple scaffold reusing the viewer's clipboard affordance.
    await Navigator.push<void>(
      context,
      MaterialPageRoute<void>(
        builder: (_) => _SavedLogTextScreen(
          petName: _pet.petName,
          path: picked.path,
          text: text,
        ),
      ),
    );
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
      if (!mounted) return;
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
      bottomNavigationBar: _isLoading
          ? null
          : PersistentSyncBar(lastSyncTime: _lastSyncTime, onSyncTap: _syncPet),
      appBar: AppBar(
        backgroundColor: AppColors.background,
        leadingWidth: UiConfig.paddingLarge + UiConfig.iconLarge,
        leading: Align(
          alignment: Alignment.centerRight,
          child: SizedBox(
            width: UiConfig.iconLarge,
            height: kToolbarHeight,
            child: IconButton(
              padding: EdgeInsets.zero,
              constraints: const BoxConstraints.expand(),
              icon: const Icon(Icons.arrow_back, color: AppColors.textPrimary),
              onPressed: () => Navigator.pop(context),
            ),
          ),
        ),
        title: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Flexible(
              child: Text(
                _pet.petName,
                overflow: TextOverflow.ellipsis,
                style: AppTextStyles.appBarTitle,
              ),
            ),
            const SizedBox(width: 8),
            StreamBuilder<bool>(
              stream: widget.bleService.connectionStateStream,
              builder: (context, snap) {
                final connected =
                    snap.data == true &&
                    widget.bleService.isPetTagConnected(_pet.tagId);
                return Container(
                  width: 8,
                  height: 8,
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
        actions: [
          const AppEnvChip(),
          PopupMenuButton<_PetMenuAction>(
            icon: _isFetchingPostMortem
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: AppColors.textPrimary,
                    ),
                  )
                : const Icon(Icons.more_vert, color: AppColors.textPrimary),
            onSelected: (action) {
              switch (action) {
                case _PetMenuAction.fetchPostMortem:
                  _fetchPostMortem();
                  break;
                case _PetMenuAction.viewSavedPostMortem:
                  _viewSavedPostMortems();
                  break;
                case _PetMenuAction.firmwareUpdate:
                  _openFirmwareUpdate();
                  break;
              }
            },
            itemBuilder: (_) => [
              // Post-mortem (#26 forensics) is an engineering surface —
              // useful on the bench, noisy and confusing in a real user's
              // menu. Gated to the dev flavor; tech-support flows that
              // want a "Send logs" path on prod should be rebuilt with
              // user-friendly framing rather than re-exposing this.
              if (AppEnv.current.isDev) ...const [
                PopupMenuItem(
                  value: _PetMenuAction.fetchPostMortem,
                  child: ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: Icon(Icons.bug_report_outlined),
                    title: Text('Get tag logs'),
                    subtitle: Text('Pull post-mortem from the tag now'),
                  ),
                ),
                PopupMenuItem(
                  value: _PetMenuAction.viewSavedPostMortem,
                  child: ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: Icon(Icons.history_rounded),
                    title: Text('Saved logs'),
                    subtitle: Text('Open a previously fetched log'),
                  ),
                ),
              ),
              PopupMenuItem(
                value: _PetMenuAction.firmwareUpdate,
                child: ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(Icons.system_update_alt_rounded),
                  title: Text('Firmware update'),
                  subtitle: Text('Flash a new image to the tag (OTA)'),
                ),
              ),
            ],
          ),
          Padding(
            padding: const EdgeInsets.only(right: UiConfig.paddingLarge),
            child: Center(child: _BatteryPill(percentage: _batteryPercentage)),
          ),
        ],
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
                padding: UiInsets.petDetailHero,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    DayHeaderStrip(
                      selectedDate: _displayDate,
                      onDateChanged: _onDateChanged,
                      enabled: !_isLoadingDate,
                    ),

                    const SizedBox(
                      height: UiConfig.paddingLarge - UiConfig.paddingXSmall,
                    ),
                    _ActivityIndexHero(
                      pet: _pet,
                      activityIndex: _dayActivityIndex,
                      syncedHourCount: _todayActivities.length,
                      hasData: _todayActivities.isNotEmpty,
                      onEditTap: _editPetProfile,
                    ),

                    const SizedBox(height: UiConfig.paddingMedium),
                    DailyGoalCard(
                      activeMinutes: _sumMinutes((a) => a.activeSec),
                      restMinutes: _sumMinutes((a) => a.restSec),
                      petType: _pet.petType,
                    ),

                    const SizedBox(
                      height: UiConfig.paddingLarge - UiConfig.paddingXSmall,
                    ),
                    Text(
                      'Activity Rhythm',
                      style: AppTextStyles.bodyLarge.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: UiConfig.paddingSmall),
                    ActivityRhythmChart(
                      // Day view: always the selected calendar day only — never a
                      // global "last 24 rows" mix (that made the chart change
                      // after date navigation).
                      // Night view: hours 18–23 from the selected day, hours
                      // 00–05 from the next day (#64), so "the night of D"
                      // means evening D → morning D+1 as the user expects.
                      hourlyData: _todayActivities,
                      nextDayHourlyData: _nextDayActivities,
                      displayDate: _displayDate,
                      initialView: ActivityRhythmChart.defaultViewForNow(),
                      height: 180,
                      petType: _pet.petType,
                    ),
                  ],
                ),
              ),
            ),
    );
  }
}

/// Hero element: avatar wrapped by an arc-fill ring whose progress = the
/// canonical day-level Motion Index (0..100). Score number + label sit
/// directly under the ring so identity, visual score, and numeric score
/// share one composition.
class _ActivityIndexHero extends StatelessWidget {
  final Pet pet;
  final int activityIndex;
  final int syncedHourCount;
  final bool hasData;
  final VoidCallback onEditTap;

  const _ActivityIndexHero({
    required this.pet,
    required this.activityIndex,
    required this.syncedHourCount,
    required this.hasData,
    required this.onEditTap,
  });

  static Future<void> _showMotionIndexHelp(BuildContext context) {
    return showDialog<void>(
      context: context,
      builder: (ctx) {
        return AlertDialog(
          backgroundColor: AppColors.card,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(UiConfig.radiusLarge),
          ),
          title: Row(
            children: [
              const Icon(
                Icons.show_chart,
                color: AppColors.activityIndex,
                size: UiConfig.iconLarge,
              ),
              const SizedBox(width: UiConfig.paddingSmall),
              Expanded(
                child: Text(
                  'Motion Index',
                  style: AppTextStyles.appBarTitle.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
          content: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  'Motion Index is a simple daily movement score for your pet. Lower means a calmer day. Higher means more movement.',
                  style: AppTextStyles.bodyMedium.copyWith(height: 1.45),
                ),
                const SizedBox(height: UiConfig.paddingMedium),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(UiConfig.paddingButtonVertical),
                  decoration: BoxDecoration(
                    color: AppColors.surface,
                    borderRadius: BorderRadius.circular(UiConfig.radiusMedium),
                    border: Border.all(color: AppColors.divider),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Example: 50',
                        style: AppTextStyles.bodyMedium.copyWith(
                          fontWeight: FontWeight.w700,
                          color: AppColors.activityIndex,
                        ),
                      ),
                      const SizedBox(height: UiConfig.paddingSlim),
                      Text(
                        'Your pet had a balanced day: about half moving and '
                        'half resting.',
                        style: AppTextStyles.bodyMedium.copyWith(height: 1.45),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: Text(
                'Got it',
                style: AppTextStyles.bodyLarge.copyWith(
                  fontWeight: FontWeight.w600,
                  color: AppColors.primary,
                ),
              ),
            ),
          ],
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ProfilePhotoRing(
            imagePath: pet.imagePath,
            fallbackText: pet.petName,
            size: 132,
            ringWidth: 8,
            progress: hasData ? activityIndex / 100.0 : 0.0,
            progressColor: AppColors.activityIndex,
            onEditTap: onEditTap,
          ),
          const SizedBox(height: 12),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              Text(
                hasData ? '$activityIndex' : '...',
                style: AppTextStyles.metric,
              ),
              const SizedBox(width: 4),
              const Text('/ 100', style: AppTextStyles.metricCaption),
            ],
          ),
          const SizedBox(height: 2),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              const Text('Motion Index', style: AppTextStyles.label),
              IconButton(
                tooltip: 'What is Motion Index?',
                onPressed: () => _showMotionIndexHelp(context),
                padding: const EdgeInsets.only(left: UiConfig.paddingMicro),
                visualDensity: VisualDensity.compact,
                constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
                style: IconButton.styleFrom(
                  foregroundColor: AppColors.textMuted,
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
                icon: const Icon(Icons.help_outline, size: UiConfig.iconMedium),
              ),
            ],
          ),
          const SizedBox(height: UiConfig.paddingMicro),
          Text(
            _syncedHoursLabel,
            style: AppTextStyles.bodySmall,
            textAlign: TextAlign.center,
          ),
        ],
      ),
    );
  }

  String get _syncedHoursLabel {
    if (!hasData || syncedHourCount <= 0) return 'No synced data yet';
    final unit = syncedHourCount == 1 ? 'hour' : 'hours';
    return 'Based on $syncedHourCount synced $unit';
  }
}

class _BatteryPill extends StatelessWidget {
  final int? percentage;
  const _BatteryPill({required this.percentage});

  @override
  Widget build(BuildContext context) {
    final pct = percentage;
    final unknown = pct == null;
    final low = pct != null && pct <= 20;
    final color = unknown
        ? AppColors.textMuted
        : low
        ? AppColors.error
        : AppColors.textSecondary;
    final icon = unknown
        ? Icons.battery_unknown
        : pct > 80
        ? Icons.battery_full
        : pct > 50
        ? Icons.battery_5_bar
        : pct > 20
        ? Icons.battery_3_bar
        : Icons.battery_alert;

    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: UiConfig.paddingSmall,
        vertical: UiConfig.paddingXSmall,
      ),
      decoration: BoxDecoration(
        color: low ? AppColors.errorLight : AppColors.surface,
        borderRadius: BorderRadius.circular(UiConfig.radiusMedium),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: UiConfig.iconSmall, color: color),
          const SizedBox(width: 3),
          Text(
            unknown ? '--%' : '$pct%',
            style: AppTextStyles.chipLabel.copyWith(color: color),
          ),
        ],
      ),
    );
  }
}

enum _PetMenuAction { fetchPostMortem, viewSavedPostMortem, firmwareUpdate }

/// Minimal viewer for an already-rendered .log file on disk. Used when the
/// user picks a previously-saved log: we don't keep the raw bytes around,
/// so re-rendering through the structured viewer isn't possible — instead
/// we show the saved text with a copy-to-clipboard action so it can land
/// in a bug report unchanged.
class _SavedLogTextScreen extends StatelessWidget {
  final String petName;
  final String path;
  final String text;
  const _SavedLogTextScreen({
    required this.petName,
    required this.path,
    required this.text,
  });

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        backgroundColor: AppColors.background,
        title: Text('$petName saved log', style: AppTextStyles.appBarTitle),
        actions: [
          IconButton(
            tooltip: 'Copy to clipboard',
            icon: const Icon(Icons.copy_rounded),
            onPressed: () async {
              await Clipboard.setData(ClipboardData(text: text));
              if (context.mounted) {
                AppSnackBars.showSuccess(context, 'Log copied to clipboard');
              }
            },
          ),
        ],
      ),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.all(UiConfig.paddingMedium),
            child: Text(
              path,
              style: AppTextStyles.bodySmall.copyWith(
                color: AppColors.textMuted,
              ),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          const Divider(height: 1),
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(UiConfig.paddingMedium),
              child: SelectableText(
                text,
                style: AppTextStyles.bodySmall.copyWith(
                  fontFamily: 'monospace',
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
