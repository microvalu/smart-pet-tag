#!/usr/bin/env bash
# run-app.sh — run or build the Flutter app with a selected build profile.
#
# Mirrors `scripts/compile-production-firmware.sh` on the firmware side: one
# script, profile is positional, flags compose. Production releases must
# build with profile `prod` so debug surfaces (post-mortem log menu, battery
# diagnostics card) tree-shake out of the binary.
#
# Usage (from repo root or anywhere):
#   scripts/run/run-app.sh                              # run, prod profile (default)
#   scripts/run/run-app.sh dev                          # run, developer profile
#   scripts/run/run-app.sh dev -d <device-id>           # run on specific device
#   scripts/run/run-app.sh dev build apk                # build dev APK
#   scripts/run/run-app.sh prod build ipa               # build prod iOS .ipa
#   scripts/run/run-app.sh internal                     # run with both flags on
#
# Profiles (positional, default `prod`):
#   prod                       no dart-defines; production-grade binary
#   dev | developer            -DDEVELOPER=true; battery diagnostics, post-mortem
#                              log menu visible
#   beta                       -DBETA=true; beta-channel features (consent UI,
#                              telemetry opt-in) — currently no UI hooks yet
#   internal                   both DEVELOPER=true and BETA=true; full surface
#
# Modes (positional, after profile, default `run`):
#   run                        flutter run (hot-reload dev loop)
#   build apk                  flutter build apk
#   build appbundle            flutter build appbundle (Play Store)
#   build ipa                  flutter build ipa (App Store)
#   build ios                  flutter build ios --no-codesign (CI)
#   analyze                    flutter analyze --no-fatal-infos (sanity)
#   test                       flutter test
#
# Forwarded flags (anything after `--` is passed through to flutter):
#   scripts/run/run-app.sh dev -- --release            # cold-start perf check
#   scripts/run/run-app.sh dev -- -d emulator-5554     # named device
#
# Examples:
#   # Daily developer loop on a connected phone
#   scripts/run/run-app.sh dev
#
#   # Build an internal beta IPA with everything turned on (fastlane upload)
#   scripts/run/run-app.sh internal build ipa
#
#   # CI: production iOS sanity build, no codesign, no debug surfaces
#   scripts/run/run-app.sh prod build ios
#
#   # Run prod-shaped binary locally to verify nothing debug-flavoured leaks
#   scripts/run/run-app.sh prod
#
# Notes:
# - Production releases (App Store / Play Store) MUST use the `prod` profile.
#   The build script enforces this only by what defines it passes — it's on
#   the operator to pick the right profile. CI should call this script
#   explicitly with `prod` and reject any other.
# - All flags are compile-time `bool.fromEnvironment` reads in
#   lib/config/build_config.dart. Code behind `if (BuildConfig.isDeveloper)`
#   tree-shakes out of release binaries when the flag isn't passed.

set -euo pipefail

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
cd "$ROOT"

print_help() {
    # Print the leading comment block (everything between line 2 and the
    # first `set -euo`), stripping the `# ` prefix.
    awk 'NR>1 && /^set -euo/{exit} NR>1{sub(/^# ?/,""); print}' "$0"
}

# ── Parse profile (first positional) ───────────────────────────────────────
PROFILE="prod"
case "${1:-}" in
    prod|dev|developer|beta|internal)
        PROFILE="$1"; shift ;;
    -h|--help)
        print_help; exit 0 ;;
    "")
        : ;; # default profile
    *)
        # First arg isn't a profile — assume default and let mode parsing pick it up.
        : ;;
esac

# ── Parse mode (next positional, default `run`) ────────────────────────────
MODE="run"
BUILD_TARGET=""
case "${1:-}" in
    run)
        MODE="run"; shift ;;
    build)
        MODE="build"; shift
        BUILD_TARGET="${1:?build target required (apk|appbundle|ipa|ios)}"
        case "$BUILD_TARGET" in
            apk|appbundle|ipa|ios) ;;
            *)
                echo "error: unknown build target '$BUILD_TARGET'" >&2
                echo "valid: apk, appbundle, ipa, ios" >&2
                exit 2 ;;
        esac
        shift ;;
    analyze|test)
        MODE="$1"; shift ;;
    "")
        : ;; # default mode
esac

# ── Compose --dart-define flags from profile ───────────────────────────────
DEFINES=()
case "$PROFILE" in
    prod)
        ;; # no flags — production binary
    dev|developer)
        DEFINES+=(--dart-define=DEVELOPER=true) ;;
    beta)
        DEFINES+=(--dart-define=BETA=true) ;;
    internal)
        DEFINES+=(--dart-define=DEVELOPER=true --dart-define=BETA=true) ;;
esac

# ── Compose the flutter command ────────────────────────────────────────────
case "$MODE" in
    run)
        echo "→ flutter run (profile: $PROFILE)"
        exec flutter run "${DEFINES[@]}" "$@" ;;
    build)
        echo "→ flutter build $BUILD_TARGET (profile: $PROFILE)"
        exec flutter build "$BUILD_TARGET" "${DEFINES[@]}" "$@" ;;
    analyze)
        echo "→ flutter analyze --no-fatal-infos"
        exec flutter analyze --no-fatal-infos "$@" ;;
    test)
        echo "→ flutter test (profile: $PROFILE)"
        exec flutter test "${DEFINES[@]}" "$@" ;;
esac
