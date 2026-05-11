/// Build-variant flags.
///
/// Reads compile-time defines passed via `--dart-define` so production builds
/// can tree-shake the gated code out entirely. The flags are orthogonal —
/// a single build can be any combination (prod, beta-only, developer-only,
/// or internal = both).
///
/// Use `scripts/run/run-app.sh <profile>` to launch with the right flags;
/// production releases must build with **no** dart-defines.
abstract final class BuildConfig {
  /// Whether this is a beta channel build (telemetry opt-in, consent UI).
  /// Pass `--dart-define=BETA=true` when building to enable.
  static const bool isBeta = bool.fromEnvironment('BETA');

  /// Whether this build exposes internal diagnostic surfaces — battery
  /// telemetry numbers, post-mortem log tools, anything an engineer needs
  /// but a pet owner shouldn't see. Pass `--dart-define=DEVELOPER=true`.
  ///
  /// Every new debug feature should gate on this flag at its entry point
  /// (`if (BuildConfig.isDeveloper) ...` or `Visibility(visible: ...)`),
  /// not at the widget's internal logic, so the implementation can stay
  /// simple and the production binary doesn't carry the surface.
  static const bool isDeveloper = bool.fromEnvironment('DEVELOPER');
}
