import 'package:shared_preferences/shared_preferences.dart';
import 'package:smart_pet_tag/config/app_env.dart';
import 'package:smart_pet_tag/config/firmware_channel.dart';

/// Runtime state for the firmware-update channel.
///
/// Separate from `FirmwareChannelConfig` (which is `const`-only per the
/// [`lib/config/AGENTS.md`](../config/AGENTS.md) convention).
///
/// Responsibilities:
/// - Persist the currently-selected channel (`prod` default).
/// - Track whether the user has unlocked the dev toggle on a release build
///   via the long-press gesture on the version label.
/// - Expose `isDevToggleVisible` so UI can decide whether to render the
///   channel switch at all.
class FirmwareChannelService {
  FirmwareChannelService({SharedPreferences? prefs}) : _prefs = prefs;

  SharedPreferences? _prefs;
  int _devUnlockTaps = 0;

  Future<SharedPreferences> _ensure() async =>
      _prefs ??= await SharedPreferences.getInstance();

  /// Currently-selected channel.
  ///
  /// Default channel by build flavor (when nothing is persisted yet):
  ///   - Dev-flavor build (`AppEnv.current.isDev`) → `dev`. Engineers
  ///     running `scripts/run-dev.sh` expect to see the dev manifest by
  ///     default; otherwise the dev build silently reads `firmware/prod`
  ///     and looks like there's nothing published.
  ///   - Prod-flavor build → `prod`.
  ///
  /// Explicit user selection (via the channel switcher) persists and
  /// overrides the default on subsequent launches.
  Future<FirmwareChannel> currentChannel() async {
    final prefs = await _ensure();
    final stored = prefs.getString(FirmwareChannelConfig.prefsCurrentChannel);
    if (stored != null) return FirmwareChannel.fromWire(stored);
    return AppEnv.current.isDev ? FirmwareChannel.dev : FirmwareChannel.prod;
  }

  /// Persist a new selection.
  Future<void> setChannel(FirmwareChannel channel) async {
    final prefs = await _ensure();
    await prefs.setString(
      FirmwareChannelConfig.prefsCurrentChannel,
      channel.wire,
    );
  }

  /// True if the dev channel switch should be visible to the user.
  /// Visible when any of:
  ///   - Running a dev-flavor build (`AppEnv.current.isDev`) — the
  ///     normal engineer path. `scripts/run-dev.sh` sets this.
  ///   - Explicit override via `--dart-define=DEV_CHANNEL=true` on a
  ///     prod-flavor build (rare, for field debugging — gives an
  ///     escape hatch when you can't ship a new dev build).
  ///   - The user has unlocked it at runtime via the 7-tap long-press
  ///     gesture on the version label.
  ///
  /// Deliberately NOT gated on `kDebugMode` alone — a prod-flavor debug
  /// build (e.g. `scripts/run-prod.sh` during dev work) is still the
  /// user-facing product, and engineering surfaces must stay off there
  /// to match what a release build looks like.
  Future<bool> isDevToggleVisible() async {
    if (AppEnv.current.isDev) return true;
    if (FirmwareChannelConfig.devChannelDefine) return true;
    final prefs = await _ensure();
    return prefs.getBool(FirmwareChannelConfig.prefsDevUnlocked) ?? false;
  }

  /// Counts a tap on the version label. Returns `true` once the unlock
  /// threshold ([FirmwareChannelConfig.devUnlockTapCount]) is reached and
  /// the dev toggle has just been unlocked. The counter resets after a
  /// successful unlock.
  Future<bool> registerVersionTap() async {
    _devUnlockTaps++;
    if (_devUnlockTaps < FirmwareChannelConfig.devUnlockTapCount) return false;
    _devUnlockTaps = 0;
    final prefs = await _ensure();
    final already =
        prefs.getBool(FirmwareChannelConfig.prefsDevUnlocked) ?? false;
    if (already) return false;
    await prefs.setBool(FirmwareChannelConfig.prefsDevUnlocked, true);
    return true;
  }

  /// Reset dev-unlock state (called from settings or factory reset).
  Future<void> relockDevToggle() async {
    final prefs = await _ensure();
    await prefs.remove(FirmwareChannelConfig.prefsDevUnlocked);
    await prefs.remove(FirmwareChannelConfig.prefsCurrentChannel);
    _devUnlockTaps = 0;
  }
}
