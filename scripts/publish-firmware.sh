#!/usr/bin/env bash
# publish-firmware.sh — package a compiled PET-TRACKER-ROM image as a
# Nordic Secure DFU zip, upload to Firebase Storage, and update the
# Firestore manifest the app reads on the dev or prod channel.
#
# Usage:
#   # Build firmware first, then run:
#   arduino-cli compile --fqbn adafruit:nrf52:pca10056 \
#     --output-dir build/firmware-publish hardware/firmware
#
#   scripts/publish-firmware.sh --channel dev   [--zip <path>] [--notes "..."]
#   scripts/publish-firmware.sh --channel prod  --version 0.2.0 \
#                               [--zip <path>] [--notes "..."]
#
# Prerequisites (one-time):
#   npm install -g firebase-tools         # for `firebase` CLI
#   firebase login                        # browser auth
#   firebase use <project-id>             # set the default Firebase project
#   (Optional) install Google Cloud SDK for `gsutil`. Without it the
#   script falls back to printing console-upload instructions.
#
# Flow:
#   1. Resolve the DFU `.zip` to upload. Default: the most recent
#      `firmware.ino.zip` produced by `arduino-cli compile` (the Adafruit
#      post-build hook already packages it in Nordic DFU format — we do
#      NOT re-package). Override with --zip <path>.
#   2. Compute sha256 of the zip.
#   3. Determine the version:
#        prod  → --version is required; must match an annotated git tag.
#        dev   → derived as `{FW_VERSION_STR}-dev-{utc-ts}-{shortsha}`.
#   4. Upload to gs://<bucket>/firmware/<channel>/<storage-path>/petrom.zip
#      via `gsutil cp` if available, or fall back to a console-upload
#      walkthrough printed at the end.
#   5. Print the Firestore manifest doc (paste into the console at
#      firmware/<channel>). The firebase CLI has no `firestore:set`, so
#      manifest writes are manual until we wire a Node helper.
#
# Channel rules (see firestore.rules + storage.rules):
#   - World-readable for both channels (anyone with the app can pull).
#   - Write-only by a service account; this script assumes the calling
#     user is authenticated with sufficient privilege via `firebase login`.

set -euo pipefail

# ── Args ──────────────────────────────────────────────────────────────────
CHANNEL=""
VERSION=""
ZIP_PATH=""
NOTES=""

while [ $# -gt 0 ]; do
  case "$1" in
    --channel) CHANNEL="${2:-}"; shift 2 ;;
    --channel=*) CHANNEL="${1#--channel=}"; shift ;;
    --version) VERSION="${2:-}"; shift 2 ;;
    --version=*) VERSION="${1#--version=}"; shift ;;
    --zip) ZIP_PATH="${2:-}"; shift 2 ;;
    --zip=*) ZIP_PATH="${1#--zip=}"; shift ;;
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
need shasum
need jq
# firebase, gsutil, and adafruit-nrfutil are all OPTIONAL:
#   - firebase CLI is only needed for `firebase use` if we can't read
#     project_id from .firebaserc (which we can on this repo).
#   - gsutil triggers the legacy upload path; with the firebase-admin
#     Node helper set up we don't need it.
#   - adafruit-nrfutil is replaced by arduino-cli's own post-build hook
#     which already produces a Nordic DFU zip at firmware.ino.zip.

# ── Resolve repo root + paths ─────────────────────────────────────────────
repo_root=$(git rev-parse --show-toplevel)
cd "$repo_root"

if [ -z "$ZIP_PATH" ]; then
  # Most recently-built Nordic DFU zip from arduino-cli output dir.
  ZIP_PATH=$(ls -1t build/firmware-publish/firmware.ino.zip 2>/dev/null | head -n1 || true)
fi
if [ -z "$ZIP_PATH" ] || [ ! -f "$ZIP_PATH" ]; then
  echo "error: no DFU zip found. Build firmware first:" >&2
  echo "  arduino-cli compile --fqbn adafruit:nrf52:pca10056 \\" >&2
  echo "    --output-dir build/firmware-publish hardware/firmware" >&2
  echo "Or pass --zip <path>." >&2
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

# ── Stage the DFU zip under a versioned name ──────────────────────────────
# Persistent path (not mktemp) so the file survives for manual upload when
# automated upload isn't available. Copy the input zip to a versioned name
# so multiple builds don't clobber each other.
out_dir="${repo_root}/build/firmware-publish"
mkdir -p "$out_dir"
zip_path="$out_dir/petrom-${CHANNEL}-${VERSION}.zip"

cp "$ZIP_PATH" "$zip_path"
echo "→ staged $ZIP_PATH → $zip_path"

# ── sha256 ────────────────────────────────────────────────────────────────
sha256=$(shasum -a 256 "$zip_path" | awk '{print $1}')
echo "→ sha256 $sha256"

# ── Compute storage path + Firestore manifest ─────────────────────────────
case "$CHANNEL" in
  prod) storage_dir="firmware/prod/v${VERSION}" ;;
  dev)  storage_dir="firmware/dev/${VERSION}" ;;
esac
storage_path="${storage_dir}/petrom.zip"

# Resolve the Firebase project id. Prefer .firebaserc (committed, stable);
# fall back to `firebase use` if the CLI is around. The Node helper does
# the same lookup independently when writing the manifest.
project_id=""
if [ -f "${repo_root}/.firebaserc" ]; then
  project_id=$(jq -r '.projects.default // empty' "${repo_root}/.firebaserc" 2>/dev/null || true)
fi
if [ -z "$project_id" ] && command -v firebase >/dev/null 2>&1; then
  project_id=$(firebase use 2>/dev/null | head -1 | awk '{print $NF}')
fi
if [ -z "$project_id" ]; then
  echo "error: could not resolve Firebase project id (no .firebaserc + no firebase CLI)" >&2
  exit 2
fi
bucket="gs://${project_id}.appspot.com"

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
    gitSha: (if $channel == "dev" then $gitSha else null end),
    builtBy: (if $channel == "dev" then $builtBy else null end),
  } | with_entries(select(.value != null))')

manifest_file="$out_dir/manifest-${CHANNEL}.json"
echo "$manifest" > "$manifest_file"

# ── Auto-publish via firebase-admin Node helper (preferred path) ──────────
# Three preconditions:
#   1. scripts/firebase/node_modules exists (one-time `npm install`).
#   2. A service account JSON is reachable via --service-account /
#      $GOOGLE_APPLICATION_CREDENTIALS / .firebase/service-account.json.
#   3. `node` is on PATH.
# If any of these is missing, fall back to the gsutil path; if gsutil is
# also missing, print console instructions for fully-manual upload.

auto_publish() {
  local helper_dir="${repo_root}/scripts/firebase"
  if [ ! -d "${helper_dir}/node_modules" ]; then
    return 1
  fi
  if ! command -v node >/dev/null 2>&1; then
    return 1
  fi
  # Probe service account locations (matches publish.mjs default).
  if [ -n "${GOOGLE_APPLICATION_CREDENTIALS:-}" ] && [ -f "$GOOGLE_APPLICATION_CREDENTIALS" ]; then
    :
  elif [ -f "${repo_root}/.firebase/service-account.json" ]; then
    :
  else
    return 1
  fi
  echo "→ auto-publishing via scripts/firebase/publish.mjs"
  node "${helper_dir}/publish.mjs" \
    --zip "$zip_path" \
    --storage-path "$storage_path" \
    --manifest "$manifest_file" \
    --manifest-doc "firmware/${CHANNEL}"
}

upload_done=0
manifest_written=0

if auto_publish; then
  upload_done=1
  manifest_written=1
elif command -v gsutil >/dev/null 2>&1; then
  echo "→ uploading via gsutil (manifest write still manual)"
  gsutil cp "$zip_path" "${bucket}/${storage_path}" >/dev/null
  upload_done=1
fi

# ── Final summary ─────────────────────────────────────────────────────────
echo
echo "================================================================"
echo "Channel:       $CHANNEL"
echo "Version:       $VERSION"
echo "sha256:        $sha256"
echo "Zip:           $zip_path"
echo "Storage path:  ${bucket}/${storage_path}"
echo "Manifest doc:  firmware/${CHANNEL}"
echo "Manifest JSON: $manifest_file"
echo "================================================================"

if [ "$upload_done" = "1" ] && [ "$manifest_written" = "1" ]; then
  echo "✓ Fully published — Storage upload + Firestore manifest both done."
  echo "  The app's '$CHANNEL' channel 'Check for update' should surface this build."
  exit 0
fi

echo
if [ "$upload_done" = "0" ]; then
  echo "NEXT — Storage upload (no auto-publish / no gsutil; do it via console):"
  echo "  1. Open https://console.firebase.google.com/project/${project_id}/storage"
  echo "  2. Navigate into the 'firmware/${CHANNEL}/' folder (create it if missing)."
  echo "  3. Click 'Upload file' and pick:"
  echo "       $zip_path"
  echo "  4. Rename the uploaded file to:  petrom.zip"
  echo "     (final path must be exactly: ${storage_path})"
  echo
fi

echo "NEXT — Firestore manifest doc (no auto-publish; do it via console):"
echo "  1. Open https://console.firebase.google.com/project/${project_id}/firestore"
echo "  2. Add or update document at path:  firmware/${CHANNEL}"
echo "  3. Set the fields exactly per:"
echo "       $manifest_file"
echo
echo "Manifest preview:"
jq . "$manifest_file"
echo
echo "Tip: to make this fully automatic next time, set up the Node helper:"
echo "  cd scripts/firebase && npm install"
echo "  Then download a service account JSON to .firebase/service-account.json"
echo "  (see scripts/firebase/README.md)."
