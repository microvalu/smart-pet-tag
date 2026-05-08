import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_blue_plus/flutter_blue_plus.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:smart_pet_tag/config/app_config.dart';
import 'package:smart_pet_tag/theme/app_theme.dart';
import 'package:smart_pet_tag/services/auth_service.dart';
import 'package:smart_pet_tag/services/auto_sync_service.dart';
import 'package:smart_pet_tag/services/ble_service.dart';
import 'package:smart_pet_tag/services/storage_service.dart';
import 'package:smart_pet_tag/models/pet_model.dart';
import 'package:smart_pet_tag/widgets/app_snackbars.dart';
import 'package:smart_pet_tag/widgets/auto_sync_banner.dart';
import 'package:smart_pet_tag/widgets/add_pet_sheet.dart';
import 'package:smart_pet_tag/widgets/scan_card.dart';
import 'package:smart_pet_tag/widgets/pet_list_card.dart';
import 'package:smart_pet_tag/screens/pet_detail_screen.dart';
import 'package:smart_pet_tag/widgets/tag_connection_sheet.dart';
import 'package:smart_pet_tag/widgets/calibration_sheet.dart';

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
  // For #28: hold the scan card visible (showing "Searching…") for a short
  // grace window after an empty scan ends, so the "no tags found" flash
  // doesn't appear immediately before a successful connect.
  DateTime? _scanSessionStart;
  DateTime? _scanCardVisibleUntil;
  Timer? _scanCardHoldTimer;
  StreamSubscription<AutoSyncEvent>? _autoSyncSub;
  StreamSubscription<bool>? _connSub;
  StreamSubscription<List<ScanResult>>? _scanSub;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _loadPets();
    _setupScanListener();
    _setupAutoSyncListener();
    _setupConnectionListener();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _scanCardHoldTimer?.cancel();
    _autoSyncSub?.cancel();
    _connSub?.cancel();
    _scanSub?.cancel();
    super.dispose();
  }

  void _setupConnectionListener() {
    _connSub = widget.bleService.connectionStateStream.listen((_) {
      if (mounted) setState(() {});
    });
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
    _scanSub?.cancel();
    _scanSub = widget.bleService.scanResultsStream.listen((results) {
      if (mounted) {
        setState(() {
          _scanResults = results;
          if (results.isNotEmpty) {
            // Real results arrived; drop any pending "Searching…" hold.
            _scanCardHoldTimer?.cancel();
            _scanCardVisibleUntil = null;
          }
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
      if (!mounted) return;
      final syncTimes = <int, DateTime?>{};

      for (final pet in pets) {
        if (!mounted) return;
        if (pet.id != null) {
          syncTimes[pet.id!] = await widget.storageService.getLastSyncTime(
            pet.id!,
          );
        }
      }

      if (!mounted) return;
      setState(() {
        _pets = pets;
        _lastSyncTimes = syncTimes;
        _isLoading = false;
      });
    } catch (_) {
      if (mounted) setState(() => _isLoading = false);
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
      if (mounted) AppSnackBars.showError(context, 'Please turn on Bluetooth');
      return;
    }

    _scanCardHoldTimer?.cancel();
    _scanCardVisibleUntil = null;

    setState(() {
      _isScanning = true;
      _scanResults = [];
      _scanSessionStart = DateTime.now();
    });

    try {
      await widget.bleService.startScan();
      await Future<void>.delayed(BleConfig.scanTimeout);
    } catch (e) {
      if (mounted) AppSnackBars.showError(context, 'Scan error: $e');
    } finally {
      if (mounted) {
        // If the scan ended with no results, briefly hold the card on
        // "Searching…" before the card collapses — this absorbs the moment
        // when a tag is about to connect via the connection callback.
        final empty = _scanResults.isEmpty;
        _scanCardHoldTimer?.cancel();
        if (empty) {
          _scanCardVisibleUntil = DateTime.now().add(
            BleConfig.scanEmptyStateGrace,
          );
          _scanCardHoldTimer = Timer(BleConfig.scanEmptyStateGrace, () {
            if (mounted) {
              setState(() => _scanCardVisibleUntil = null);
            }
          });
        } else {
          _scanCardVisibleUntil = null;
        }
        setState(() {
          _isScanning = false;
        });
      }
    }
  }

  void _stopScan() {
    _scanCardHoldTimer?.cancel();
    _scanCardVisibleUntil = null;
    widget.bleService.stopScan();
    setState(() {
      _isScanning = false;
      _scanResults = [];
    });
  }

  bool _shouldHoldScanCardForEmpty() {
    final until = _scanCardVisibleUntil;
    return until != null && DateTime.now().isBefore(until);
  }

  Future<void> _registerNewPet(BluetoothDevice device) async {
    final tagId = device.remoteId.str;

    final existingPet = await widget.storageService.getPetByTagId(tagId);
    if (existingPet != null) {
      if (mounted) {
        AppSnackBars.showWarning(context, 'This tag is already registered');
        _navigateToPetDetail(existingPet);
      }
      return;
    }

    final tagName = device.platformName.isNotEmpty
        ? device.platformName
        : '${BleConfig.deviceNamePrefix}${tagId.substring(0, 8)}';

    if (!mounted) return;
    var newPet = await showModalBottomSheet<Pet>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (context) => AddPetSheet(
        tagId: tagId,
        tagName: tagName,
        storageService: widget.storageService,
      ),
    );

    if (newPet == null || !mounted) return;

    _stopScan();

    // Connection gate
    final connected = await TagConnectionSheet.show(
      context: context,
      tagId: tagId,
      bleService: widget.bleService,
    );

    if (connected != true || !mounted) {
      _navigateToPetDetail(newPet);
      return;
    }

    /* Clock was written during connect (_discoverAndSubscribe → syncTimeToTag).
     * Record a completed sync-history row so last-sync shows registration time,
     * not "never" until the first data download. */
    if (newPet.id != null) {
      final anchor = DateTime.now();
      await widget.storageService.logSyncHistory(
        petId: newPet.id!,
        syncStart: anchor,
        recordsSynced: 0,
        status: 'completed',
        syncEnd: anchor,
      );
    }

    // Calibration step
    final autoSync = widget.autoSyncService;
    final wasRunning = autoSync?.isRunning ?? false;
    if (wasRunning) autoSync?.stop();

    try {
      if (!mounted) return;
      final calResult = await CalibrationSheet.show(
        context: context,
        bleService: widget.bleService,
      );

      if (calResult == true && newPet.id != null) {
        final calibrated = newPet.copyWith(calibratedAt: DateTime.now());
        await widget.storageService.updatePet(calibrated);
        newPet = calibrated;
      }
    } finally {
      if (wasRunning) autoSync?.start();
    }

    if (!mounted) return;
    await WidgetsBinding.instance.endOfFrame;
    _navigateToPetDetail(newPet);
  }

  void _navigateToPetDetail(Pet pet) {
    Navigator.push<void>(
      context,
      MaterialPageRoute(
        builder: (context) => PetDetailScreen(
          pet: pet,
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
                      const SizedBox(width: UiConfig.paddingCompact),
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
                  // Scan card slides up from bottom (overlay).
                  // Held visible during the post-scan grace window even
                  // when results are empty — see #28.
                  if (_isScanning ||
                      _scanResults.isNotEmpty ||
                      _shouldHoldScanCardForEmpty())
                    _buildScanCard(),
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
      padding: const EdgeInsets.symmetric(vertical: UiConfig.paddingLarge * 2),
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
              isConnected: widget.bleService.isPetTagConnected(pet.tagId),
              onTap: () => _navigateToPetDetail(pet),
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
    return ScanCard(
      isScanning: _isScanning,
      scanResults: _scanResults,
      scanSessionStart: _scanSessionStart,
      pets: _pets,
      onStopScan: _stopScan,
      onRegisterNewPet: _registerNewPet,
      getDeviceName: _getDeviceName,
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
