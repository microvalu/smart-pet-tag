/// Build-variant flags.
///
/// Reads compile-time defines passed via `--dart-define` so that beta-only
/// features (telemetry, consent UI) are gated at build time.
abstract final class BuildConfig {
  /// Whether this is a beta build.
  /// Pass `--dart-define=BETA=true` when building to enable.
  static const bool isBeta = bool.fromEnvironment('BETA');
}
