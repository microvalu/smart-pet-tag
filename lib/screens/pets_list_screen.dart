import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_blue_plus/flutter_blue_plus.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:smart_pet_tag/config/app_config.dart';
import 'package:smart_pet_tag/theme/app_theme.dart';
import 'package:smart_pet_tag/services/auth_service.dart';
import 'package:smart_pet_tag/services/ble_service.dart';
import 'package:smart_pet_tag/models/firmware_release.dart';
import 'package:smart_pet_tag/services/firmware_channel_service.dart';
import 'package:smart_pet_tag/services/firmware_release_service.dart';
import 'package:smart_pet_tag/services/firmware_release_source.dart';
import 'package:smart_pet_tag/services/firmware_version_cache_service.dart';
import 'package:smart_pet_tag/services/storage_service.dart';
import 'package:smart_pet_tag/models/pet_model.dart';
import 'package:smart_pet_tag/widgets/app_snackbars.dart';
import 'package:smart_pet_tag/widgets/add_pet_sheet.dart';
import 'package:smart_pet_tag/widgets/scan_card.dart';
import 'package:smart_pet_tag/widgets/pet_list_card.dart';
import 'package:smart_pet_tag/screens/firmware_update_screen.dart';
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
  final FirmwareVersionCacheService cacheService;

  const PetsListScreen({
    required this.bleService,
    required this.storageService,
    required this.authService,
    required this.cacheService,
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
  StreamSubscription<bool>? _connSub;
  StreamSubscription<List<ScanResult>>? _scanSub;

  // OTA: pets whose cached firmware version differs from — OR is unknown
  // relative to — the latest Firestore manifest. A pet with no cached
  // version is treated as potentially stale so the CTA can appear before
  // the user has ever connected the tag; the OTA screen will read DIS and
  // bail out gracefully if the tag turns out to already be current.
  List<Pet> _stalePets = [];
  bool get _updateAvailable => _stalePets.isNotEmpty;

  // Latest release surfaced by the manifest (or null if the fetch hasn't
  // succeeded yet / failed). Used to label the "Software update" tile in
  // the settings sheet with the available version.
  FirmwareRelease? _latestRelease;

  // Channel + release services are reused across the settings tap and the
  // home-screen CTA. Constructed lazily so app start isn't blocked.
  late final FirmwareChannelService _channelService = FirmwareChannelService();
  late final FirmwareReleaseService _releaseService = FirmwareReleaseService(
    source: FirebaseFirmwareReleaseSource(),
    channelService: _channelService,
  );

  @override
  void initState() {
    super.initState();
    _loadPets();
    _setupScanListener();
    _setupConnectionListener();
  }

  @override
  void dispose() {
    _connSub?.cancel();
    _scanSub?.cancel();
    super.dispose();
  }

  void _setupConnectionListener() {
    _connSub = widget.bleService.connectionStateStream.listen((_) {
      if (mounted) setState(() {});
    });
  }

  void _setupScanListener() {
    _scanSub?.cancel();
    _scanSub = widget.bleService.scanResultsStream.listen((results) {
      if (mounted) {
        setState(() {
          _scanResults = results;
        });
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
      // Re-evaluate after pets are in place; failures (offline, etc.) are
      // benign — we simply don't surface a CTA in that case.
      unawaited(_refreshUpdateAvailable());
    } catch (_) {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  /// Fetches the latest manifest for the active channel and cross-checks
  /// every registered pet's cached firmware version against it. Pets without
  /// any cached version are *also* treated as stale so the CTA surfaces
  /// before the user has ever connected the tag — we can't confirm staleness
  /// until DIS is read, but assuming staleness is the safer default (the OTA
  /// screen reads DIS on entry and degrades to "already up to date" if the
  /// guess was wrong).
  Future<void> _refreshUpdateAvailable() async {
    try {
      final release = await _releaseService.fetchLatest();
      final cached = await widget.cacheService.getAll();
      if (!mounted) return;
      final stale = <Pet>[];
      if (release != null) {
        for (final pet in _pets) {
          final v = cached[pet.tagId];
          if (v == null || v != release.version) stale.add(pet);
        }
      }
      setState(() {
        _stalePets = stale;
        _latestRelease = release;
      });
    } catch (_) {
      // Offline / Firestore unreachable: don't pollute the UI with errors.
      // The CTA simply won't appear until the next refresh succeeds.
    }
  }

  /// Opens the OTA flow. Picks the first stale pet when one exists; falls
  /// back to the only registered pet when there's exactly one. No-op when
  /// neither applies (button is hidden in that case).
  Future<void> _openFirmwareUpdate() async {
    final Pet? pet = _stalePets.isNotEmpty
        ? _stalePets.first
        : (_pets.length == 1 ? _pets.first : null);
    if (pet == null) {
      AppSnackBars.showError(context, 'No tag to update.');
      return;
    }
    await Navigator.of(context).push(
      MaterialPageRoute<bool>(
        builder: (_) => FirmwareUpdateScreen(
          bleService: widget.bleService,
          channelService: _channelService,
          releaseService: _releaseService,
          tagId: pet.tagId,
        ),
      ),
    );
    // Refresh on return: the user may have just installed an update, which
    // would have flipped the cached version through the stream subscription
    // wired in `main.dart`.
    if (mounted) unawaited(_refreshUpdateAvailable());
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
    if (!mounted) return;
    if (adapterState != BluetoothAdapterState.on) {
      AppSnackBars.showError(context, 'Please turn on Bluetooth');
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
      if (mounted) AppSnackBars.showError(context, 'Scan error: $e');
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
                  Icons.system_update_alt_rounded,
                  color: AppColors.textSecondary,
                ),
                title: const Text('Software update'),
                subtitle: _latestRelease != null
                    ? Text(
                        _updateAvailable
                            ? 'Version ${_latestRelease!.version} available'
                            : 'Up to date · ${_latestRelease!.version}',
                        style: AppTextStyles.bodySmall,
                      )
                    : null,
                trailing: _updateAvailable
                    ? Container(
                        width: 8,
                        height: 8,
                        decoration: const BoxDecoration(
                          color: AppColors.primary,
                          shape: BoxShape.circle,
                        ),
                      )
                    : null,
                onTap: () {
                  Navigator.pop(context);
                  _openFirmwareUpdate();
                },
              ),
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
      child: _updateAvailable
          ? SoftwareUpdateButton(onTap: _openFirmwareUpdate)
          : AddTagButton(onTap: _startScan, isScanning: _isScanning),
    );
  }

  Widget _buildScanCard() {
    return ScanCard(
      isScanning: _isScanning,
      scanResults: _scanResults,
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
