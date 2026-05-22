#!/usr/bin/env bash
# Run / build the dev-flavor app with APP_ENV=dev set in lockstep with
# the Android product flavor. The two MUST stay paired:
#   - --flavor dev          picks the Android app variant
#                           (applicationId com.example.smart_pet_tag.dev_env)
#   - --dart-define=APP_ENV=dev drives lib/config/app_env.dart::AppEnv
#
# All extra args are forwarded:
#   scripts/run-dev.sh                       # flutter run, dev flavor
#   scripts/run-dev.sh -d <device-id>        # pick a specific device
#   scripts/run-dev.sh build apk             # flutter build apk --flavor dev ...
#   scripts/run-dev.sh build appbundle       # release AAB

set -euo pipefail

sub="run"
if [ $# -gt 0 ] && [ "$1" = "build" ]; then
  shift
  sub="build $*"
  set --
fi

# shellcheck disable=SC2086
exec flutter $sub \
  --flavor dev \
  --dart-define=APP_ENV=dev \
  --dart-define=DEV_CHANNEL=true \
  "$@"
