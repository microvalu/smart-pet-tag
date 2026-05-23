import 'dart:async';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:pub_semver/pub_semver.dart' as semver;
import 'package:smart_pet_tag/config/app_config.dart';
import 'package:smart_pet_tag/models/firmware_release.dart';
import 'package:smart_pet_tag/services/ble_service.dart';
import 'package:smart_pet_tag/services/firmware_channel_service.dart';
import 'package:smart_pet_tag/services/firmware_release_service.dart';
import 'package:smart_pet_tag/theme/app_theme.dart';
import 'package:smart_pet_tag/widgets/app_snackbars.dart';
import 'package:smart_pet_tag/widgets/tag_connection_sheet.dart';

/// Linear state machine for the OTA flow.
///
/// Most transitions are one-way: a fresh tap re-enters [idle] and re-runs
/// the pipeline. Errors land in [error]; the user can retry from there.
enum _UpdateStage {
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
///   3. Decide whether to offer "Install":
///        - **prod channel:** strict semver — the manifest is offered only
///          when `manifest.version > current` per `pub_semver`. Downgrades
///          and same-version reinstalls are NOT offered (this is the #80
///          guard against a misedited manifest shipping a regression to
///          field tags). If either version string isn't valid semver the
///          guard falls back to plain string inequality so a malformed
///          manifest still surfaces visibly instead of silently being
///          hidden.
///        - **dev channel:** plain string inequality, unchanged. Engineers
///          rely on this to roll test images backwards and to install
///          arbitrarily-tagged builds.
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

  /// Channel-aware "should we offer this manifest?" check.
  ///
  /// - Prod: strict semver — manifest must parse as semver-greater-than
  ///   the current version. This is the #80 guard so a misedited manifest
  ///   can't downgrade field tags. If either string isn't valid semver
  ///   we fall back to inequality so a malformed manifest still surfaces
  ///   visibly instead of being silently hidden.
  /// - Dev: plain string inequality — engineers rely on this to install
  ///   arbitrarily-tagged builds and roll test images backwards.
  ///
  /// An unknown current version (no DIS read yet, or the tag reported
  /// `unknown`) always offers the manifest on both channels: we can't
  /// validate they're already on it, and the user explicitly tapped
  /// Update.
  @visibleForTesting
  static bool isManifestNewer({
    required String? current,
    required String manifestVersion,
    required FirmwareChannel channel,
  }) {
    if (current == null || current == 'unknown') return true;
    if (channel == FirmwareChannel.dev) return manifestVersion != current;
    try {
      final c = semver.Version.parse(current);
      final m = semver.Version.parse(manifestVersion);
      return m > c;
    } on FormatException {
      // Malformed version on either side — surface visibly rather than
      // hide it; the publisher / engineer will see the offer and notice.
      return manifestVersion != current;
    }
  }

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

  /// Wall-clock anchors for "Time left:" estimates. Set when each phase
  /// begins so the layout can compute remaining time from elapsed/percent.
  /// Null outside the corresponding phase.
  DateTime? _downloadStartedAt;
  DateTime? _flashStartedAt;

  /// Becomes `true` once the initial manifest prefetch settles, regardless
  /// of result. Lets the idle body distinguish "still loading" from "no
  /// firmware has been published" — both have `_release == null`.
  bool _prefetchedManifest = false;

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

    // Pre-fetch the Firestore manifest so the "Latest:" version surfaces
    // without any BLE round-trip. BLE work (scan, connect, DIS read) is
    // gated behind the user tapping "Update" — they explicitly opt in to
    // the update flow, which makes the connecting/error states meaningful
    // instead of background noise on every screen entry.
    unawaited(_prefetchLatestRelease());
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

  /// Fetch the latest manifest without touching stage state. Used to
  /// surface the "Latest:" label even when the BLE connect step fails.
  /// Silent on errors — if the manifest is unreachable we just don't show
  /// a latest version. Sets `_prefetchedManifest` once the fetch settles
  /// so the idle body can switch from a loading state to "no update
  /// available" when nothing is published.
  Future<void> _prefetchLatestRelease() async {
    FirmwareRelease? release;
    try {
      release = await widget.releaseService.fetchLatest();
    } catch (_) {
      // fall through: leave _release null and mark the prefetch done.
    }
    if (!mounted) return;
    setState(() {
      // `_checkForUpdate` may have already populated _release; don't
      // clobber its work.
      if (release != null && _release == null) _release = release;
      _prefetchedManifest = true;
    });
  }

  // ─── User actions ──────────────────────────────────────────────────────

  /// Entry point for the user-initiated update flow.
  ///
  /// Connection is delegated to [TagConnectionSheet] — the same bottom
  /// sheet used by the sync, edit-profile, and registration flows — so
  /// the user sees one consistent "Connecting to tag" UX (scan → connect
  /// → success/retry) across every action that requires a live session.
  /// The sheet shows its own failure state with a built-in "Try Again"
  /// button, so we don't need a separate proximity dialog on failure.
  Future<void> _startUpdateFlow() async {
    if (!widget.bleService.isPetTagConnected(widget.tagId)) {
      final connected = await TagConnectionSheet.show(
        context: context,
        tagId: widget.tagId,
        bleService: widget.bleService,
      );
      if (!mounted) return;
      // Sheet returns null when the user dismisses without connecting.
      // The sheet already showed the failure copy + retry, so we just
      // stay on the idle body without piling on another dialog.
      if (connected != true) return;
    }

    final current = await widget.bleService.readSoftwareRevision();
    if (!mounted) return;
    setState(() => _currentVersion = current ?? 'unknown');

    await _checkForUpdate();
    if (!mounted) return;

    // Connect succeeded and we're sitting on an update-available view.
    // Surface a "keep the tag close" dialog so the user knows to maintain
    // proximity before they tap Install. Informational — the Install
    // button on the page is what actually starts the flash.
    if (_stage == _UpdateStage.updateAvailable) {
      await _showKeepCloseDialog();
    }
  }

  Future<void> _showKeepCloseDialog() async {
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        icon: const Icon(
          Icons.bluetooth_connected_rounded,
          size: 36,
          color: AppColors.success,
        ),
        title: const Text('Tag connected'),
        content: const Text(
          'Keep your tag close to your phone during the update. '
          'Interrupting the flash may require manual recovery.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Got it'),
          ),
        ],
      ),
    );
  }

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
      final isNewer = FirmwareUpdateScreen.isManifestNewer(
        current: current,
        manifestVersion: release.version,
        channel: _channel,
      );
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
      _downloadStartedAt = DateTime.now();
    });
    try {
      final zip = await widget.releaseService.downloadAndVerify(release);
      if (!mounted) return;
      setState(() {
        _downloadPercent = 100;
        _stage = _UpdateStage.flashing;
        _flashPercent = 0;
        _flashStartedAt = DateTime.now();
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
      // Reset prefetch state so the idle body shows "Checking for
      // updates…" instead of stale "No update available" while the
      // new channel's manifest is fetched.
      _prefetchedManifest = false;
    });
    unawaited(_prefetchLatestRelease());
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
              if (_showHeader) ...[
                if (_channel == FirmwareChannel.dev) const _DevChannelBanner(),
                _VersionLabel(
                  current: _currentVersion,
                  latest: _release?.version,
                  onTap: _onVersionLabelTapped,
                ),
                if (_devToggleVisible) ...[
                  const SizedBox(height: UiConfig.paddingMedium),
                  _ChannelSwitcher(
                    current: _channel,
                    onChanged: _switchChannel,
                  ),
                ],
                const SizedBox(height: UiConfig.paddingLarge),
              ],
              Expanded(child: _StageBody(state: this)),
            ],
          ),
        ),
      ),
    );
  }

  /// Stages that render their own hero + version info, so the screen's
  /// top header would just duplicate that. Hidden there.
  bool get _showHeader {
    switch (_stage) {
      case _UpdateStage.idle:
      case _UpdateStage.noUpdateAvailable:
      case _UpdateStage.updateAvailable:
      case _UpdateStage.downloading:
      case _UpdateStage.flashing:
      case _UpdateStage.verifying:
        return false;
      case _UpdateStage.fetchingManifest:
      case _UpdateStage.done:
      case _UpdateStage.error:
        return true;
    }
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
  const _VersionLabel({
    required this.onTap,
    this.current,
    this.latest,
  });

  /// Installed version on the connected tag. `null` before the user taps
  /// "Update" — we deliberately don't surface a placeholder ("…", "—")
  /// because that just clutters the label before the value is meaningful.
  final String? current;

  /// Latest version published in the active channel's manifest. Populated
  /// by the prefetch in initState, so it's typically visible immediately.
  final String? latest;

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (latest != null)
            _row('Latest: ', latest!),
          if (current != null) ...[
            if (latest != null) const SizedBox(height: 2),
            _row('Current: ', current!),
          ],
        ],
      ),
    );
  }

  Widget _row(String label, String value) => Row(
    children: [
      Text(label, style: AppTextStyles.bodyMedium),
      Text(
        value,
        style: AppTextStyles.bodyMedium.copyWith(fontWeight: FontWeight.bold),
      ),
    ],
  );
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
      case _UpdateStage.idle:
      case _UpdateStage.noUpdateAvailable:
        return _IdleBody(state: state);
      case _UpdateStage.fetchingManifest:
        return const _SpinnerBody(label: 'Checking for update…');
      case _UpdateStage.updateAvailable:
        return _UpdateAvailableBody(state: state);
      case _UpdateStage.downloading:
        return _ActiveUpdateBody(
          state: state,
          title: 'Downloading update…',
          percent: state._downloadPercent,
          startedAt: state._downloadStartedAt,
        );
      case _UpdateStage.flashing:
        return _ActiveUpdateBody(
          state: state,
          title: 'Installing update…',
          percent: state._flashPercent,
          startedAt: state._flashStartedAt,
        );
      case _UpdateStage.verifying:
        return _ActiveUpdateBody(
          state: state,
          title: 'Verifying…',
          percent: 100,
          startedAt: state._flashStartedAt,
        );
      case _UpdateStage.done:
        return _DoneBody(state: state);
      case _UpdateStage.error:
        return _ErrorBody(state: state);
    }
  }
}

/// Idle layout — the resting screen the user sees before tapping Update,
/// plus the "tag is up to date" landing after a check that found no
/// newer manifest. Visual structure mirrors the Samsung firmware page:
/// decorative hero on top, status block centered in the middle, button
/// pinned to the bottom.
class _IdleBody extends StatelessWidget {
  const _IdleBody({required this.state});
  final _FirmwareUpdateScreenState state;

  @override
  Widget build(BuildContext context) {
    final isUpToDate = state._stage == _UpdateStage.noUpdateAvailable;
    final prefetchSettled = state._prefetchedManifest;
    final showSideLoad = state._channel == FirmwareChannel.dev;

    final _IdleStatus status = _statusFor(
      isUpToDate: isUpToDate,
      prefetchSettled: prefetchSettled,
      release: state._release,
      currentVersion: state._currentVersion,
    );

    // "What's new" card surfaces release notes for an available update
    // (or just-installed release on the up-to-date state) without
    // requiring the user to tap into the install flow first.
    final release = state._release;
    final notes = release?.releaseNotes;
    final showWhatsNew = notes != null && notes.trim().isNotEmpty;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Upper: status block (icon + title + subtitle). Anchored to the
        // top of the body instead of vertically centred so it shares the
        // page with the "What's new" card cleanly.
        Padding(
          padding: const EdgeInsets.only(top: UiConfig.paddingLarge),
          child: GestureDetector(
            // Keeps the 7-tap dev-unlock gesture reachable even though
            // the screen's top _VersionLabel is hidden in this stage.
            onTap: state._onVersionLabelTapped,
            behavior: HitTestBehavior.opaque,
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: UiConfig.paddingLarge,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Icon(status.icon, size: 56, color: status.iconColor),
                  const SizedBox(height: UiConfig.paddingMedium),
                  Text(
                    status.title,
                    style: AppTextStyles.heading2,
                    textAlign: TextAlign.center,
                  ),
                  if (status.subtitle != null) ...[
                    const SizedBox(height: UiConfig.paddingSmall),
                    Text(
                      status.subtitle!,
                      style: AppTextStyles.bodyMedium.copyWith(
                        color: AppColors.textSecondary,
                        height: 1.4,
                      ),
                      textAlign: TextAlign.center,
                    ),
                  ],
                  if (state._devToggleVisible) ...[
                    const SizedBox(height: UiConfig.paddingLarge),
                    _ChannelSwitcher(
                      current: state._channel,
                      onChanged: state._switchChannel,
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
        // Middle: "What's new" card centred in the remaining space when
        // we have notes to show; otherwise a Spacer keeps the button
        // anchored to the bottom and the status block to the top.
        Expanded(
          child: Center(
            child: showWhatsNew
                ? _WhatsNewCard(notes: notes)
                : const SizedBox.shrink(),
          ),
        ),
        SizedBox(
          width: double.infinity,
          child: ElevatedButton(
            onPressed: status.buttonEnabled ? state._startUpdateFlow : null,
            child: Text(status.buttonLabel),
          ),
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

  static _IdleStatus _statusFor({
    required bool isUpToDate,
    required bool prefetchSettled,
    required FirmwareRelease? release,
    required String? currentVersion,
  }) {
    if (isUpToDate) {
      return _IdleStatus(
        icon: Icons.check_circle_rounded,
        iconColor: AppColors.success,
        title: 'Tag is up to date',
        subtitle: currentVersion != null && currentVersion != 'unknown'
            ? 'Running version $currentVersion.'
            : null,
        buttonLabel: 'Check again',
      );
    }
    if (!prefetchSettled) {
      return const _IdleStatus(
        icon: Icons.cloud_sync_outlined,
        iconColor: AppColors.textSecondary,
        title: 'Checking for updates…',
        buttonLabel: 'Update',
        buttonEnabled: false,
      );
    }
    if (release == null) {
      return const _IdleStatus(
        icon: Icons.cloud_off_rounded,
        iconColor: AppColors.textSecondary,
        title: 'No update available',
        subtitle:
            'No firmware has been published for this channel yet. '
            'Check back later.',
        buttonLabel: 'Update',
        buttonEnabled: false,
      );
    }
    return _IdleStatus(
      icon: Icons.system_update_alt_rounded,
      iconColor: AppColors.primary,
      title: 'Update available',
      subtitle: 'Latest version: ${release.version}',
      buttonLabel: 'Update',
    );
  }
}

class _IdleStatus {
  const _IdleStatus({
    required this.icon,
    required this.iconColor,
    required this.title,
    required this.buttonLabel,
    this.subtitle,
    this.buttonEnabled = true,
  });

  final IconData icon;
  final Color iconColor;
  final String title;
  final String? subtitle;
  final String buttonLabel;
  final bool buttonEnabled;
}

/// Surfaces the manifest's release notes on the idle body so the user
/// can see what's in an available update without first tapping through
/// to the install card. Card sits centred between the status block and
/// the bottom action button.
class _WhatsNewCard extends StatelessWidget {
  const _WhatsNewCard({required this.notes});

  final String notes;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(UiConfig.paddingLarge),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(UiConfig.radiusLarge),
        border: Border.all(color: AppColors.textMuted.withValues(alpha: 0.2)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              const Icon(
                Icons.auto_awesome_rounded,
                size: 18,
                color: AppColors.primary,
              ),
              const SizedBox(width: UiConfig.paddingSmall),
              Text(
                "What's new",
                style: AppTextStyles.bodyLarge.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
          const SizedBox(height: UiConfig.paddingSmall),
          Text(
            notes,
            style: AppTextStyles.bodyMedium.copyWith(height: 1.4),
          ),
        ],
      ),
    );
  }
}

/// Shared layout used by the update-available + active-update stages.
///
/// Visually mirrors the Samsung "Software update" pattern: decorative hero
/// across the top, big status title, release notes paragraph, bulleted
/// "Update information" and "Caution" sections separated by dividers, and
/// a sticky bottom CTA (Install button or progress bar with elapsed/percent).
class _UpdateDetailLayout extends StatelessWidget {
  const _UpdateDetailLayout({
    required this.title,
    required this.bottom,
    required this.infoBullets,
    this.releaseNotes,
  });

  final String title;
  final String? releaseNotes;
  final List<String> infoBullets;
  final Widget bottom;

  static const List<String> _cautionBullets = [
    'Stay close to the tag during the update. Interrupting the flash '
        'may require a manual recovery.',
  ];

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const _UpdateHero(),
                const SizedBox(height: UiConfig.paddingLarge),
                Text(title, style: AppTextStyles.heading2),
                if (releaseNotes != null) ...[
                  const SizedBox(height: UiConfig.paddingSmall),
                  Text(
                    releaseNotes!,
                    style: AppTextStyles.bodyMedium.copyWith(height: 1.4),
                  ),
                ],
                const SizedBox(height: UiConfig.paddingMedium),
                const Divider(),
                const SizedBox(height: UiConfig.paddingSmall),
                _BulletSection(
                  header: 'Update information',
                  bullets: infoBullets,
                ),
                const SizedBox(height: UiConfig.paddingSmall),
                const Divider(),
                const SizedBox(height: UiConfig.paddingSmall),
                const _BulletSection(
                  header: 'Caution',
                  bullets: _cautionBullets,
                  emphasis: true,
                ),
                const SizedBox(height: UiConfig.paddingMedium),
              ],
            ),
          ),
        ),
        bottom,
      ],
    );
  }
}

class _UpdateHero extends StatelessWidget {
  const _UpdateHero();

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 140,
      width: double.infinity,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(UiConfig.radiusLarge),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            AppColors.primaryLight,
            AppColors.primaryLight.withValues(alpha: 0.5),
          ],
        ),
      ),
      alignment: Alignment.center,
      child: const Icon(
        Icons.system_update_alt_rounded,
        size: 64,
        color: AppColors.primary,
      ),
    );
  }
}

class _BulletSection extends StatelessWidget {
  const _BulletSection({
    required this.header,
    required this.bullets,
    this.emphasis = false,
  });

  final String header;
  final List<String> bullets;
  final bool emphasis;

  @override
  Widget build(BuildContext context) {
    final color = emphasis ? AppColors.error : AppColors.textPrimary;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          header,
          style: AppTextStyles.bodyLarge.copyWith(
            fontWeight: FontWeight.w700,
            color: color,
          ),
        ),
        const SizedBox(height: UiConfig.paddingSmall),
        for (final line in bullets)
          Padding(
            padding: const EdgeInsets.only(bottom: 4),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '•  ',
                  style: AppTextStyles.bodyMedium.copyWith(color: color),
                ),
                Expanded(
                  child: Text(
                    line,
                    style: AppTextStyles.bodyMedium.copyWith(
                      color: color,
                      height: 1.4,
                    ),
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

/// Sticky bottom bar with the linear progress + "Time left:" / percent
/// labels. Matches the Samsung layout used during the download and flash
/// phases.
class _BottomProgress extends StatelessWidget {
  const _BottomProgress({required this.percent, required this.timeLeft});

  final int percent;

  /// Formatted as `HH:MM:SS` (or empty when unknown / not yet computable).
  final String timeLeft;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        LinearProgressIndicator(
          value: percent / 100.0,
          minHeight: 4,
          backgroundColor: AppColors.primary.withValues(alpha: 0.15),
        ),
        const SizedBox(height: UiConfig.paddingSmall),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(
              timeLeft.isEmpty ? 'Time left: —' : 'Time left: $timeLeft',
              style: AppTextStyles.bodyMedium,
            ),
            Text(
              '$percent%',
              style: AppTextStyles.bodyMedium.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ),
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
    return _UpdateDetailLayout(
      title: 'Software update available',
      releaseNotes: release.releaseNotes,
      infoBullets: [
        'Version: ${release.version}',
        if (state._currentVersion != null)
          'From: ${state._currentVersion}',
        'Channel: ${release.channel.name}',
      ],
      bottom: SizedBox(
        width: double.infinity,
        child: ElevatedButton(
          onPressed: state._installRelease,
          child: const Text('Install'),
        ),
      ),
    );
  }
}

class _ActiveUpdateBody extends StatelessWidget {
  const _ActiveUpdateBody({
    required this.state,
    required this.title,
    required this.percent,
    required this.startedAt,
  });

  final _FirmwareUpdateScreenState state;
  final String title;
  final int percent;
  final DateTime? startedAt;

  @override
  Widget build(BuildContext context) {
    final release = state._release;
    return _UpdateDetailLayout(
      title: title,
      releaseNotes: release?.releaseNotes,
      infoBullets: [
        if (release != null) 'Version: ${release.version}',
        if (state._currentVersion != null) 'From: ${state._currentVersion}',
        if (release != null) 'Channel: ${release.channel.name}',
      ],
      bottom: _BottomProgress(
        percent: percent,
        timeLeft: _formatTimeLeft(percent, startedAt),
      ),
    );
  }

  /// Best-effort estimate: extrapolates remaining time from elapsed
  /// wall-clock and percent completed. Returns empty until we have enough
  /// signal to be useful (percent > 0 and a recorded start).
  static String _formatTimeLeft(int percent, DateTime? startedAt) {
    if (startedAt == null) return '';
    if (percent >= 100) return '00:00:00';
    if (percent <= 0) return '';
    final elapsed = DateTime.now().difference(startedAt);
    final totalMs = elapsed.inMilliseconds * 100 / percent;
    final remainingMs = (totalMs - elapsed.inMilliseconds).clamp(0, 1 << 31);
    final remaining = Duration(milliseconds: remainingMs.round());
    final h = remaining.inHours.toString().padLeft(2, '0');
    final m = (remaining.inMinutes % 60).toString().padLeft(2, '0');
    final s = (remaining.inSeconds % 60).toString().padLeft(2, '0');
    return '$h:$m:$s';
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
