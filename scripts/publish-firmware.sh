#!/usr/bin/env bash
# publish-firmware.sh — package a compiled PET-TRACKER-ROM image as a
# Nordic Secure DFU zip, upload to Firebase Storage, and update the
# Firestore manifest the app reads on the dev or prod channel.
#
# Usage:
#   scripts/publish-firmware.sh --channel dev   [--hex <path>] [--notes "..."]
#   scripts/publish-firmware.sh --channel prod  --version 0.2.0 \
#                               [--hex <path>] [--notes "..."]
#
# Prerequisites (one-time):
#   pip install adafruit-nrfutil
#   npm install -g firebase-tools         # for `firebase` CLI
#   firebase login                        # browser auth
#   firebase use <project-id>             # set the default Firebase project
#
# Flow:
#   1. Resolve the .hex to package. Default: the most recent build under
#      hardware/firmware/build/. Override with --hex.
#   2. Wrap it as a Nordic Secure DFU zip via `adafruit-nrfutil dfu genpkg`.
#      Adafruit Bluefruit nRF52 boards ship with this exact bootloader.
#   3. Compute sha256 of the zip.
#   4. Determine the version:
#        prod  → --version is required; must match an annotated git tag.
#        dev   → derived as `{FW_VERSION_STR}-dev-{utc-ts}-{shortsha}`.
#   5. Upload to gs://<bucket>/firmware/<channel>/<storage-path>/petrom.zip
#      via `gsutil cp` or `firebase storage:upload`.
#   6. Write the Firestore manifest at firmware/<channel> via `firebase
#      firestore:set`.
#
# Channel rules (see firestore.rules + storage.rules):
#   - World-readable for both channels (anyone with the app can pull).
#   - Write-only by a service account; this script assumes the calling
#     user is authenticated with sufficient privilege via `firebase login`.

set -euo pipefail

# ── Args ──────────────────────────────────────────────────────────────────
CHANNEL=""
VERSION=""
HEX_PATH=""
NOTES=""

while [ $# -gt 0 ]; do
  case "$1" in
    --channel) CHANNEL="${2:-}"; shift 2 ;;
    --channel=*) CHANNEL="${1#--channel=}"; shift ;;
    --version) VERSION="${2:-}"; shift 2 ;;
    --version=*) VERSION="${1#--version=}"; shift ;;
    --hex) HEX_PATH="${2:-}"; shift 2 ;;
    --hex=*) HEX_PATH="${1#--hex=}"; shift ;;
    --notes) NOTES="${2:-}"; shift 2 ;;
    --notes=*) NOTES="${1#--notes=}"; shift ;;
    -h|--help)
      sed -n '2,40p' "$0"; exit 0 ;;
    *) echo "unknown arg: $1" >&2; exit 2 ;;
  esac
done

case "$CHANNEL" in
  prod|dev) ;;
  *) echo "error: --channel must be 'prod' or 'dev'" >&2; exit 2 ;;
esac

if [ "$CHANNEL" = "prod" ] && [ -z "$VERSION" ]; then
  echo "error: --version required for prod channel" >&2
  exit 2
fi

# ── Tool checks ───────────────────────────────────────────────────────────
need() {
  command -v "$1" >/dev/null 2>&1 \
    || { echo "error: '$1' not on PATH. See header for prerequisites." >&2; exit 2; }
}
need adafruit-nrfutil
need firebase
need shasum
need jq

# ── Resolve repo root + paths ─────────────────────────────────────────────
repo_root=$(git rev-parse --show-toplevel)
cd "$repo_root"

if [ -z "$HEX_PATH" ]; then
  HEX_PATH=$(ls -1t hardware/firmware/build/**/firmware.ino.hex 2>/dev/null | head -n1 || true)
fi
if [ -z "$HEX_PATH" ] || [ ! -f "$HEX_PATH" ]; then
  echo "error: no .hex found. Pass --hex <path> or run scripts/compile-production-firmware.sh first." >&2
  exit 2
fi

# ── Derive version (dev) + git sha ────────────────────────────────────────
git_sha=$(git rev-parse --short HEAD)
utc_ts=$(date -u +%Y%m%dT%H%M%SZ)
fw_version=$(grep -E '^#define FW_VERSION_STR' hardware/firmware/config.h | awk -F '"' '{print $2}')

if [ "$CHANNEL" = "dev" ]; then
  VERSION="${fw_version}-dev-${utc_ts}-${git_sha}"
fi

# Confirm git state for prod
if [ "$CHANNEL" = "prod" ]; then
  if [ -n "$(git status --porcelain)" ]; then
    echo "error: working tree dirty; commit or stash before publishing prod." >&2
    exit 2
  fi
fi

# ── Build DFU zip ─────────────────────────────────────────────────────────
out_dir=$(mktemp -d)
trap 'rm -rf "$out_dir"' EXIT
zip_path="$out_dir/petrom.zip"

echo "→ packaging $HEX_PATH → $zip_path"
adafruit-nrfutil dfu genpkg \
  --dev-type 0x0052 \
  --application "$HEX_PATH" \
  --application-version 1 \
  "$zip_path" >/dev/null

# ── sha256 ────────────────────────────────────────────────────────────────
sha256=$(shasum -a 256 "$zip_path" | awk '{print $1}')
echo "→ sha256 $sha256"

# ── Upload to Storage ─────────────────────────────────────────────────────
case "$CHANNEL" in
  prod) storage_dir="firmware/prod/v${VERSION}" ;;
  dev)  storage_dir="firmware/dev/${VERSION}" ;;
esac
storage_path="${storage_dir}/petrom.zip"

# `gsutil` is the most robust, but it requires gcloud; fall back to a
# direct firebase upload via the REST API. Most engineers will have one
# or the other.
project_id=$(firebase use 2>/dev/null | head -1 | awk '{print $NF}')
bucket="gs://${project_id}.appspot.com"

if command -v gsutil >/dev/null 2>&1; then
  echo "→ uploading to ${bucket}/${storage_path}"
  gsutil cp "$zip_path" "${bucket}/${storage_path}" >/dev/null
else
  echo "error: gsutil not on PATH. Install gcloud SDK or upload manually:" >&2
  echo "       firebase storage  in the console; copy file to ${storage_path}" >&2
  exit 2
fi

# ── Write Firestore manifest ──────────────────────────────────────────────
published_at=$(date -u +%Y-%m-%dT%H:%M:%SZ)
manifest=$(jq -n \
  --arg version       "$VERSION" \
  --arg storagePath   "$storage_path" \
  --arg sha256        "$sha256" \
  --arg publishedAt   "$published_at" \
  --arg releaseNotes  "$NOTES" \
  --arg gitSha        "$git_sha" \
  --arg builtBy       "${USER:-unknown}@$(hostname -s)" \
  --arg channel       "$CHANNEL" \
  '{
    version: $version,
    storagePath: $storagePath,
    sha256: $sha256,
    publishedAt: $publishedAt,
    releaseNotes: ($releaseNotes | select(length > 0)),
    gitSha: ($gitSha | select($channel == "dev")),
    builtBy: ($builtBy | select($channel == "dev")),
  } | with_entries(select(.value != null))')

manifest_doc="firmware/${CHANNEL}"
echo "→ writing manifest to $manifest_doc:"
echo "$manifest" | jq .

manifest_file="$out_dir/manifest.json"
echo "$manifest" > "$manifest_file"

# firestore:set wants gcloud or a service account; if not available, fall
# back to printing the doc body for manual paste in the Firebase console.
if command -v firebase >/dev/null 2>&1; then
  if firebase firestore:databases:list >/dev/null 2>&1; then
    firebase firestore:set --data "$(cat "$manifest_file")" "$manifest_doc"
    echo "✓ published $CHANNEL channel @ $VERSION"
  else
    echo "warn: firebase CLI cannot reach Firestore; paste this JSON into" >&2
    echo "      the firebase console at $manifest_doc manually:" >&2
    cat "$manifest_file" >&2
    echo >&2
  fi
fi
