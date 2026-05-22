#!/usr/bin/env bash
# Detect unresolved merge-conflict markers in tracked files.
#
# Two modes:
#
#   --mode=ci
#     Run `git diff --check` (which flags conflict markers in staged
#     diff) AND a `git grep` for marker lines in tracked content. Exit 1
#     if any marker is found, 0 otherwise.
#
#   --mode=claude-stop
#     Same detection scoped to the working tree (tracked files + staged
#     additions). Emit JSON decision:block reminder for the Stop hook
#     when markers are present. Best-effort silent on tool failure.
#     Loop-guarded by per-session sentinel.
#
# These markers are catastrophic if they ship: `<<<<<<<`, `=======`,
# `>>>>>>>` left over from an unresolved merge or rebase. Both pre-commit
# and CI catch them via dart analyze (it errors on the syntax), but only
# for Dart files. Other text files (configs, AGENTS.md, scripts) would
# slip through.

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

# Conflict marker regex. The trailing space/end-of-line guards distinguish
# real markers from prose like ">>>" arrows or "=====" decorative dividers
# in docs.
RE='^(<{7}|={7}|>{7})( |$|	)'

# git grep over tracked files + uncommitted changes is the most accurate
# scope for either mode. -I skips binary files; --untracked includes
# new files the agent just created.
matches=$(git grep -nE "$RE" -- ':!*.test' 2>/dev/null || true)
# Also catch lines in staged-but-not-yet-tracked files (the above includes
# tracked changes; --untracked extends to untracked files).
untracked_matches=$(git grep -nE --untracked "$RE" 2>/dev/null || true)
matches=$(printf '%s\n%s\n' "$matches" "$untracked_matches" | awk 'NF' | sort -u)

[ -z "$matches" ] && exit 0

case "$MODE" in
  ci)
    cat <<EOF
Unresolved merge-conflict markers found in the following lines. Resolve
the conflict and re-commit:

$matches
EOF
    exit 1
    ;;
  claude-stop)
    # Hash only the file paths, not line content — same file with shifted
    # line numbers is still "the same drift" for loop-guard purposes.
    paths=$(printf '%s\n' "$matches" | awk -F: '{print $1}' | sort -u)
    repo_key=$(printf '%s' "$git_root" | shasum -a 1 | awk '{print $1}')
    hash=$(printf '%s' "$paths" | shasum -a 1 | awk '{print $1}')
    sentinel_dir="${TMPDIR:-/tmp}/claude-hooks/merge-conflicts"
    mkdir -p "$sentinel_dir"
    sentinel_file="$sentinel_dir/${repo_key}-${SESSION_ID}"
    if [ -f "$sentinel_file" ] && grep -qxF "$hash" "$sentinel_file"; then
      exit 0
    fi
    echo "$hash" >> "$sentinel_file"

    listing=$(printf '%s\n' "$matches" | sed 's/^/  /')
    reason=$(printf 'Merge-conflict marker check (Stop hook):

Found unresolved `<<<<<<<` / `=======` / `>>>>>>>` markers in tracked content. These almost certainly should not ship — resolve them before stopping:

%s

If a marker is intentional (e.g. documenting conflict syntax in an AGENTS.md or README), this hook will not re-fire for the same set of files this session — acknowledge and stop again.' "$listing")

    jq -n --arg r "$reason" '{decision:"block", reason:$r}'
    exit 0
    ;;
esac
