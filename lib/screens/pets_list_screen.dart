import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_blue_plus/flutter_blue_plus.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:smart_pet_tag/config/app_config.dart';
import 'package:smart_pet_tag/theme/app_theme.dart';
import 'package:smart_pet_tag/services/auth_service.dart';
import 'package:smart_pet_tag/services/auto_sync_service.dart';
import 'package:smart_pet_tag/services/ble_service.dart';
import 'package:smart_pet_tag/services/storage_service.dart';
import 'package:smart_pet_tag/models/pet_model.dart';
import 'package:smart_pet_tag/widgets/auto_sync_banner.dart';
import 'package:smart_pet_tag/widgets/pet_list_card.dart';
import 'package:smart_pet_tag/screens/pet_detail_screen.dart';

/// Main screen displaying the list of registered pets.
///
/// Allows scanning for new pet tags and navigating to pet details.
class PetsListScreen extends StatefulWidget {
  final BleService bleService;
  final StorageService storageService;
  final AuthService authService;
  final AutoSyncService? autoSyncService;

  const PetsListScreen({
    required this.bleService,
    required this.storageService,
    required this.authService,
    this.autoSyncService,
    super.key,
  });

  @override
  State<PetsListScreen> createState() => _PetsListScreenState();
}

class _PetsListScreenState extends State<PetsListScreen>
    with WidgetsBindingObserver {
  List<Pet> _pets = [];
  List<ScanResult> _scanResults = [];
  Map<int, DateTime?> _lastSyncTimes = {};
  bool _isScanning = false;
  bool _isLoading = true;
  StreamSubscription<AutoSyncEvent>? _autoSyncSub;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _loadPets();
    _setupScanListener();
    _setupAutoSyncListener();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _autoSyncSub?.cancel();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final autoSync = widget.autoSyncService;
    if (autoSync == null) return;
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.inactive) {
      autoSync.stop();
    } else if (state == AppLifecycleState.resumed) {
      autoSync.start();
    }
  }

  void _setupScanListener() {
    widget.bleService.scanResultsStream.listen((results) {
      if (mounted) {
        setState(() {
          _scanResults = results;
        });
      }
    });
  }

  void _setupAutoSyncListener() {
    _autoSyncSub = widget.autoSyncService?.events.listen((event) {
      if (event.status == AutoSyncStatus.done && mounted) {
        _loadPets();
      }
    });
  }

  Future<void> _loadPets() async {
    setState(() => _isLoading = true);

    try {
      final pets = await widget.storageService.getAllPets();
      final syncTimes = <int, DateTime?>{};

      for (final pet in pets) {
        if (pet.id != null) {
          syncTimes[pet.id!] = await widget.storageService.getLastSyncTime(
            pet.id!,
          );
        }
      }

      setState(() {
        _pets = pets;
        _lastSyncTimes = syncTimes;
        _isLoading = false;
      });
    } catch (_) {
      setState(() => _isLoading = false);
    }
  }

  String _getGreeting() {
    final hour = DateTime.now().hour;
    if (hour < 12) return 'Good morning.';
    if (hour < 17) return 'Good afternoon.';
    return 'Good evening.';
  }

  String _getSubtitle() {
    if (_pets.isEmpty) return 'Add your first pet to get started.';
    if (_pets.length == 1) return 'Your pet is doing great today.';
    return 'Your pets are doing great today.';
  }

  Future<void> _requestPermissions() async {
    if (await Permission.bluetoothScan.isDenied) {
      await Permission.bluetoothScan.request();
    }
    if (await Permission.bluetoothConnect.isDenied) {
      await Permission.bluetoothConnect.request();
    }
    if (await Permission.location.isDenied) {
      await Permission.location.request();
    }
  }

  Future<void> _startScan() async {
    await _requestPermissions();

    final adapterState = await FlutterBluePlus.adapterState.first;
    if (adapterState != BluetoothAdapterState.on) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: const Text('Please turn on Bluetooth'),
            backgroundColor: AppColors.error,
            behavior: SnackBarBehavior.floating,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(UiConfig.radiusSmall),
            ),
          ),
        );
      }
      return;
    }

    setState(() {
      _isScanning = true;
      _scanResults = [];
    });

    try {
      await widget.bleService.startScan();
      await Future<void>.delayed(BleConfig.scanTimeout);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Scan error: $e'),
            backgroundColor: AppColors.error,
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    } finally {
      if (mounted) {
        setState(() {
          _isScanning = false;
        });
      }
    }
  }

  void _stopScan() {
    widget.bleService.stopScan();
    setState(() {
      _isScanning = false;
      _scanResults = [];
    });
  }

  Future<void> _registerNewPet(BluetoothDevice device) async {
    final tagId = device.remoteId.str;

    final existingPet = await widget.storageService.getPetByTagId(tagId);
    if (existingPet != null) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('This tag is already registered'),
            backgroundColor: AppColors.warning,
            behavior: SnackBarBehavior.floating,
          ),
        );
        _navigateToPetDetail(existingPet, device);
      }
      return;
    }

    final tagName = device.platformName.isNotEmpty
        ? device.platformName
        : '${BleConfig.deviceNamePrefix}${tagId.substring(0, 8)}';

    if (!mounted) return;
    final result = await showModalBottomSheet<Pet>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (context) => _AddPetSheet(
        tagId: tagId,
        tagName: tagName,
        storageService: widget.storageService,
      ),
    );

    if (result != null && mounted) {
      _stopScan();
      _navigateToPetDetail(result, device);
    }
  }

  void _navigateToPetDetail(Pet pet, BluetoothDevice? device) {
    Navigator.push<void>(
      context,
      MaterialPageRoute(
        builder: (context) => PetDetailScreen(
          pet: pet,
          device: device,
          bleService: widget.bleService,
          storageService: widget.storageService,
          autoSyncService: widget.autoSyncService,
        ),
      ),
    ).then((_) => _loadPets());
  }

  bool _needsSync(int? petId) {
    if (petId == null) return true;
    final lastSync = _lastSyncTimes[petId];
    if (lastSync == null) return true;
    return DateTime.now().difference(lastSync).inHours > 24;
  }

  void _showSettingsSheet() {
    final user = widget.authService.currentUser;
    showModalBottomSheet<void>(
      context: context,
      builder: (context) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: UiConfig.paddingMedium),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (user != null) ...[
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: UiConfig.paddingLarge,
                    vertical: UiConfig.paddingSmall,
                  ),
                  child: Row(
                    children: [
                      CircleAvatar(
                        radius: 20,
                        backgroundImage: user.photoURL != null
                            ? NetworkImage(user.photoURL!)
                            : null,
                        backgroundColor: AppColors.primaryLight,
                        child: user.photoURL == null
                            ? const Icon(
                                Icons.person,
                                color: AppColors.primaryDark,
                              )
                            : null,
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              user.displayName ?? 'User',
                              style: AppTextStyles.bodyLarge.copyWith(
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            Text(
                              user.email ?? '',
                              style: AppTextStyles.bodySmall,
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                const Divider(),
              ],
              ListTile(
                leading: const Icon(
                  Icons.logout,
                  color: AppColors.textSecondary,
                ),
                title: const Text('Sign Out'),
                onTap: () async {
                  Navigator.pop(context);
                  await widget.authService.signOut();
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      body: SafeArea(
        child: _isLoading
            ? const Center(
                child: CircularProgressIndicator(color: AppColors.primary),
              )
            : Stack(
                children: [
                  Column(
                    children: [
                      // Scrollable content
                      Expanded(
                        child: CustomScrollView(
                          slivers: [
                            _buildHeader(),
                            _buildGreeting(),
                            if (_pets.isEmpty)
                              SliverToBoxAdapter(child: _buildEmptyState())
                            else
                              _buildPetsList(),
                          ],
                        ),
                      ),
                      // Fixed bottom section with button
                      _buildAddButton(),
                    ],
                  ),
                  // Scan card slides up from bottom (overlay)
                  if (_isScanning || _scanResults.isNotEmpty) _buildScanCard(),
                  // Auto-sync banner slides down from top
                  if (widget.autoSyncService != null)
                    Positioned(
                      top: 0,
                      left: 0,
                      right: 0,
                      child: AutoSyncBanner(
                        autoSyncService: widget.autoSyncService!,
                      ),
                    ),
                ],
              ),
      ),
    );
  }

  Widget _buildHeader() {
    return SliverToBoxAdapter(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          UiConfig.paddingLarge,
          UiConfig.paddingMedium,
          UiConfig.paddingLarge,
          0,
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            const Text('MyPack', style: AppTextStyles.heading1),
            IconButton(
              icon: const Icon(
                Icons.settings_outlined,
                color: AppColors.textSecondary,
              ),
              onPressed: _showSettingsSheet,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildGreeting() {
    return SliverToBoxAdapter(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          UiConfig.paddingLarge,
          UiConfig.paddingLarge,
          UiConfig.paddingLarge,
          0,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(_getGreeting(), style: AppTextStyles.heading2),
            const SizedBox(height: 4),
            Text(_getSubtitle(), style: AppTextStyles.bodyMedium),
          ],
        ),
      ),
    );
  }

  Widget _buildEmptyState() {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 48),
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: UiConfig.photoLarge,
              height: UiConfig.photoLarge,
              decoration: const BoxDecoration(
                color: AppColors.primaryLight,
                shape: BoxShape.circle,
              ),
              child: const Icon(Icons.pets, size: 56, color: AppColors.primary),
            ),
            const SizedBox(height: UiConfig.paddingLarge),
            const Text('No pets yet', style: AppTextStyles.heading3),
            const SizedBox(height: UiConfig.paddingSmall),
            Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: UiConfig.paddingXLarge,
              ),
              child: Text(
                'Tap the button below to scan\nfor a pet tag and get started',
                textAlign: TextAlign.center,
                style: AppTextStyles.bodyMedium.copyWith(height: 1.4),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildPetsList() {
    return SliverPadding(
      padding: const EdgeInsets.fromLTRB(
        UiConfig.paddingLarge,
        UiConfig.paddingLarge,
        UiConfig.paddingLarge,
        UiConfig.paddingMedium,
      ),
      sliver: SliverList(
        delegate: SliverChildBuilderDelegate((context, index) {
          final pet = _pets[index];
          return Padding(
            padding: const EdgeInsets.only(bottom: UiConfig.paddingMedium),
            child: PetListCard(
              pet: pet,
              lastSyncTime: _lastSyncTimes[pet.id],
              needsSync: _needsSync(pet.id),
              onTap: () => _navigateToPetDetail(pet, null),
            ),
          );
        }, childCount: _pets.length),
      ),
    );
  }

  Widget _buildAddButton() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        UiConfig.paddingLarge,
        UiConfig.paddingSmall,
        UiConfig.paddingLarge,
        UiConfig.paddingMedium,
      ),
      child: AddTagButton(onTap: _startScan, isScanning: _isScanning),
    );
  }

  Widget _buildScanCard() {
    // Fixed height for the scan card
    const cardHeight = 280.0;

    return AnimatedPositioned(
      duration: const Duration(milliseconds: 300),
      curve: Curves.easeOutCubic,
      bottom: (_isScanning || _scanResults.isNotEmpty) ? 0 : -cardHeight,
      left: 0,
      right: 0,
      height: cardHeight,
      child: Container(
        margin: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        decoration: BoxDecoration(
          color: AppColors.card,
          borderRadius: BorderRadius.circular(UiConfig.radiusXLarge),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withOpacity(0.15),
              blurRadius: 20,
              offset: const Offset(0, -4),
            ),
          ],
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            // Header
            Container(
              padding: const EdgeInsets.symmetric(
                horizontal: UiConfig.paddingLarge,
                vertical: UiConfig.paddingMedium,
              ),
              child: Row(
                children: [
                  SizedBox(
                    width: UiConfig.iconMedium,
                    height: UiConfig.iconMedium,
                    child: _isScanning
                        ? const CircularProgressIndicator(
                            strokeWidth: 2,
                            color: AppColors.primary,
                          )
                        : const Icon(
                            Icons.bluetooth_searching,
                            color: AppColors.primary,
                            size: 20,
                          ),
                  ),
                  const SizedBox(width: UiConfig.paddingMedium),
                  Expanded(
                    child: Text(
                      _isScanning
                          ? 'Scanning for tags...'
                          : _scanResults.isEmpty
                          ? 'No tags found'
                          : '${_scanResults.length} tag${_scanResults.length > 1 ? 's' : ''} found',
                      style: AppTextStyles.heading3,
                    ),
                  ),
                ],
              ),
            ),
            const Divider(height: 1),
            // Content area – padding so tag cards don’t sit on the header line
            Expanded(
              child: Padding(
                padding: const EdgeInsets.only(top: 12),
                child: _scanResults.isEmpty
                    ? _buildEmptyScanState()
                    : _buildScanResultsList(),
              ),
            ),
            // Cancel button
            Padding(
              padding: const EdgeInsets.all(UiConfig.paddingLarge),
              child: SizedBox(
                width: double.infinity,
                child: OutlinedButton(
                  onPressed: _stopScan,
                  style: OutlinedButton.styleFrom(
                    foregroundColor: AppColors.textSecondary,
                    side: const BorderSide(color: AppColors.divider),
                    padding: const EdgeInsets.symmetric(vertical: 14),
                  ),
                  child: const Text('Cancel'),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildEmptyScanState() {
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(
            Icons.bluetooth_searching,
            size: 40,
            color: AppColors.textMuted.withOpacity(0.5),
          ),
          const SizedBox(height: UiConfig.paddingSmall),
          const Text(
            'Looking for nearby tags...',
            style: AppTextStyles.bodyMedium,
          ),
        ],
      ),
    );
  }

  Widget _buildScanResultsList() {
    return ListView.builder(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.symmetric(horizontal: UiConfig.paddingLarge),
      itemCount: _scanResults.length,
      itemBuilder: (context, index) =>
          _buildScanResultCard(_scanResults[index]),
    );
  }

  Widget _buildScanResultCard(ScanResult result) {
    final deviceId = result.device.remoteId.str;
    final deviceName = _getDeviceName(result);
    final isRegistered = _pets.any((pet) => pet.tagId == deviceId);

    return GestureDetector(
      onTap: () => _registerNewPet(result.device),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final hasBoundedHeight = constraints.maxHeight.isFinite;
          return Container(
            width: 120,
            height: hasBoundedHeight ? constraints.maxHeight : null,
            margin: const EdgeInsets.only(right: UiConfig.paddingMedium),
            padding: const EdgeInsets.symmetric(
              horizontal: UiConfig.paddingSmall,
              vertical: UiConfig.paddingSmall,
            ),
            decoration: BoxDecoration(
              color: isRegistered ? AppColors.successLight : AppColors.surface,
              borderRadius: BorderRadius.circular(UiConfig.radiusLarge),
              border: Border.all(
                color: isRegistered
                    ? AppColors.success.withOpacity(0.3)
                    : AppColors.divider,
              ),
            ),
            child: Column(
              mainAxisSize: hasBoundedHeight
                  ? MainAxisSize.max
                  : MainAxisSize.min,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(
                  isRegistered ? Icons.check_circle : Icons.pets,
                  color: isRegistered ? AppColors.success : AppColors.primary,
                  size: UiConfig.iconLarge,
                ),
                const SizedBox(height: 6),
                Flexible(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Text(
                        deviceName.length > 8
                            ? '${deviceName.substring(0, 8)}...'
                            : deviceName,
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: isRegistered
                              ? AppColors.success
                              : AppColors.textPrimary,
                        ),
                        textAlign: TextAlign.center,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                      if (isRegistered) ...[
                        const SizedBox(height: 2),
                        Text(
                          'Registered',
                          style: AppTextStyles.bodySmall.copyWith(
                            color: AppColors.success,
                            fontWeight: FontWeight.w500,
                            fontSize: 10,
                          ),
                          overflow: TextOverflow.ellipsis,
                          maxLines: 1,
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  String _getDeviceName(ScanResult result) {
    final advName = result.advertisementData.advName;
    final platformName = result.device.platformName;
    final deviceId = result.device.remoteId.str;
    final cachedName = widget.bleService.getDeviceName(deviceId);

    if (cachedName?.isNotEmpty == true) return cachedName!;
    if (advName.isNotEmpty) return advName;
    if (platformName.isNotEmpty) return platformName;
    return '${BleConfig.deviceNamePrefix}${deviceId.substring(0, 6)}';
  }
}

/// Bottom sheet for setting up a new pet when adding a tag.
class _AddPetSheet extends StatefulWidget {
  final String tagId;
  final String tagName;
  final StorageService storageService;

  const _AddPetSheet({
    required this.tagId,
    required this.tagName,
    required this.storageService,
  });

  @override
  State<_AddPetSheet> createState() => _AddPetSheetState();
}

class _AddPetSheetState extends State<_AddPetSheet> {
  late TextEditingController _nameController;
  String _petType = 'dog';
  String _sex = 'male';
  XFile? _selectedImage;
  bool _isSaving = false;

  @override
  void initState() {
    super.initState();
    _nameController = TextEditingController();
  }

  @override
  void dispose() {
    _nameController.dispose();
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
    if (image != null) setState(() => _selectedImage = image);
  }

  Future<void> _takePhoto() async {
    final ImagePicker picker = ImagePicker();
    final XFile? image = await picker.pickImage(
      source: ImageSource.camera,
      maxWidth: 800,
      maxHeight: 800,
      imageQuality: 85,
    );
    if (image != null) setState(() => _selectedImage = image);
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
                color: AppColors.primary,
              ),
              title: const Text('Choose from Gallery'),
              onTap: () {
                Navigator.pop(context);
                _pickImage();
              },
            ),
            ListTile(
              leading: const Icon(Icons.camera_alt, color: AppColors.primary),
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

  Future<String?> _saveImagePermanently(XFile image, int petId) async {
    final appDir = await getApplicationDocumentsDirectory();
    final imagesDir = Directory(p.join(appDir.path, 'pet_images'));
    if (!await imagesDir.exists()) {
      await imagesDir.create(recursive: true);
    }
    final ext = p.extension(image.name);
    final extension = ext.isNotEmpty ? ext : p.extension(image.path);
    final fileName =
        'pet_${petId}_${DateTime.now().millisecondsSinceEpoch}${extension.isEmpty ? '.jpg' : extension}';
    final permanentPath = p.join(imagesDir.path, fileName);
    final bytes = await image.readAsBytes();
    await File(permanentPath).writeAsBytes(bytes);
    return permanentPath;
  }

  Future<void> _save() async {
    final name = _nameController.text.trim();
    if (name.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Please enter a pet name'),
          backgroundColor: AppColors.error,
          behavior: SnackBarBehavior.floating,
        ),
      );
      return;
    }

    setState(() => _isSaving = true);
    try {
      final newPet = Pet(
        tagId: widget.tagId,
        petName: name,
        tagName: widget.tagName,
        petType: _petType,
        sex: _sex,
      );
      var savedPet = await widget.storageService.createPet(newPet);

      if (_selectedImage != null && savedPet.id != null) {
        final imagePath = await _saveImagePermanently(
          _selectedImage!,
          savedPet.id!,
        );
        savedPet = savedPet.copyWith(imagePath: imagePath);
        await widget.storageService.updatePet(savedPet);
      }

      if (mounted) {
        Navigator.pop(context, savedPet);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('${savedPet.petName} added!'),
            backgroundColor: AppColors.success,
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Error: $e'),
            backgroundColor: AppColors.error,
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _isSaving = false);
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
            const Text(
              'Set up your pet',
              style: TextStyle(
                fontSize: 22,
                fontWeight: FontWeight.bold,
                color: AppColors.textPrimary,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              'Tag: ${widget.tagName}',
              style: const TextStyle(fontSize: 14, color: AppColors.textMuted),
            ),
            const SizedBox(height: 24),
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
                          : null,
                      child: _selectedImage == null
                          ? const Icon(
                              Icons.add_a_photo,
                              size: 40,
                              color: AppColors.primary,
                            )
                          : null,
                    ),
                    Positioned(
                      right: 0,
                      bottom: 0,
                      child: Container(
                        padding: const EdgeInsets.all(6),
                        decoration: const BoxDecoration(
                          color: AppColors.primary,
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
                fillColor: AppColors.surface,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: BorderSide.none,
                ),
              ),
            ),
            const SizedBox(height: 16),
            const Text(
              'Pet type',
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
                  child: _TypeChip(
                    label: 'Dog',
                    icon: Icons.pets,
                    isSelected: _petType == 'dog',
                    onTap: () => setState(() => _petType = 'dog'),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: _TypeChip(
                    label: 'Cat',
                    icon: Icons.pets,
                    isSelected: _petType == 'cat',
                    onTap: () => setState(() => _petType = 'cat'),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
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
                  child: _TypeChip(
                    label: 'Male',
                    icon: Icons.male,
                    isSelected: _sex == 'male',
                    onTap: () => setState(() => _sex = 'male'),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: _TypeChip(
                    label: 'Female',
                    icon: Icons.female,
                    isSelected: _sex == 'female',
                    onTap: () => setState(() => _sex = 'female'),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 24),
            SizedBox(
              width: double.infinity,
              child: ElevatedButton(
                onPressed: _isSaving ? null : _save,
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.primary,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                child: _isSaving
                    ? const SizedBox(
                        height: 20,
                        width: 20,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.white,
                        ),
                      )
                    : const Text('Add Pet'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _TypeChip extends StatelessWidget {
  final String label;
  final IconData icon;
  final bool isSelected;
  final VoidCallback onTap;

  const _TypeChip({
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
          color: isSelected ? AppColors.primaryLight : AppColors.surface,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: isSelected ? AppColors.primary : Colors.transparent,
            width: 2,
          ),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              icon,
              size: 20,
              color: isSelected ? AppColors.primary : AppColors.textMuted,
            ),
            const SizedBox(width: 8),
            Text(
              label,
              style: TextStyle(
                fontWeight: FontWeight.w500,
                color: isSelected ? AppColors.primary : AppColors.textSecondary,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
