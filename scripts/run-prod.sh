#!/usr/bin/env bash
# Run / build the prod-flavor app. Mirror of scripts/run-dev.sh.
#
#   scripts/run-prod.sh                      # flutter run, prod flavor
#   scripts/run-prod.sh build apk            # release APK
#   scripts/run-prod.sh build appbundle      # release AAB for Play

set -euo pipefail

sub="run"
if [ $# -gt 0 ] && [ "$1" = "build" ]; then
  shift
  sub="build $*"
  set --
fi

# shellcheck disable=SC2086
exec flutter $sub \
  --flavor prod \
  --dart-define=APP_ENV=prod \
  "$@"
