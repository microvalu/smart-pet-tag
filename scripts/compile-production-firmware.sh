#!/usr/bin/env bash
# compile-production-firmware.sh — build PET-TRACKER-ROM with production-like flags.
#
# Usage (from repo root):
#   scripts/compile-production-firmware.sh              # custom PCB, silent UART / no CDC wait
#   scripts/compile-production-firmware.sh feather     # Adafruit Feather nRF52840 profile
#
# Prereqs: arduino-cli, core `adafruit:nrf52` (see README_SKETCH.md).
#
# Flash when the tag is on USB (double-tap reset for bootloader if needed):
#   arduino-cli upload -p /dev/cu.usbmodemXXXX --fqbn adafruit:nrf52:pca10056 \
#     hardware/firmware/firmware.ino
# Use the .hex/.zip path printed after a successful compile if you prefer nrfutil.

set -euo pipefail

# Adafruit nRF52 post-build hooks use Python Click; ASCII locale breaks the build.
export LC_ALL="${LC_ALL:-C.UTF-8}"
export LANG="${LANG:-C.UTF-8}"

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SKETCH="$ROOT/hardware/firmware/firmware.ino"
FQBN="adafruit:nrf52:pca10056"

PROFILE="${1:-custom}"
case "$PROFILE" in
  custom|pcb|pca10056)
    # BOARD_PROFILE_CUSTOM_PCB == 2 in config.h
    EXTRA="-DDEBUG_LEVEL=0 -DBOARD_PROFILE=2"
    UPLOAD_EXTRA="${EXTRA}"
    ;;
  feather|feather52840)
    EXTRA="-DDEBUG_LEVEL=0"
    UPLOAD_EXTRA="${EXTRA}"
    ;;
  *)
    echo "usage: $0 [feather|custom]" >&2
    exit 1
    ;;
esac

echo "Building production (DEBUG_LEVEL=0) profile=$PROFILE ..."
arduino-cli compile --fqbn "$FQBN" \
  --build-property "compiler.cpp.extra_flags=${EXTRA}" \
  "$SKETCH"

echo "OK — to compile + flash in one step (board on USB, RESET double-tap if needed):"
echo "  LC_ALL=C.UTF-8 LANG=C.UTF-8 arduino-cli compile --upload \\"
echo "    -p /dev/cu.usbmodemXXXX --fqbn $FQBN \\"
echo "    --build-property \"compiler.cpp.extra_flags=${UPLOAD_EXTRA}\" \\"
echo "    \"$SKETCH\""
