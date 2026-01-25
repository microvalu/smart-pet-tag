import 'package:flutter/material.dart';
import 'package:flutter_blue_plus/flutter_blue_plus.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:smart_pet_tag/core/config/app_config.dart';
import 'package:smart_pet_tag/core/theme/app_theme.dart';
import 'package:smart_pet_tag/services/ble_service.dart';
import 'package:smart_pet_tag/services/storage_service.dart';
import 'package:smart_pet_tag/models/pet_model.dart';
import 'package:smart_pet_tag/widgets/pet_list_card.dart';
import 'package:smart_pet_tag/screens/pet_detail_screen.dart';

/// Main screen displaying the list of registered pets.
///
/// Allows scanning for new pet tags and navigating to pet details.
class PetsListScreen extends StatefulWidget {
  final BleService bleService;
  final StorageService storageService;

  const PetsListScreen({
    required this.bleService,
    required this.storageService,
    super.key,
  });

  @override
  State<PetsListScreen> createState() => _PetsListScreenState();
}

class _PetsListScreenState extends State<PetsListScreen> {
  List<Pet> _pets = [];
  List<ScanResult> _scanResults = [];
  Map<int, DateTime?> _lastSyncTimes = {};
  bool _isScanning = false;
  bool _isLoading = true;

  @override
  void initState() {
    super.initState();
    _loadPets();
    _setupScanListener();
  }

  void _setupScanListener() {
    widget.bleService.scanResultsStream.listen((results) {
      if (mounted) setState(() => _scanResults = results);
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

    _showScanBottomSheet();

    try {
      await widget.bleService.startScan();
      await Future.delayed(BleConfig.scanTimeout);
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
      if (mounted) setState(() => _isScanning = false);
    }
  }

  void _showScanBottomSheet() {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      isDismissible: true,
      builder: (context) => _ScanBottomSheet(
        scanResults: _scanResults,
        bleService: widget.bleService,
        pets: _pets,
        onDeviceSelected: (device) {
          Navigator.pop(context);
          _registerNewPet(device);
        },
        scanResultsStream: widget.bleService.scanResultsStream,
      ),
    );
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

    final newPet = Pet(tagId: tagId, petName: 'New Pet', tagName: tagName);

    try {
      final savedPet = await widget.storageService.createPet(newPet);
      if (mounted) _navigateToPetDetail(savedPet, device);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Error creating pet: $e'),
            backgroundColor: AppColors.error,
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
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

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      body: SafeArea(
        child: _isLoading
            ? const Center(
                child: CircularProgressIndicator(color: AppColors.primary),
              )
            : CustomScrollView(
                slivers: [
                  _buildHeader(),
                  _buildGreeting(),
                  if (_pets.isEmpty)
                    SliverFillRemaining(
                      hasScrollBody: false,
                      child: _buildEmptyState(),
                    )
                  else
                    _buildPetsList(),
                  _buildAddButton(),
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
            const Text('My Pack', style: AppTextStyles.heading1),
            IconButton(
              icon: const Icon(
                Icons.settings_outlined,
                color: AppColors.textSecondary,
              ),
              onPressed: () {},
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
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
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
          const SizedBox(height: 100),
        ],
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
    return SliverToBoxAdapter(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          UiConfig.paddingLarge,
          UiConfig.paddingSmall,
          UiConfig.paddingLarge,
          UiConfig.paddingXLarge,
        ),
        child: AddTagButton(onTap: _startScan, isScanning: _isScanning),
      ),
    );
  }
}

/// Bottom sheet displaying BLE scan results.
class _ScanBottomSheet extends StatefulWidget {
  final List<ScanResult> scanResults;
  final BleService bleService;
  final List<Pet> pets;
  final void Function(BluetoothDevice) onDeviceSelected;
  final Stream<List<ScanResult>> scanResultsStream;

  const _ScanBottomSheet({
    required this.scanResults,
    required this.bleService,
    required this.pets,
    required this.onDeviceSelected,
    required this.scanResultsStream,
  });

  @override
  State<_ScanBottomSheet> createState() => _ScanBottomSheetState();
}

class _ScanBottomSheetState extends State<_ScanBottomSheet> {
  List<ScanResult> _results = [];

  @override
  void initState() {
    super.initState();
    _results = widget.scanResults;
    widget.scanResultsStream.listen((results) {
      if (mounted) setState(() => _results = results);
    });
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(top: 100),
      decoration: const BoxDecoration(
        color: AppColors.card,
        borderRadius: BorderRadius.vertical(
          top: Radius.circular(UiConfig.radiusXLarge),
        ),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const SizedBox(height: UiConfig.paddingMedium),
          Container(
            width: 40,
            height: 4,
            decoration: BoxDecoration(
              color: AppColors.divider,
              borderRadius: BorderRadius.circular(2),
            ),
          ),
          const SizedBox(height: UiConfig.paddingMedium),
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: UiConfig.paddingLarge),
            child: Row(
              children: [
                SizedBox(
                  width: UiConfig.iconMedium,
                  height: UiConfig.iconMedium,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: AppColors.primary,
                  ),
                ),
                SizedBox(width: UiConfig.paddingMedium),
                Text('Scanning for tags...', style: AppTextStyles.heading3),
              ],
            ),
          ),
          const SizedBox(height: UiConfig.paddingLarge),
          SizedBox(
            height: 140,
            child: _results.isEmpty ? _buildEmptyState() : _buildResultsList(),
          ),
          const SizedBox(height: UiConfig.paddingLarge),
          Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: UiConfig.paddingLarge,
            ),
            child: SizedBox(
              width: double.infinity,
              child: OutlinedButton(
                onPressed: () => Navigator.pop(context),
                style: OutlinedButton.styleFrom(
                  foregroundColor: AppColors.textSecondary,
                  side: const BorderSide(color: AppColors.divider),
                  padding: const EdgeInsets.symmetric(vertical: 14),
                ),
                child: const Text('Cancel'),
              ),
            ),
          ),
          SizedBox(height: MediaQuery.of(context).padding.bottom + 24),
        ],
      ),
    );
  }

  Widget _buildEmptyState() {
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

  Widget _buildResultsList() {
    return ListView.builder(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.symmetric(horizontal: UiConfig.paddingLarge),
      itemCount: _results.length,
      itemBuilder: (context, index) => _buildScanResultCard(_results[index]),
    );
  }

  Widget _buildScanResultCard(ScanResult result) {
    final deviceId = result.device.remoteId.str;
    final deviceName = _getDeviceName(result);
    final isRegistered = widget.pets.any((pet) => pet.tagId == deviceId);

    return GestureDetector(
      onTap: () => widget.onDeviceSelected(result.device),
      child: Container(
        width: 110,
        margin: const EdgeInsets.only(right: UiConfig.paddingMedium),
        padding: const EdgeInsets.all(UiConfig.paddingMedium),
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
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              isRegistered ? Icons.check_circle : Icons.pets,
              color: isRegistered ? AppColors.success : AppColors.primary,
              size: UiConfig.iconXLarge,
            ),
            const SizedBox(height: UiConfig.paddingMedium),
            Text(
              deviceName,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: isRegistered ? AppColors.success : AppColors.textPrimary,
              ),
              textAlign: TextAlign.center,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
            if (isRegistered)
              const Padding(
                padding: EdgeInsets.only(top: 4),
                child: Text('Registered', style: AppTextStyles.bodySmall),
              ),
          ],
        ),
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
