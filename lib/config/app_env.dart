/// App environment — single source of truth for "is this a dev build?".
///
/// Set at build time via `--dart-define=APP_ENV=dev` (or `=prod`). The
/// wrappers `scripts/run-dev.sh` / `scripts/run-prod.sh` set this in
/// lockstep with the matching `--flavor` flag.
///
/// Relationship with other flags:
///   - `AppEnv.dev`  → developer-facing builds; sits next to a prod
///                     install on the same phone via the `.dev`
///                     applicationId suffix; UI shows a "DEV" chip.
///   - `AppEnv.prod` → end-user-facing builds; the default. No chip.
///   - `BuildConfig.isBeta` (BETA=true) — orthogonal beta-feature gate
///     (Phase 2 cloud activity backup). Either env can be beta or not.
///   - `FirmwareChannelConfig.devChannelDefine` (DEV_CHANNEL=true) —
///     auto-reveals the OTA dev channel toggle. Implied by `AppEnv.dev`
///     so engineers don't have to set both.
///   - `kDebugMode` — Flutter built-in (debug-vs-release compile). Can
///     be true in either env.
enum AppEnv {
  prod,
  dev;

  /// Raw compile-time value of `--dart-define=APP_ENV=<value>`. Empty
  /// string when unset.
  static const String _raw = String.fromEnvironment('APP_ENV');

  /// Compile-time resolved env. Unknown values fall back to `prod` so a
  /// forgotten flag is fail-safe (production rules apply).
  static const AppEnv current = _raw == 'dev' ? AppEnv.dev : AppEnv.prod;

  bool get isProd => this == AppEnv.prod;
  bool get isDev => this == AppEnv.dev;

  /// Display label for the UI chip. Returns `null` for prod so the chip
  /// hides itself entirely.
  String? get chipLabel => switch (this) {
    AppEnv.prod => null,
    AppEnv.dev => 'DEV',
  };
}
