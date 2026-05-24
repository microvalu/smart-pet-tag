#!/usr/bin/env bash
# compile-production-firmware.sh — build & flash PET-TRACKER-ROM with
# production-safe defaults and per-flag overrides.
#
# Usage (from repo root or anywhere):
#   scripts/firmware/compile-production-firmware.sh                              # compile only, custom PCB
#   scripts/firmware/compile-production-firmware.sh -p PORT                       # compile + flash, custom PCB
#   scripts/firmware/compile-production-firmware.sh feather -p PORT               # Feather dev board, flash
#   scripts/firmware/compile-production-firmware.sh bench -p PORT                 # custom PCB + DEBUG_LEVEL=3
#   scripts/firmware/compile-production-firmware.sh -p PORT --format-fs           # one-shot LittleFS recovery
#
# DFU mode requirement (when -p is set):
#   The FQBN `adafruit:nrf52:pca10056` has `use_1200bps_touch=false`, so the
#   tag must already be in DFU before this script flashes. Steps:
#     1. Double-tap RESET on the tag (red LED breathes = bootloader);
#     2. Confirm `arduino-cli board list` shows board name "Unknown" for the port;
#     3. Then run this script with `-p PORT`.
#   If the tag is unresponsive (#34 LittleFS-corruption class), see --format-fs.
#
# Profiles (positional, default `custom`):
#   custom | pcb | pca10056    custom collar PCB; BOARD_PROFILE=2, DEBUG_LEVEL=0, DC-DC OFF
#   bench  | custom-debug      same as custom + DEBUG_LEVEL=3 (serial INFO logs)
#   feather | feather52840     Adafruit Feather nRF52840 dev board, DEBUG_LEVEL=0
#   feather-debug              Feather + DEBUG_LEVEL=3
#
# Build-flag overrides (combine freely; override profile defaults):
#   -p,  --port PORT           USB port (e.g. /dev/cu.usbmodem11101); if set, flash after compile
#   -c,  --clean               arduino-cli compile --clean (skip cache; force full rebuild)
#   -b,  --bat-cal MV          -DBATTERY_ADC_CAL_MV=MV (signed mV offset; calibrate vs multimeter)
#        --debug-level N       -DDEBUG_LEVEL=N  (0=NONE 1=ERROR 2=WARN 3=INFO 4=VERBOSE)
#        --dc-dc on|off        -DPOWER_DC_DC_ENABLE=true|false. Default OFF on custom PCB
#                              until the DC-DC inductor/cap network is verified against
#                              Nordic's reference design and populated BOM. Field bring-up
#                              showed BLE advertising fails when this is enabled without
#                              the proper external L/C — leaving it OFF is the only known-
#                              stable production setting on the current PCB rev.
#        --imu-irq on|off      -DPOWER_IMU_USE_INTERRUPT=true|false (default on; off → polling)
#        --sleep on|off        -DPOWER_USE_SLEEP=true|false (default on; off → busy delay,
#                              eliminates one SoftDevice path during diagnostics)
#        --tx-power N          -DBLE_TX_POWER=N (dBm; valid: -40,-20,-16,-12,-8,-4,0,+4)
#        --wall-speedup N      -DWALL_TIME_SPEEDUP=N (1=real time, 3600=bench: ~1 stored hour/sec)
#        --store-bucket SEC    -DSTORE_BUCKET_SECONDS=SEC (3600=hourly, 60=minute buckets)
#        --clear-storage       -DFIRMWARE_CLEAR_STORAGE_ON_BOOT=true (one-shot wipe of hour log
#                              + last sync after mount; KEEPS calibration; reflash without after)
#        --format-fs           -DFIRMWARE_FORMAT_FS_ON_BOOT=true (one-shot LittleFS recovery for
#                              "block < lfs->cfg->block_count" mount asserts; force-formats the
#                              filesystem BEFORE mount; wipes EVERYTHING including calibration;
#                              reflash without after. Requires storage.cpp to honor the flag.)
#        --opt LEVEL           Override the BSP's `compiler.optimization_flag`. Defaults
#                              to `-Ofast` (matches the Adafruit nRF52 BSP). Applies to
#                              every C/C++/asm unit the BSP recompiles — sketch, TinyUSB,
#                              LittleFS, FreeRTOS, BLE wrappers. Precompiled `.a` archives
#                              (e.g. nRFCrypto) are unaffected. Accepts any GCC -O level
#                              (`-Os`, `-O2`, `-O3`, `-Ofast`, `-O0`). WARNING: `-Os`
#                              produced a binary that didn't boot on the custom PCB (commit
#                              bc193ab + 3.0.2 prod publish). Don't ship a non-default
#                              level without bench-flashing via USB DFU first.
#   -h,  --help                Show this help and exit.
#
# Examples:
#   # Production flash to a custom PCB (manual double-tap RESET first)
#   scripts/firmware/compile-production-firmware.sh -p /dev/cu.usbmodem11101
#
#   # Bench with INFO-level serial logs
#   scripts/firmware/compile-production-firmware.sh bench -p /dev/cu.usbmodem11101
#
#   # LittleFS-corrupted-tag recovery (two-step: recover, then production)
#   scripts/firmware/compile-production-firmware.sh -p /dev/cu.usbmodem11101 --format-fs
#   scripts/firmware/compile-production-firmware.sh -p /dev/cu.usbmodem11101
#
#   # Diagnostic safe-mode build (everything risky disabled)
#   scripts/firmware/compile-production-firmware.sh bench -p /dev/cu.usbmodem11101 \
#     --dc-dc off --imu-irq off --sleep off
#
# Prereqs: arduino-cli + Adafruit nRF52 core. One-time install:
#   arduino-cli config init
#   arduino-cli config add board_manager.additional_urls \
#     https://adafruit.github.io/arduino-board-index/package_adafruit_index.json
#   arduino-cli core update-index
#   arduino-cli core install adafruit:nrf52
#
# Note on the compile/upload split:
#   The script runs `arduino-cli compile` and `arduino-cli upload` as TWO
#   sequential calls (not the combined `compile --upload`). Reason: the
#   compile phase takes 10–30 s, and during that gap a tag whose previous
#   flash was incomplete can cycle through its bootloader → partial-app →
#   reset boot-loop, eating the DFU window before the upload phase begins.
#   Keeping them separate means the DFU transfer starts within ~1 s of the
#   bootloader being addressed — well inside the stable window. Build flags
#   only go to the compile step (where they matter); upload reads the cached
#   binary and doesn't need them.

set -euo pipefail

# Adafruit nRF52 post-build hooks use Python Click; ASCII locale breaks them.
export LC_ALL="${LC_ALL:-C.UTF-8}"
export LANG="${LANG:-C.UTF-8}"

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
SKETCH="$ROOT/hardware/firmware/firmware.ino"
FQBN="adafruit:nrf52:pca10056"

PROFILE=""
PORT=""
CLEAN=0
BAT_CAL=""
DEBUG_LEVEL=""
BOARD_PROFILE_FLAG=""
DC_DC=""
IMU_IRQ=""
SLEEP=""
TX_POWER=""
WALL_SPEEDUP=""
STORE_BUCKET=""
CLEAR_STORAGE=0
FORMAT_FS=0
# Default matches the Adafruit nRF52 BSP's `compiler.optimization_flag=-Ofast`.
# Tried defaulting to -Os (commit bc193ab) for OTA payload savings (~22%); the
# resulting binary flashed cleanly but didn't boot — the BSP/SoftDevice/BLE
# stack has at least one optimization-level dependency under -Os we haven't
# isolated yet. Default is back to -Ofast until that's pinned down.
OPT="-Ofast"

usage() {
  awk 'NR>1 && /^#/ {sub(/^# ?/, ""); print; next} NR>1 {exit}' "$0"
}

# on/off/true/false/1/0/yes/no → true|false. Empty input → empty output.
norm_bool() {
  local v
  v=$(printf '%s' "$1" | tr '[:upper:]' '[:lower:]')
  case "$v" in
    on|true|1|yes)  echo true ;;
    off|false|0|no) echo false ;;
    "")             echo "" ;;
    *) echo "invalid bool '$1' (use on|off)" >&2; exit 1 ;;
  esac
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    -p|--port)         PORT="${2:?}"; shift 2 ;;
    -c|--clean)        CLEAN=1; shift ;;
    -b|--bat-cal)      BAT_CAL="${2:?}"; shift 2 ;;
    --debug-level)     DEBUG_LEVEL="${2:?}"; shift 2 ;;
    --dc-dc)           DC_DC="${2:?}"; shift 2 ;;
    --imu-irq)         IMU_IRQ="${2:?}"; shift 2 ;;
    --sleep)           SLEEP="${2:?}"; shift 2 ;;
    --tx-power)        TX_POWER="${2:?}"; shift 2 ;;
    --wall-speedup)    WALL_SPEEDUP="${2:?}"; shift 2 ;;
    --store-bucket)    STORE_BUCKET="${2:?}"; shift 2 ;;
    --clear-storage)   CLEAR_STORAGE=1; shift ;;
    --format-fs)       FORMAT_FS=1; shift ;;
    --opt)             OPT="${2:?}"; shift 2 ;;
    -h|--help)         usage; exit 0 ;;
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

# Normalize boolean inputs from the CLI before profile defaults fill in.
DC_DC=$(norm_bool "$DC_DC")
IMU_IRQ=$(norm_bool "$IMU_IRQ")
SLEEP=$(norm_bool "$SLEEP")

# Profile-specific defaults — only applied when the corresponding override flag
# was NOT set on the command line (parameter-expansion :- preserves CLI values).
case "$PROFILE" in
  custom|pcb|pca10056)
    BOARD_PROFILE_FLAG="${BOARD_PROFILE_FLAG:-2}"
    DEBUG_LEVEL="${DEBUG_LEVEL:-0}"
    DC_DC="${DC_DC:-false}"
    ;;
  bench|custom-debug)
    BOARD_PROFILE_FLAG="${BOARD_PROFILE_FLAG:-2}"
    DEBUG_LEVEL="${DEBUG_LEVEL:-3}"
    DC_DC="${DC_DC:-false}"
    ;;
  feather|feather52840)
    DEBUG_LEVEL="${DEBUG_LEVEL:-0}"
    # BOARD_PROFILE_FLAG empty → firmware default (Feather=1).
    # DC_DC empty → firmware default for Feather (true; Feather has the L/C network).
    ;;
  feather-debug)
    DEBUG_LEVEL="${DEBUG_LEVEL:-3}"
    ;;
  *)
    echo "unknown profile: $PROFILE" >&2; usage; exit 1
    ;;
esac

# Build the EXTRA flags string from defaults + overrides.
EXTRA="-DDEBUG_LEVEL=${DEBUG_LEVEL}"
[[ -n "$BOARD_PROFILE_FLAG" ]] && EXTRA="$EXTRA -DBOARD_PROFILE=${BOARD_PROFILE_FLAG}"
[[ -n "$DC_DC"              ]] && EXTRA="$EXTRA -DPOWER_DC_DC_ENABLE=${DC_DC}"
[[ -n "$IMU_IRQ"            ]] && EXTRA="$EXTRA -DPOWER_IMU_USE_INTERRUPT=${IMU_IRQ}"
[[ -n "$SLEEP"              ]] && EXTRA="$EXTRA -DPOWER_USE_SLEEP=${SLEEP}"
[[ -n "$TX_POWER"           ]] && EXTRA="$EXTRA -DBLE_TX_POWER=${TX_POWER}"
[[ -n "$BAT_CAL"            ]] && EXTRA="$EXTRA -DBATTERY_ADC_CAL_MV=${BAT_CAL}"
[[ -n "$WALL_SPEEDUP"       ]] && EXTRA="$EXTRA -DWALL_TIME_SPEEDUP=${WALL_SPEEDUP}"
[[ -n "$STORE_BUCKET"       ]] && EXTRA="$EXTRA -DSTORE_BUCKET_SECONDS=${STORE_BUCKET}"
[[ "$CLEAR_STORAGE" -eq 1   ]] && EXTRA="$EXTRA -DFIRMWARE_CLEAR_STORAGE_ON_BOOT=true"
[[ "$FORMAT_FS"     -eq 1   ]] && EXTRA="$EXTRA -DFIRMWARE_FORMAT_FS_ON_BOOT=true"

ACTION="compile only"
[[ -n "$PORT" ]] && ACTION="compile + flash"

cat <<EOF
profile        = $PROFILE
action         = $ACTION
fqbn           = $FQBN
port           = ${PORT:-<none>}
optimization   = ${OPT}
extra_flags    = ${EXTRA}
EOF
echo

# ── Phase 1: compile only ──────────────────────────────────────────
# Build flags go here (the compile cares about them); the cache writes a
# DFU package alongside the .hex, which `upload` will pick up below.
#
# Optimization override note:
#   The Adafruit nRF52 BSP exposes a single `compiler.optimization_flag`
#   property (default `-Ofast`) that platform.txt substitutes into both
#   `recipe.c.o.pattern` (via build.flags.nrf) and `recipe.cpp.o.pattern`.
#   Overriding it via `--build-property` is the only way to affect the
#   BSP/TinyUSB/LittleFS/FreeRTOS sources too — `compiler.cpp.extra_flags`
#   alone only reaches the sketch, leaving the bulk of the binary untouched.
#   (Note: precompiled libraries like nRFCrypto are linked as pre-built `.a`
#   archives and remain at the optimization level they were shipped with.)
COMPILE_ARGS=(compile --fqbn "$FQBN")
[[ $CLEAN -eq 1 ]] && COMPILE_ARGS+=(--clean)
COMPILE_ARGS+=(
  --build-property "compiler.optimization_flag=${OPT}"
  --build-property "compiler.cpp.extra_flags=${EXTRA}"
  "$SKETCH"
)
arduino-cli "${COMPILE_ARGS[@]}"

# ── Phase 2: upload (only when -p) ─────────────────────────────────
# Run as a SEPARATE arduino-cli call so the DFU transfer starts within
# ~1 s of the bootloader being addressed. With `compile --upload` the
# compile step's 10–30 s delay was reliably colliding with the
# bootloader's partial-app boot-loop and breaking the DFU session
# mid-transfer (different byte position every retry). The split keeps
# the DFU window stable.
if [[ -n "$PORT" ]]; then
  echo
  echo "Reminder: tag must be in DFU mode before flashing. Double-tap RESET first;"
  echo "          \`arduino-cli board list\` should show board name 'Unknown' for $PORT."
  echo
  arduino-cli upload --fqbn "$FQBN" -p "$PORT" "$SKETCH"
fi

echo
echo "Done."
if [[ -z "$PORT" ]]; then
  echo "To flash when USB is connected (RESET double-tap if bootloader):"
  echo "  $0 $PROFILE -p /dev/cu.usbmodemXXXX"
fi
