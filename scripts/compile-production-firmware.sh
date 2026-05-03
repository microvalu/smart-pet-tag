#!/usr/bin/env bash
# compile-production-firmware.sh — build PET-TRACKER-ROM with production flags.
#
# Usage (from repo root or anywhere):
#   scripts/compile-production-firmware.sh                       # custom PCB, compile only
#   scripts/compile-production-firmware.sh -p PORT                # custom PCB, compile + flash
#   scripts/compile-production-firmware.sh feather -p PORT        # Feather dev board, flash
#   scripts/compile-production-firmware.sh -p PORT --clean        # force rebuild then flash
#
# Flags:
#   -p, --port PORT     USB port (e.g. /dev/cu.usbmodem1101). If set, flashes after compile.
#   -c, --clean         Pass --clean to arduino-cli compile (skip build cache).
#   -b, --bat-cal MV    Signed mV offset → -DBATTERY_ADC_CAL_MV=MV.
#   -h, --help          Show this help.
#
# Profile (positional, default `custom`):
#   custom | pcb | pca10056      — custom collar PCB (BOARD_PROFILE=2, DEBUG_LEVEL=0)
#   feather | feather52840       — Adafruit Feather nRF52840 (DEBUG_LEVEL=0)
#
# Prereqs: arduino-cli, core `adafruit:nrf52`. See README_SKETCH.md.
# Note: `arduino-cli upload` does NOT accept --build-property. The one-shot
#       flash uses `arduino-cli compile --upload` so flags propagate.

set -euo pipefail

# Adafruit nRF52 post-build hooks use Python Click; ASCII locale breaks the build.
export LC_ALL="${LC_ALL:-C.UTF-8}"
export LANG="${LANG:-C.UTF-8}"

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SKETCH="$ROOT/hardware/firmware/firmware.ino"
FQBN="adafruit:nrf52:pca10056"

PROFILE=""
PORT=""
CLEAN=0
BAT_CAL=""

usage() {
  awk 'NR>1 && /^#/ {sub(/^# ?/, ""); print; next} NR>1 {exit}' "$0"
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    -p|--port) PORT="${2:?}"; shift 2 ;;
    -c|--clean) CLEAN=1; shift ;;
    -b|--bat-cal) BAT_CAL="${2:?}"; shift 2 ;;
    -h|--help) usage; exit 0 ;;
    -*)
      echo "unknown flag: $1" >&2; usage; exit 1
      ;;
    *)
      [[ -z "$PROFILE" ]] || { echo "unexpected extra argument: $1" >&2; exit 1; }
      PROFILE="$1"; shift
      ;;
  esac
done
PROFILE="${PROFILE:-custom}"

command -v arduino-cli >/dev/null 2>&1 || {
  echo "error: arduino-cli not found in PATH" >&2; exit 127;
}

case "$PROFILE" in
  custom|pcb|pca10056)
    EXTRA="-DDEBUG_LEVEL=0 -DBOARD_PROFILE=2"
    ;;
  feather|feather52840)
    EXTRA="-DDEBUG_LEVEL=0"
    ;;
  *)
    echo "unknown profile: $PROFILE" >&2; usage; exit 1
    ;;
esac

[[ -n "$BAT_CAL" ]] && EXTRA="$EXTRA -DBATTERY_ADC_CAL_MV=${BAT_CAL}"

COMPILE_ARGS=(compile --fqbn "$FQBN")
[[ $CLEAN -eq 1 ]] && COMPILE_ARGS+=(--clean)
if [[ -n "$PORT" ]]; then
  COMPILE_ARGS+=(--upload -p "$PORT")
  ACTION="compile + flash"
else
  ACTION="compile only"
fi
COMPILE_ARGS+=(--build-property "compiler.cpp.extra_flags=${EXTRA}" "$SKETCH")

echo "profile=$PROFILE  action=$ACTION  extra='${EXTRA}'"
arduino-cli "${COMPILE_ARGS[@]}"

if [[ -z "$PORT" ]]; then
  echo
  echo "Compile OK. To flash when USB is connected (RESET double-tap if bootloader):"
  echo "  scripts/compile-production-firmware.sh $PROFILE -p /dev/cu.usbmodemXXXX"
fi
