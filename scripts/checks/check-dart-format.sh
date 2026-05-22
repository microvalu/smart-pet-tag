#!/usr/bin/env bash
# Detect Dart files that `dart format` would change.
#
# Two modes:
#
#   --mode=ci
#     Run `dart format --output=none --set-exit-if-changed .` and exit
#     with its status. Print the changed-file list on failure.
#
#   --mode=claude-stop
#     Same detection, but emits a JSON decision:block reminder for the
#     Claude Code Stop hook when format would change one or more files.
#     Best-effort silent: missing `dart` / `flutter` no-ops cleanly. Loop-
#     guarded by a per-session sentinel keyed by the file set so the same
#     drift doesn't re-fire turn after turn.
#
# Why this matters: the repo's CI gate (.github/workflows/ci.yml) runs
# `dart format --set-exit-if-changed .` and fails the PR if anything is
# off. Catching the same condition at the Stop boundary saves a
# round-trip through CI.

set -eu

MODE=""
while [ $# -gt 0 ]; do
  case "$1" in
    --mode=*) MODE="${1#--mode=}"; shift ;;
    --mode)   MODE="${2:-}"; shift 2 ;;
    *) echo "usage: $0 --mode=(ci|claude-stop)" >&2; exit 2 ;;
  esac
done

case "$MODE" in
  ci|claude-stop) ;;
  *) echo "error: --mode must be 'ci' or 'claude-stop'" >&2; exit 2 ;;
esac

# Resolve a `dart` executable. Prefer one bundled with Flutter (the repo
# pins a specific Flutter version in CI; mismatched dart versions can
# disagree on formatting).
DART_BIN=""
if command -v flutter >/dev/null 2>&1; then
  flutter_path=$(command -v flutter)
  candidate="$(dirname "$flutter_path")/dart"
  [ -x "$candidate" ] && DART_BIN="$candidate"
fi
[ -z "$DART_BIN" ] && [ -x "/Applications/flutter/bin/dart" ] && DART_BIN="/Applications/flutter/bin/dart"
[ -z "$DART_BIN" ] && [ -x "$HOME/flutter/bin/dart" ] && DART_BIN="$HOME/flutter/bin/dart"
[ -z "$DART_BIN" ] && command -v dart >/dev/null 2>&1 && DART_BIN="$(command -v dart)"

if [ -z "$DART_BIN" ]; then
  if [ "$MODE" = "claude-stop" ]; then
    exit 0
  fi
  echo "error: dart executable not found (looked for flutter/dart, /Applications/flutter, ~/flutter)" >&2
  exit 2
fi

git_root=$(git rev-parse --show-toplevel 2>/dev/null) || {
  [ "$MODE" = "claude-stop" ] && exit 0
  echo "not a git repository" >&2; exit 2
}
cd "$git_root"

SESSION_ID="anon"
if [ "$MODE" = "claude-stop" ]; then
  command -v jq >/dev/null 2>&1     || exit 0
  command -v shasum >/dev/null 2>&1 || exit 0
  hook_stdin=$(cat 2>/dev/null || true)
  if [ -n "$hook_stdin" ]; then
    sid=$(printf '%s' "$hook_stdin" | jq -r '.session_id // empty' 2>/dev/null || true)
    [ -n "$sid" ] && SESSION_ID="$sid"
  fi
fi

# `dart format --output=none --set-exit-if-changed .` prints "Changed
# <path>" lines for files it would rewrite, and exits 1 if any.
out=$("$DART_BIN" format --output=none --set-exit-if-changed . 2>&1) || rc=$?
rc="${rc:-0}"

if [ "$rc" -eq 0 ]; then
  exit 0
fi

if [ "$rc" -ne 1 ]; then
  # Real failure (analyzer crashed, etc.). Surface it in CI; stay silent
  # for the Stop hook.
  if [ "$MODE" = "ci" ]; then
    echo "dart format failed with rc=$rc:" >&2
    echo "$out" >&2
    exit "$rc"
  fi
  exit 0
fi

# Extract just the changed-file list.
changed=$(printf '%s\n' "$out" | awk '/^Changed / { sub(/^Changed /, ""); print }' | sort -u)
[ -z "$changed" ] && exit 0

case "$MODE" in
  ci)
    cat <<EOF
dart format would change the following files. Run \`dart format .\` and
re-commit:

$(printf '  - %s\n' $changed)
EOF
    exit 1
    ;;
  claude-stop)
    repo_key=$(printf '%s' "$git_root" | shasum -a 1 | awk '{print $1}')
    hash=$(printf '%s' "$changed" | shasum -a 1 | awk '{print $1}')
    sentinel_dir="${TMPDIR:-/tmp}/claude-hooks/dart-format"
    mkdir -p "$sentinel_dir"
    sentinel_file="$sentinel_dir/${repo_key}-${SESSION_ID}"
    if [ -f "$sentinel_file" ] && grep -qxF "$hash" "$sentinel_file"; then
      exit 0
    fi
    echo "$hash" >> "$sentinel_file"

    file_list=$(printf '%s\n' "$changed" | sed 's/^/  - /')
    reason=$(printf 'Dart format check (Stop hook):

`dart format .` would change the following files. The repo'\''s CI gate runs `dart format --set-exit-if-changed .` and will fail the PR if these are not formatted before merge — fix now to save the round-trip:

%s

Run `dart format .` from the repo root and re-stage. If the changed files are not yours to touch, just acknowledge and stop again — this hook will not re-fire for the same file set this session.

Enforcement: scripts/checks/check-dart-format.sh (Stop hook) + the existing dart-format gate in .github/workflows/ci.yml.' "$file_list")

    jq -n --arg r "$reason" '{decision:"block", reason:$r}'
    exit 0
    ;;
esac
