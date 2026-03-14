import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_blue_plus/flutter_blue_plus.dart';
import 'package:image_picker/image_picker.dart';
import 'package:intl/intl.dart';
import 'package:path_provider/path_provider.dart';
import 'package:path/path.dart' as p;
import 'package:smart_pet_tag/theme/app_theme.dart';
import 'package:smart_pet_tag/services/ble_service.dart';
import 'package:smart_pet_tag/services/storage_service.dart';
import 'package:smart_pet_tag/services/auto_sync_service.dart';
import 'package:smart_pet_tag/models/pet_model.dart';
import 'package:smart_pet_tag/models/activity_hour.dart';
import 'package:smart_pet_tag/widgets/profile_photo_ring.dart';
import 'package:smart_pet_tag/widgets/daily_goal_card.dart';
import 'package:smart_pet_tag/widgets/activity_rhythm_chart.dart';
import 'package:smart_pet_tag/screens/sync_screen.dart';

class PetDetailScreen extends StatefulWidget {
  final Pet pet;
  final BluetoothDevice? device;
  final BleService bleService;
  final StorageService storageService;
  final AutoSyncService? autoSyncService;

  const PetDetailScreen({
    required this.pet,
    required this.bleService,
    required this.storageService,
    super.key,
    this.device,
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
    _autoSyncSub = widget.autoSyncService?.events.listen(_onAutoSyncEvent);
    // Auto-sync when opening pet profile (silent = no banner)
    WidgetsBinding.instance.addPostFrameCallback((_) {
      widget.autoSyncService?.syncPetNow(_pet, silent: true);
    });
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

  void _goToPreviousDay() {
    if (_isLoadingDate) return;
    final prev = DateTime(
      _displayDate.year,
      _displayDate.month,
      _displayDate.day - 1,
    );
    if (prev.isBefore(DateTime(2020, 1, 1))) return;
    setState(() => _displayDate = prev);
    _loadActivitiesForDate(_displayDate);
  }

  void _goToNextDay() {
    if (_isLoadingDate) return;
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final next = DateTime(
      _displayDate.year,
      _displayDate.month,
      _displayDate.day + 1,
    );
    if (next.isAfter(today)) return;
    setState(() => _displayDate = next);
    _loadActivitiesForDate(_displayDate);
  }

  bool get _isTodaySelected {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final current = DateTime(
      _displayDate.year,
      _displayDate.month,
      _displayDate.day,
    );
    return current.isAtSameMomentAs(today);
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

    // Calculate total active time (walk + run counts as play)
    double totalActive = 0;
    for (final activity in _todayActivities) {
      totalActive += (activity.walk + activity.run);
    }

    // Assume goal is 2 hours (120 minutes) of active time per day
    // Each hour record contributes proportionally
    final totalMinutes = _todayActivities.length * 60;
    final activeMinutes = (totalActive * totalMinutes).round();

    // 120 minutes goal = 100%
    return ((activeMinutes / 120) * 100).clamp(0, 100).round();
  }

  int _calculateMinutes(double Function(ActivityHour) selector) {
    if (_todayActivities.isEmpty) return 0;
    double total = 0;
    for (final activity in _todayActivities) {
      total += selector(activity);
    }
    // Each activity record represents 1 hour, convert percentage to minutes
    return (total * 60).round();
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

  String _getDisplayDateTitle() {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final displayDay = DateTime(
      _displayDate.year,
      _displayDate.month,
      _displayDate.day,
    );

    if (displayDay == today) {
      return 'Today, ${DateFormat('MMM d').format(_displayDate)}';
    } else {
      return DateFormat('EEE, MMM d').format(_displayDate);
    }
  }

  Future<void> _syncPet() async {
    final result = await Navigator.push<bool>(
      context,
      MaterialPageRoute<bool>(
        builder: (context) => SyncScreen(
          pet: _pet,
          device: widget.device,
          bleService: widget.bleService,
          storageService: widget.storageService,
        ),
      ),
    );

    if (result == true && mounted) {
      await _loadData();
    }
  }

  Future<void> _editPetProfile() async {
    final result = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (context) => _EditProfileSheet(
        pet: _pet,
        storageService: widget.storageService,
        onSaved: (updatedPet) {
          setState(() {
            _pet = updatedPet;
          });
        },
      ),
    );

    if (result == true) {
      // Refresh pet data
      final updated = await widget.storageService.getPet(_pet.id!);
      if (updated != null && mounted) {
        setState(() {
          _pet = updated;
        });
      }
    }
  }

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
          _pet.petName,
          style: const TextStyle(
            color: AppColors.textPrimary,
            fontWeight: FontWeight.w600,
          ),
        ),
        centerTitle: true,
        actions: [
          IconButton(
            icon: const Icon(
              Icons.settings_outlined,
              color: AppColors.textSecondary,
            ),
            onPressed: () {
              // TODO: Pet settings
            },
          ),
        ],
      ),
      body: _isLoading
          ? const Center(
              child: CircularProgressIndicator(color: AppColors.primaryColor),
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
                  _goToNextDay();
                } else if (_swipeDelta > threshold) {
                  _goToPreviousDay();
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
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        IconButton(
                          icon: Icon(
                            Icons.chevron_left,
                            color:
                                (_isLoadingDate ||
                                    _displayDate.isBefore(DateTime(2020, 1, 2)))
                                ? AppColors.textMuted
                                : AppColors.primaryColor,
                          ),
                          onPressed:
                              (_isLoadingDate ||
                                  _displayDate.isBefore(DateTime(2020, 1, 2)))
                              ? null
                              : _goToPreviousDay,
                          tooltip: 'Previous day',
                        ),
                        Expanded(
                          child: Text(
                            _getDisplayDateTitle(),
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                              fontSize: 22,
                              fontWeight: FontWeight.bold,
                              color: AppColors.textPrimary,
                            ),
                          ),
                        ),
                        IconButton(
                          icon: Icon(
                            Icons.chevron_right,
                            color: (_isLoadingDate || _isTodaySelected)
                                ? AppColors.textMuted
                                : AppColors.primaryColor,
                          ),
                          onPressed: (_isLoadingDate || _isTodaySelected)
                              ? null
                              : _goToNextDay,
                          tooltip: 'Next day',
                        ),
                      ],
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

                    // Daily Goal Card
                    const SizedBox(height: 16),
                    DailyGoalCard(
                      goalPercentage: _calculateGoalPercentage(),
                      sleepMinutes: _calculateMinutes((a) => a.sleep + a.rest),
                      activeMinutes: _calculateMinutes((a) => a.walk + a.run),
                      totalSteps: _totalSteps,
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
                    ),

                    const SizedBox(height: 80),
                  ],
                ),
              ),
            ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _syncPet,
        icon: const Icon(Icons.sync, size: 22),
        label: const Text('Sync Activity Data'),
        backgroundColor: AppColors.primaryColor,
        foregroundColor: Colors.white,
      ),
    );
  }
}

/// Bottom sheet for editing pet profile
class _EditProfileSheet extends StatefulWidget {
  final Pet pet;
  final StorageService storageService;
  final void Function(Pet) onSaved;

  const _EditProfileSheet({
    required this.pet,
    required this.storageService,
    required this.onSaved,
  });

  @override
  State<_EditProfileSheet> createState() => _EditProfileSheetState();
}

class _EditProfileSheetState extends State<_EditProfileSheet> {
  late TextEditingController _nameController;
  late TextEditingController _breedController;
  String _petType = 'dog';
  String _sex = 'male';
  DateTime? _birthDate;
  XFile? _selectedImage;

  @override
  void initState() {
    super.initState();
    _nameController = TextEditingController(text: widget.pet.petName);
    _breedController = TextEditingController();
    _petType = widget.pet.petType ?? 'dog';
    _sex = widget.pet.sex ?? 'male';
  }

  @override
  void dispose() {
    _nameController.dispose();
    _breedController.dispose();
    super.dispose();
  }

  Future<void> _pickImage() async {
    final ImagePicker picker = ImagePicker();
    final XFile? image = await picker.pickImage(
      source: ImageSource.gallery,
      maxWidth: 800,
      maxHeight: 800,
      imageQuality: 85,
    );

    if (image != null) {
      setState(() {
        _selectedImage = image;
      });
    }
  }

  Future<void> _takePhoto() async {
    final ImagePicker picker = ImagePicker();
    final XFile? image = await picker.pickImage(
      source: ImageSource.camera,
      maxWidth: 800,
      maxHeight: 800,
      imageQuality: 85,
    );

    if (image != null) {
      setState(() {
        _selectedImage = image;
      });
    }
  }

  void _showImageOptions() {
    showModalBottomSheet<void>(
      context: context,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(
                Icons.photo_library,
                color: AppColors.primaryColor,
              ),
              title: const Text('Choose from Gallery'),
              onTap: () {
                Navigator.pop(context);
                _pickImage();
              },
            ),
            ListTile(
              leading: const Icon(
                Icons.camera_alt,
                color: AppColors.primaryColor,
              ),
              title: const Text('Take Photo'),
              onTap: () {
                Navigator.pop(context);
                _takePhoto();
              },
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _selectBirthDate() async {
    final date = await showDatePicker(
      context: context,
      initialDate:
          _birthDate ?? DateTime.now().subtract(const Duration(days: 365)),
      firstDate: DateTime.now().subtract(const Duration(days: 365 * 30)),
      lastDate: DateTime.now(),
      builder: (context, child) {
        return Theme(
          data: Theme.of(context).copyWith(
            colorScheme: const ColorScheme.light(
              primary: AppColors.primaryColor,
            ),
          ),
          child: child!,
        );
      },
    );

    if (date != null) {
      setState(() {
        _birthDate = date;
      });
    }
  }

  /// Saves image to permanent app documents directory.
  /// Uses readAsBytes/writeAsBytes for reliable persistence across platforms.
  Future<String?> _saveImagePermanently(XFile image) async {
    final appDir = await getApplicationDocumentsDirectory();
    final imagesDir = Directory(p.join(appDir.path, 'pet_images'));

    if (!await imagesDir.exists()) {
      await imagesDir.create(recursive: true);
    }

    final ext = p.extension(image.name);
    final extension = ext.isNotEmpty ? ext : p.extension(image.path);
    final fileName =
        'pet_${widget.pet.id}_${DateTime.now().millisecondsSinceEpoch}${extension.isEmpty ? '.jpg' : extension}';
    final permanentPath = p.join(imagesDir.path, fileName);

    final bytes = await image.readAsBytes();
    await File(permanentPath).writeAsBytes(bytes);

    return permanentPath;
  }

  Future<void> _save() async {
    if (_nameController.text.trim().isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Pet name cannot be empty'),
          backgroundColor: AppColors.errorColor,
        ),
      );
      return;
    }

    try {
      String? newImagePath = widget.pet.imagePath;

      // If a new image was selected, save it permanently
      if (_selectedImage != null) {
        newImagePath = await _saveImagePermanently(_selectedImage!);

        // Delete old image if it exists and is different
        if (widget.pet.imagePath != null &&
            widget.pet.imagePath != newImagePath &&
            widget.pet.imagePath!.contains('pet_images')) {
          try {
            final oldFile = File(widget.pet.imagePath!);
            if (await oldFile.exists()) {
              await oldFile.delete();
            }
          } catch (_) {
            // Ignore deletion errors
          }
        }
      }

      final updatedPet = widget.pet.copyWith(
        petName: _nameController.text.trim(),
        imagePath: newImagePath,
        petType: _petType,
        sex: _sex,
      );

      await widget.storageService.updatePet(updatedPet);
      widget.onSaved(updatedPet);

      if (mounted) {
        Navigator.pop(context, true);
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Profile updated'),
            backgroundColor: AppColors.successColor,
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Error: $e'),
            backgroundColor: AppColors.errorColor,
          ),
        );
      }
    }
  }

  Future<void> _deletePet() async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete Pet'),
        content: Text(
          'Are you sure you want to delete ${widget.pet.petName}? This will also delete all activity data.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            style: TextButton.styleFrom(foregroundColor: AppColors.errorColor),
            child: const Text('Delete'),
          ),
        ],
      ),
    );

    if (confirm == true) {
      try {
        await widget.storageService.deletePet(widget.pet.id!);
        if (mounted) {
          Navigator.pop(context); // Close sheet
          Navigator.pop(context, true); // Go back to list
        }
      } catch (e) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text('Error deleting pet: $e'),
              backgroundColor: AppColors.errorColor,
            ),
          );
        }
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(top: 48),
      decoration: const BoxDecoration(
        color: AppColors.cardColor,
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      child: SingleChildScrollView(
        padding: EdgeInsets.only(
          left: 24,
          right: 24,
          top: 16,
          bottom: MediaQuery.of(context).viewInsets.bottom + 24,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            // Handle
            Center(
              child: Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: AppColors.divider,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            const SizedBox(height: 24),

            // Title
            const Text(
              'Edit Profile',
              style: TextStyle(
                fontSize: 22,
                fontWeight: FontWeight.bold,
                color: AppColors.textPrimary,
              ),
            ),
            const SizedBox(height: 24),

            // Photo
            Center(
              child: GestureDetector(
                onTap: _showImageOptions,
                child: Stack(
                  children: [
                    CircleAvatar(
                      radius: 50,
                      backgroundColor: AppColors.primaryLight,
                      backgroundImage: _selectedImage != null
                          ? FileImage(File(_selectedImage!.path))
                          : (widget.pet.imagePath != null &&
                                    File(widget.pet.imagePath!).existsSync()
                                ? FileImage(File(widget.pet.imagePath!))
                                : null),
                      child:
                          _selectedImage == null &&
                              (widget.pet.imagePath == null ||
                                  !File(widget.pet.imagePath!).existsSync())
                          ? Text(
                              widget.pet.petName.isNotEmpty
                                  ? widget.pet.petName[0].toUpperCase()
                                  : '?',
                              style: const TextStyle(
                                fontSize: 36,
                                fontWeight: FontWeight.bold,
                                color: AppColors.primaryColor,
                              ),
                            )
                          : null,
                    ),
                    Positioned(
                      right: 0,
                      bottom: 0,
                      child: Container(
                        padding: const EdgeInsets.all(6),
                        decoration: const BoxDecoration(
                          color: AppColors.primaryColor,
                          shape: BoxShape.circle,
                        ),
                        child: const Icon(
                          Icons.camera_alt,
                          size: 16,
                          color: Colors.white,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 24),

            // Name field
            const Text(
              'Name',
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w500,
                color: AppColors.textSecondary,
              ),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _nameController,
              decoration: InputDecoration(
                hintText: 'Enter pet name',
                filled: true,
                fillColor: AppColors.surfaceColor,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: BorderSide.none,
                ),
              ),
            ),
            const SizedBox(height: 16),

            // Pet type
            const Text(
              'Pet Type',
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w500,
                color: AppColors.textSecondary,
              ),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: _TypeButton(
                    label: 'Dog',
                    icon: Icons.pets,
                    isSelected: _petType == 'dog',
                    onTap: () => setState(() => _petType = 'dog'),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: _TypeButton(
                    label: 'Cat',
                    icon: Icons.pets,
                    isSelected: _petType == 'cat',
                    onTap: () => setState(() => _petType = 'cat'),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),

            // Sex
            const Text(
              'Sex',
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w500,
                color: AppColors.textSecondary,
              ),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: _TypeButton(
                    label: 'Male',
                    icon: Icons.male,
                    isSelected: _sex == 'male',
                    onTap: () => setState(() => _sex = 'male'),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: _TypeButton(
                    label: 'Female',
                    icon: Icons.female,
                    isSelected: _sex == 'female',
                    onTap: () => setState(() => _sex = 'female'),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),

            // Breed
            const Text(
              'Breed (Optional)',
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w500,
                color: AppColors.textSecondary,
              ),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _breedController,
              decoration: InputDecoration(
                hintText: 'e.g. Golden Retriever',
                filled: true,
                fillColor: AppColors.surfaceColor,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: BorderSide.none,
                ),
              ),
            ),
            const SizedBox(height: 16),

            // Birth date
            const Text(
              'Birth Date (Optional)',
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w500,
                color: AppColors.textSecondary,
              ),
            ),
            const SizedBox(height: 8),
            GestureDetector(
              onTap: _selectBirthDate,
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 14,
                ),
                decoration: BoxDecoration(
                  color: AppColors.surfaceColor,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        _birthDate != null
                            ? DateFormat('MMMM d, yyyy').format(_birthDate!)
                            : 'Select birth date',
                        style: TextStyle(
                          color: _birthDate != null
                              ? AppColors.textPrimary
                              : AppColors.textMuted,
                        ),
                      ),
                    ),
                    const Icon(
                      Icons.calendar_today,
                      color: AppColors.textMuted,
                      size: 20,
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 16),

            // Tag Name (read-only)
            const Text(
              'Tag Name',
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w500,
                color: AppColors.textSecondary,
              ),
            ),
            const SizedBox(height: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
              decoration: BoxDecoration(
                color: AppColors.surfaceColor.withOpacity(0.5),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      widget.pet.tagName,
                      style: const TextStyle(color: AppColors.textMuted),
                    ),
                  ),
                  const Icon(Icons.lock, color: AppColors.textMuted, size: 16),
                ],
              ),
            ),
            const SizedBox(height: 24),

            // Save button
            SizedBox(
              width: double.infinity,
              child: ElevatedButton(
                onPressed: _save,
                child: const Text('Save Changes'),
              ),
            ),
            const SizedBox(height: 12),

            // Delete button
            SizedBox(
              width: double.infinity,
              child: OutlinedButton(
                onPressed: _deletePet,
                style: OutlinedButton.styleFrom(
                  foregroundColor: AppColors.errorColor,
                  side: const BorderSide(color: AppColors.errorColor),
                ),
                child: const Text('Delete Pet'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _TypeButton extends StatelessWidget {
  final String label;
  final IconData icon;
  final bool isSelected;
  final VoidCallback onTap;

  const _TypeButton({
    required this.label,
    required this.icon,
    required this.isSelected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 12),
        decoration: BoxDecoration(
          color: isSelected ? AppColors.primaryLight : AppColors.surfaceColor,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: isSelected ? AppColors.primaryColor : Colors.transparent,
            width: 2,
          ),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              icon,
              size: 20,
              color: isSelected ? AppColors.primaryColor : AppColors.textMuted,
            ),
            const SizedBox(width: 8),
            Text(
              label,
              style: TextStyle(
                fontWeight: FontWeight.w500,
                color: isSelected
                    ? AppColors.primaryColor
                    : AppColors.textSecondary,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
