import 'dart:async';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:smart_pet_tag/config/app_config.dart';
import 'package:smart_pet_tag/models/firmware_release.dart';
import 'package:smart_pet_tag/services/ble_service.dart';
import 'package:smart_pet_tag/services/firmware_channel_service.dart';
import 'package:smart_pet_tag/services/firmware_release_service.dart';
import 'package:smart_pet_tag/theme/app_theme.dart';
import 'package:smart_pet_tag/widgets/app_snackbars.dart';

/// Linear state machine for the OTA flow.
///
/// Most transitions are one-way: a fresh tap re-enters [idle] and re-runs
/// the pipeline. Errors land in [error]; the user can retry from there.
enum _UpdateStage {
  /// Pre-flight: the screen was entered without an active BLE session
  /// (typical when launched from the home screen or settings sheet). Scan
  /// for the tag and connect before reading the current firmware version.
  connecting,
  idle,
  fetchingManifest,
  noUpdateAvailable,
  updateAvailable,
  downloading,
  flashing,
  verifying,
  done,
  error,
}

/// User-initiated firmware update over BLE.
///
/// Flow (prod channel, default):
///   1. Read current version from the tag via DIS Software Revision.
///   2. Pull `firmware/prod` manifest from Firestore.
///   3. If `manifest.version != current`, offer "Install". Note: this is a
///      plain string inequality, not a semver-greater-than. The dev channel
///      intentionally allows downgrades (test images, rollbacks), and the
///      prod channel relies on the publisher to monotonically bump the
///      manifest. A semver-newer guard for the prod channel is tracked as a
///      follow-up (see #73).
///   4. Download the `.zip` from Firebase Storage, sha256-verify.
///   5. Disconnect, then run Adafruit BLEDfu via `nordic_dfu`.
///   6. After reboot, reconnect and confirm the new version.
///
/// Dev channel additionally shows:
///   - A "Pick local .zip" side-load button (no Firebase round-trip).
///   - A "Refresh latest from dev channel" button.
///   - A red banner so the engineer doesn't forget which channel is active.
///
/// The dev channel itself is hidden by default. Long-pressing the version
/// label or building with `--dart-define=DEV_CHANNEL=true` reveals the
/// switch; see [FirmwareChannelService.isDevToggleVisible].
class FirmwareUpdateScreen extends StatefulWidget {
  const FirmwareUpdateScreen({
    required this.bleService,
    required this.releaseService,
    required this.channelService,
    required this.tagId,
    super.key,
  });

  final BleService bleService;
  final FirmwareReleaseService releaseService;
  final FirmwareChannelService channelService;

  /// BLE remote-id of the pet's tag (MAC string). The screen owns the
  /// connection lifecycle: if not already connected on entry, it scans by
  /// this id and connects before reading the current firmware version.
  /// `nordic_dfu` reconnects to this address after the bootloader handoff.
  final String tagId;

  @override
  State<FirmwareUpdateScreen> createState() => _FirmwareUpdateScreenState();
}

class _FirmwareUpdateScreenState extends State<FirmwareUpdateScreen> {
  _UpdateStage _stage = _UpdateStage.idle;
  String? _currentVersion;
  FirmwareRelease? _release;
  int _downloadPercent = 0;
  int _flashPercent = 0;
  String? _errorMessage;

  FirmwareChannel _channel = FirmwareChannel.prod;
  bool _devToggleVisible = false;
  StreamSubscription<DfuProgress>? _dfuSub;
  Completer<void>? _dfuCompleter;

  /// Hard cap on the DFU phase. Adafruit Bluefruit DFU at MTU 247 typically
  /// finishes a 150 KB image in well under 60 s. 5 minutes leaves plenty of
  /// headroom for retries / slow links and bounds the case where the
  /// bootloader never replies (e.g. RF death, dead battery during transfer).
  static const Duration _dfuTimeout = Duration(minutes: 5);

  @override
  void initState() {
    super.initState();
    _loadInitialState();
  }

  Future<void> _loadInitialState() async {
    final channel = await widget.channelService.currentChannel();
    final devVisible = await widget.channelService.isDevToggleVisible();
    if (!mounted) return;
    setState(() {
      _channel = channel;
      _devToggleVisible = devVisible;
    });

    // Ensure the tag is connected before we try to read its version. Entry
    // points at the home/settings level don't carry a live session, so the
    // screen owns the scan + connect step. Surfaces as the "Be near the tag"
    // stage so the user knows to keep proximity.
    if (!widget.bleService.isPetTagConnected(widget.tagId)) {
      setState(() => _stage = _UpdateStage.connecting);
      final scanResult = await widget.bleService.scanForTag(widget.tagId);
      if (!mounted) return;
      if (scanResult == null) {
        setState(() {
          _stage = _UpdateStage.error;
          _errorMessage =
              "Couldn't find the tag. Bring it close and try again.";
        });
        return;
      }
      final ok = await widget.bleService.connectToDevice(scanResult.device);
      if (!mounted) return;
      if (!ok) {
        setState(() {
          _stage = _UpdateStage.error;
          _errorMessage =
              "Couldn't connect to the tag. Bring it close and try again.";
        });
        return;
      }
    }

    final current = await widget.bleService.readSoftwareRevision();
    if (!mounted) return;
    setState(() {
      _currentVersion = current ?? 'unknown';
      _stage = _UpdateStage.idle;
    });
  }

  @override
  void dispose() {
    _dfuSub?.cancel();
    final pending = _dfuCompleter;
    if (pending != null && !pending.isCompleted) {
      // Unblock any in-flight `await _dfuCompleter.future` so the awaiter
      // doesn't hang after the screen is gone. Use completeError with a
      // synthetic disposal exception so the caller's onError path runs.
      pending.completeError(const _DfuDisposedException());
    }
    super.dispose();
  }

  // ─── User actions ──────────────────────────────────────────────────────

  Future<void> _checkForUpdate() async {
    setState(() {
      _stage = _UpdateStage.fetchingManifest;
      _errorMessage = null;
    });
    try {
      final release = await widget.releaseService.fetchLatest();
      if (!mounted) return;
      if (release == null) {
        setState(() => _stage = _UpdateStage.noUpdateAvailable);
        return;
      }
      final current = _currentVersion;
      final isNewer =
          current == null || current == 'unknown' || release.version != current;
      setState(() {
        _release = release;
        _stage = isNewer
            ? _UpdateStage.updateAvailable
            : _UpdateStage.noUpdateAvailable;
      });
    } on Object catch (e) {
      if (!mounted) return;
      setState(() {
        _stage = _UpdateStage.error;
        _errorMessage = 'Failed to fetch manifest: $e';
      });
    }
  }

  Future<void> _installRelease() async {
    final release = _release;
    if (release == null) return;
    setState(() {
      _stage = _UpdateStage.downloading;
      _downloadPercent = 0;
    });
    try {
      final zip = await widget.releaseService.downloadAndVerify(release);
      if (!mounted) return;
      setState(() {
        _downloadPercent = 100;
        _stage = _UpdateStage.flashing;
        _flashPercent = 0;
      });
      await _runDfu(zip);
    } on FirmwareIntegrityException catch (e) {
      if (!mounted) return;
      setState(() {
        _stage = _UpdateStage.error;
        _errorMessage = 'Integrity check failed: $e';
      });
    } on Object catch (e) {
      if (!mounted) return;
      setState(() {
        _stage = _UpdateStage.error;
        _errorMessage = 'Download failed: $e';
      });
    }
  }

  Future<void> _sideLoad() async {
    final picked = await FilePicker.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['zip'],
      withData: false,
    );
    if (!mounted) return;
    final path = picked?.files.single.path;
    if (path == null) return;
    setState(() {
      _stage = _UpdateStage.flashing;
      _flashPercent = 0;
      _errorMessage = null;
    });
    try {
      final zip = await widget.releaseService.validateSideLoad(File(path));
      if (!mounted) return;
      await _runDfu(zip);
    } on Object catch (e) {
      if (!mounted) return;
      setState(() {
        _stage = _UpdateStage.error;
        _errorMessage = 'Side-load failed: $e';
      });
    }
  }

  Future<void> _runDfu(File zip) async {
    // The app's BLE session must drop before the bootloader takes over.
    await widget.bleService.disconnect();
    if (!mounted) return;

    final completer = Completer<void>();
    _dfuCompleter = completer;
    _dfuSub?.cancel();
    _dfuSub = widget.bleService
        .startDfu(deviceAddress: widget.tagId, zipPath: zip.path)
        .listen(
          (event) {
            if (!mounted) return;
            switch (event) {
              case DfuConnecting():
                break;
              case DfuUploading(:final percent):
                setState(() => _flashPercent = percent);
              case DfuCompleted():
                setState(() {
                  _flashPercent = 100;
                  _stage = _UpdateStage.verifying;
                });
                if (!completer.isCompleted) completer.complete();
            }
          },
          onError: (Object e) {
            if (!mounted) return;
            setState(() {
              _stage = _UpdateStage.error;
              _errorMessage = 'DFU failed: $e';
            });
            if (!completer.isCompleted) completer.complete();
          },
        );

    try {
      await completer.future.timeout(_dfuTimeout);
    } on TimeoutException {
      if (!mounted) return;
      setState(() {
        _stage = _UpdateStage.error;
        _errorMessage =
            'DFU timed out after ${_dfuTimeout.inMinutes} minutes. '
            'Move closer to the tag and try again.';
      });
      return;
    } on _DfuDisposedException {
      // Screen was popped mid-flash. Don't touch state.
      return;
    } finally {
      _dfuCompleter = null;
    }
    if (!mounted) return;
    if (_stage == _UpdateStage.verifying) {
      // We can't reliably re-read DIS without a re-connect, which is out
      // of scope for this PR (handled by the existing scan/connect flow
      // on PetDetailScreen). Surface "Done — reconnect to verify".
      setState(() => _stage = _UpdateStage.done);
    }
  }

  Future<void> _switchChannel(FirmwareChannel channel) async {
    await widget.channelService.setChannel(channel);
    if (!mounted) return;
    setState(() {
      _channel = channel;
      _stage = _UpdateStage.idle;
      _release = null;
      _errorMessage = null;
    });
  }

  Future<void> _onVersionLabelTapped() async {
    if (_devToggleVisible) return;
    final unlocked = await widget.channelService.registerVersionTap();
    if (!mounted || !unlocked) return;
    setState(() => _devToggleVisible = true);
    AppSnackBars.showSuccess(context, 'Dev channel unlocked');
  }

  // ─── Build ─────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        backgroundColor: AppColors.background,
        title: const Text('Firmware update', style: AppTextStyles.appBarTitle),
      ),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(UiConfig.paddingLarge),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (_channel == FirmwareChannel.dev) const _DevChannelBanner(),
              _VersionLabel(
                current: _currentVersion ?? '…',
                onTap: _onVersionLabelTapped,
              ),
              if (_devToggleVisible) ...[
                const SizedBox(height: UiConfig.paddingMedium),
                _ChannelSwitcher(current: _channel, onChanged: _switchChannel),
              ],
              const SizedBox(height: UiConfig.paddingLarge),
              Expanded(child: _StageBody(state: this)),
            ],
          ),
        ),
      ),
    );
  }
}

// ─── Small UI pieces ─────────────────────────────────────────────────────

class _DevChannelBanner extends StatelessWidget {
  const _DevChannelBanner();

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(UiConfig.paddingMedium),
      decoration: BoxDecoration(
        color: AppColors.errorLight,
        borderRadius: BorderRadius.circular(UiConfig.radiusMedium),
      ),
      child: const Text(
        'Dev channel — unsigned firmware. Not for production tags.',
        style: TextStyle(color: AppColors.error, fontWeight: FontWeight.w600),
      ),
    );
  }
}

class _VersionLabel extends StatelessWidget {
  const _VersionLabel({required this.current, required this.onTap});

  final String current;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Row(
        children: [
          const Text('Current: ', style: AppTextStyles.bodyMedium),
          Text(
            current,
            style: AppTextStyles.bodyMedium.copyWith(
              fontWeight: FontWeight.bold,
            ),
          ),
        ],
      ),
    );
  }
}

class _ChannelSwitcher extends StatelessWidget {
  const _ChannelSwitcher({required this.current, required this.onChanged});

  final FirmwareChannel current;
  final ValueChanged<FirmwareChannel> onChanged;

  @override
  Widget build(BuildContext context) {
    return SegmentedButton<FirmwareChannel>(
      segments: const [
        ButtonSegment(value: FirmwareChannel.prod, label: Text('Prod')),
        ButtonSegment(value: FirmwareChannel.dev, label: Text('Dev')),
      ],
      selected: {current},
      onSelectionChanged: (s) => onChanged(s.first),
    );
  }
}

class _StageBody extends StatelessWidget {
  const _StageBody({required this.state});

  final _FirmwareUpdateScreenState state;

  @override
  Widget build(BuildContext context) {
    switch (state._stage) {
      case _UpdateStage.connecting:
        return const _ConnectingBody();
      case _UpdateStage.idle:
      case _UpdateStage.noUpdateAvailable:
        return _IdleBody(state: state);
      case _UpdateStage.fetchingManifest:
        return const _SpinnerBody(label: 'Checking for update…');
      case _UpdateStage.updateAvailable:
        return _UpdateAvailableBody(state: state);
      case _UpdateStage.downloading:
        return _ProgressBody(
          label: 'Downloading image…',
          percent: state._downloadPercent,
        );
      case _UpdateStage.flashing:
        return _ProgressBody(
          label: 'Flashing tag…',
          percent: state._flashPercent,
        );
      case _UpdateStage.verifying:
        return const _SpinnerBody(label: 'Verifying…');
      case _UpdateStage.done:
        return _DoneBody(state: state);
      case _UpdateStage.error:
        return _ErrorBody(state: state);
    }
  }
}

class _ConnectingBody extends StatelessWidget {
  const _ConnectingBody();

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const CircularProgressIndicator(),
          const SizedBox(height: UiConfig.paddingLarge),
          const Text('Connecting to the tag', style: AppTextStyles.heading3),
          const SizedBox(height: UiConfig.paddingSmall),
          Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: UiConfig.paddingLarge,
            ),
            child: Text(
              'Bring the tag close to your phone and keep it nearby.',
              textAlign: TextAlign.center,
              style: AppTextStyles.bodyMedium.copyWith(height: 1.4),
            ),
          ),
        ],
      ),
    );
  }
}

class _IdleBody extends StatelessWidget {
  const _IdleBody({required this.state});
  final _FirmwareUpdateScreenState state;

  @override
  Widget build(BuildContext context) {
    final showSideLoad = state._channel == FirmwareChannel.dev;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (state._stage == _UpdateStage.noUpdateAvailable)
          const Padding(
            padding: EdgeInsets.only(bottom: UiConfig.paddingMedium),
            child: Text(
              'Tag is already on the latest version.',
              style: AppTextStyles.bodyMedium,
            ),
          ),
        ElevatedButton(
          onPressed: state._checkForUpdate,
          child: const Text('Check for update'),
        ),
        if (showSideLoad) ...[
          const SizedBox(height: UiConfig.paddingSmall),
          OutlinedButton.icon(
            onPressed: state._sideLoad,
            icon: const Icon(Icons.folder_open_rounded),
            label: const Text('Pick local .zip (dev)'),
          ),
        ],
      ],
    );
  }
}

class _UpdateAvailableBody extends StatelessWidget {
  const _UpdateAvailableBody({required this.state});
  final _FirmwareUpdateScreenState state;

  @override
  Widget build(BuildContext context) {
    final release = state._release!;
    final from = state._currentVersion ?? 'unknown';
    return SingleChildScrollView(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Center(
            child: Container(
              width: 96,
              height: 96,
              decoration: const BoxDecoration(
                color: AppColors.primaryLight,
                shape: BoxShape.circle,
              ),
              child: const Icon(
                Icons.system_update_alt_rounded,
                size: 56,
                color: AppColors.primary,
              ),
            ),
          ),
          const SizedBox(height: UiConfig.paddingLarge),
          const Text(
            'Software update available',
            style: AppTextStyles.heading2,
          ),
          if (release.releaseNotes != null) ...[
            const SizedBox(height: UiConfig.paddingSmall),
            Text(
              release.releaseNotes!,
              style: AppTextStyles.bodyMedium.copyWith(height: 1.4),
            ),
          ],
          const SizedBox(height: UiConfig.paddingLarge),
          _InfoCard(
            title: 'Update information',
            rows: [('Version', release.version), ('From', from)],
          ),
          const SizedBox(height: UiConfig.paddingMedium),
          const _CautionCard(
            text:
                'Stay close to the tag during the update. Interrupting the '
                'flash may require a manual recovery.',
          ),
          const SizedBox(height: UiConfig.paddingLarge),
          SizedBox(
            width: double.infinity,
            child: ElevatedButton(
              onPressed: state._installRelease,
              child: const Text('Install'),
            ),
          ),
        ],
      ),
    );
  }
}

class _InfoCard extends StatelessWidget {
  const _InfoCard({required this.title, required this.rows});

  final String title;
  final List<(String, String)> rows;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(UiConfig.paddingMedium),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(UiConfig.radiusMedium),
        border: Border.all(color: AppColors.textMuted.withValues(alpha: 0.2)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: AppTextStyles.bodyMedium.copyWith(
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: UiConfig.paddingSmall),
          for (final (label, value) in rows)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '$label: ',
                    style: AppTextStyles.bodySmall.copyWith(
                      color: AppColors.textSecondary,
                    ),
                  ),
                  Expanded(child: Text(value, style: AppTextStyles.bodySmall)),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class _CautionCard extends StatelessWidget {
  const _CautionCard({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(UiConfig.paddingMedium),
      decoration: BoxDecoration(
        color: AppColors.errorLight,
        borderRadius: BorderRadius.circular(UiConfig.radiusMedium),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(
            Icons.warning_amber_rounded,
            color: AppColors.error,
            size: 20,
          ),
          const SizedBox(width: UiConfig.paddingSmall),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Caution',
                  style: AppTextStyles.bodyMedium.copyWith(
                    fontWeight: FontWeight.w600,
                    color: AppColors.error,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  text,
                  style: AppTextStyles.bodySmall.copyWith(
                    color: AppColors.error,
                    height: 1.4,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _SpinnerBody extends StatelessWidget {
  const _SpinnerBody({required this.label});
  final String label;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const CircularProgressIndicator(),
          const SizedBox(height: UiConfig.paddingMedium),
          Text(label, style: AppTextStyles.bodyMedium),
        ],
      ),
    );
  }
}

class _ProgressBody extends StatelessWidget {
  const _ProgressBody({required this.label, required this.percent});
  final String label;
  final int percent;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(label, style: AppTextStyles.bodyMedium),
        const SizedBox(height: UiConfig.paddingSmall),
        LinearProgressIndicator(value: percent / 100.0),
        const SizedBox(height: UiConfig.paddingSmall),
        Text('$percent%', style: AppTextStyles.bodyMedium),
      ],
    );
  }
}

class _DoneBody extends StatelessWidget {
  const _DoneBody({required this.state});
  final _FirmwareUpdateScreenState state;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Icon(Icons.check_circle, color: AppColors.success, size: 48),
        const SizedBox(height: UiConfig.paddingMedium),
        const Text(
          'Update complete. Reconnect the tag to verify the new version.',
          style: AppTextStyles.bodyMedium,
        ),
        const Spacer(),
        ElevatedButton(
          onPressed: () => Navigator.of(context).pop(true),
          child: const Text('Back to pet'),
        ),
      ],
    );
  }
}

class _ErrorBody extends StatelessWidget {
  const _ErrorBody({required this.state});
  final _FirmwareUpdateScreenState state;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Icon(Icons.error_outline, color: AppColors.error, size: 48),
        const SizedBox(height: UiConfig.paddingMedium),
        Text(
          state._errorMessage ?? 'Unknown error.',
          style: AppTextStyles.bodyMedium,
        ),
        const Spacer(),
        ElevatedButton(
          onPressed: () {
            // ignore: invalid_use_of_protected_member
            state.setState(() {
              state._stage = _UpdateStage.idle;
              state._errorMessage = null;
            });
          },
          child: const Text('Try again'),
        ),
      ],
    );
  }
}

/// Sentinel completed into `_dfuCompleter` from `dispose()` so an awaiting
/// `_runDfu` returns cleanly when the user pops the screen mid-flash.
class _DfuDisposedException implements Exception {
  const _DfuDisposedException();
}
