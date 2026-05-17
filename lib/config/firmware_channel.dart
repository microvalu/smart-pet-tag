/// Firmware update channel constants.
///
/// Two channels share the same Firebase Storage bucket and Firestore project
/// but live under separate manifest docs and storage prefixes:
///
/// - `prod` — semver-gated, default channel for end-users.
/// - `dev`  — fast-iteration channel for the bench; hidden behind a debug
///            toggle in the app.
///
/// Runtime state (currently-selected channel, dev-toggle unlock flag) lives
/// in `FirmwareChannelService` per the config/service split in
/// [`lib/config/AGENTS.md`](AGENTS.md).
enum FirmwareChannel {
  prod,
  dev;

  String get wire => name;

  static FirmwareChannel fromWire(String? s) =>
      FirmwareChannel.values.firstWhere(
        (c) => c.wire == s,
        orElse: () => FirmwareChannel.prod,
      );
}

abstract final class FirmwareChannelConfig {
  /// Firestore doc paths for the per-channel manifest.
  /// Each doc shape: `{ version, minVersion, releaseNotes, storagePath,
  /// sha256, publishedAt, [gitSha, builtBy, expiresAt] }`.
  static const String prodManifestPath = 'firmware/prod';
  static const String devManifestPath = 'firmware/dev';

  /// Storage prefix under the default bucket.
  static const String prodStoragePrefix = 'firmware/prod';
  static const String devStoragePrefix = 'firmware/dev';

  /// SharedPreferences keys.
  static const String prefsCurrentChannel = 'firmware_channel.current';
  static const String prefsDevUnlocked = 'firmware_channel.dev_unlocked';

  /// Compile-time `--dart-define=DEV_CHANNEL=true` makes the dev toggle
  /// visible without needing the long-press unlock gesture.
  static const bool devChannelDefine = bool.fromEnvironment('DEV_CHANNEL');

  /// Long-press tap count on the version label that unlocks the dev toggle
  /// at runtime on a release build.
  static const int devUnlockTapCount = 7;
}
