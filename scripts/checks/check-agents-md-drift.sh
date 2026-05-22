#!/usr/bin/env bash
# Detect scoped AGENTS.md drift.
#
# A "scoped AGENTS.md" is any AGENTS.md other than the repo-root one.
# "Drift" means: a file was ADDED, DELETED, RENAMED, or COPIED in a
# directory that has a scoped AGENTS.md, and that AGENTS.md was NOT also
# touched in the same diff. Pure modifications (M) do not count as drift
# for the changed file — they don't shift the documented file inventory.
# However, ANY change to an AGENTS.md (including pure M) counts as
# "updating" it and satisfies its directory.
#
# Two modes share the detection logic so CI and Claude Code stay aligned:
#
#   --mode=ci [--base <ref>]
#     Diff PR HEAD against base (default: $GITHUB_BASE_REF or origin/main).
#     Print a human report to stdout. Exit 1 if drift is found, 0 otherwise.
#     For .github/workflows/.
#
#   --mode=claude-stop
#     Inspect `git status --porcelain` (working tree, staged + unstaged +
#     untracked). If drift is found AND we haven't already nudged the agent
#     for this exact drift set this session, print a single JSON object
#     {"decision":"block","reason":"..."} for the Claude Code Stop hook.
#     Otherwise print nothing. Best-effort silent: a Stop hook that errors
#     would spam the user, so missing dependencies (`jq`) or non-git roots
#     no-op cleanly. Required tools: bash, awk, sed, grep, git, shasum, jq.
#
# This script is intentionally agent-agnostic. CI calls it; the Claude
# Code Stop hook calls it; any other agent's pre-commit / pre-stop logic
# can call it the same way.

set -eu

MODE=""
BASE=""

while [ $# -gt 0 ]; do
  case "$1" in
    --mode=*)  MODE="${1#--mode=}"; shift ;;
    --mode)    MODE="${2:-}"; shift 2 ;;
    --base=*)  BASE="${1#--base=}"; shift ;;
    --base)    BASE="${2:-}"; shift 2 ;;
    *) echo "usage: $0 --mode=(ci|claude-stop) [--base <ref>]" >&2; exit 2 ;;
  esac
done

case "$MODE" in
  ci|claude-stop) ;;
  *) echo "error: --mode must be 'ci' or 'claude-stop'" >&2; exit 2 ;;
esac

# Soft-fail dependencies in claude-stop mode so a missing tool doesn't
# turn the soft reminder into a spammy hook error. CI mode keeps the
# strict failure so missing tools surface in the workflow log.
if [ "$MODE" = "claude-stop" ]; then
  command -v jq >/dev/null 2>&1     || exit 0
  command -v git >/dev/null 2>&1    || exit 0
  command -v shasum >/dev/null 2>&1 || exit 0
fi

git_root=$(git rev-parse --show-toplevel 2>/dev/null) || {
  [ "$MODE" = "claude-stop" ] && exit 0
  echo "not a git repository" >&2; exit 2
}
cd "$git_root"

# Stop hook receives `{"session_id":"...", ...}` on stdin. Capture it so
# the loop-guard sentinel can be scoped to this Claude session — a fresh
# session should get a fresh nudge even if the same drift persists.
SESSION_ID="anon"
if [ "$MODE" = "claude-stop" ]; then
  hook_stdin=$(cat 2>/dev/null || true)
  if [ -n "$hook_stdin" ]; then
    sid=$(printf '%s' "$hook_stdin" | jq -r '.session_id // empty' 2>/dev/null || true)
    [ -n "$sid" ] && SESSION_ID="$sid"
  fi
fi

scoped_agents=$(git ls-files '*/AGENTS.md' 2>/dev/null || true)
[ -z "$scoped_agents" ] && exit 0
scoped_dirs=$(printf '%s\n' "$scoped_agents" | sed 's|/AGENTS\.md$||')

# Two streams:
#   status_lines    — "<op>\t<path>" for paths whose change shifts the file
#                     inventory (A/D/R/C/?). Pure modifications dropped.
#   all_change_paths — every changed path, INCLUDING pure modifications.
#                      Used to find AGENTS.md edits that satisfy a dir.
case "$MODE" in
  claude-stop)
    raw=$(git status --porcelain=v1 2>/dev/null || true)
    status_lines=$(printf '%s\n' "$raw" | awk '
      NF == 0 { next }
      {
        x = substr($0, 1, 1); y = substr($0, 2, 1); rest = substr($0, 4);
        if (x == "?" && y == "?") { print "?\t" rest; next; }
        if (x ~ /[ADRC]/ || y ~ /[ADRC]/) {
          if (rest ~ / -> /) { sub(/^.* -> /, "", rest); }
          op = x; if (op == " " || op == "M" || op == "?") op = y;
          if (op !~ /[ADRC]/) op = "A";
          print op "\t" rest;
        }
      }')
    all_change_paths=$(printf '%s\n' "$raw" | awk '
      NF == 0 { next }
      { rest = substr($0, 4); if (rest ~ / -> /) { sub(/^.* -> /, "", rest); } print rest; }')
    ;;
  ci)
    if [ -z "$BASE" ]; then
      if [ -n "${GITHUB_BASE_REF:-}" ]; then
        BASE="origin/${GITHUB_BASE_REF}"
      else
        BASE="origin/main"
      fi
    fi
    if ! git rev-parse --verify --quiet "$BASE" >/dev/null; then
      echo "error: base ref '$BASE' not reachable (try fetch-depth: 0 in checkout)" >&2
      exit 2
    fi
    status_lines=$(git diff --name-status --diff-filter=ADRC "$BASE"...HEAD 2>/dev/null | awk -F'\t' '
      {
        op = substr($1, 1, 1);
        path = (op == "R" || op == "C") ? $3 : $2;
        print op "\t" path;
      }')
    all_change_paths=$(git diff --name-only "$BASE"...HEAD 2>/dev/null || true)
    ;;
esac

[ -z "$status_lines" ] && exit 0

satisfied_dirs=$(printf '%s\n' "$all_change_paths" | awk '
  /\/AGENTS\.md$/ {
    sub(/\/AGENTS\.md$/, "");
    print;
  }' | sort -u)

matched_dirs=""
drift_summary=""
while IFS=$'\t' read -r op changed; do
  [ -z "$changed" ] && continue
  best=""
  while IFS= read -r d; do
    [ -z "$d" ] && continue
    case "$changed" in
      "$d"/*)
        if [ ${#d} -gt ${#best} ]; then
          best=$d
        fi
        ;;
    esac
  done <<< "$scoped_dirs"
  [ -z "$best" ] && continue
  if printf '%s\n' "$satisfied_dirs" | grep -qxF "$best"; then
    continue
  fi
  if printf '%s\n' "$matched_dirs" | grep -qxF "$best"; then
    continue
  fi
  matched_dirs="$matched_dirs
$best"
  drift_summary="$drift_summary
  - $best/  (e.g. [$op] $changed)  →  review $best/AGENTS.md (and README.md if present)"
done <<< "$status_lines"

[ -z "$drift_summary" ] && exit 0

case "$MODE" in
  ci)
    cat <<EOF
Scoped AGENTS.md drift detected.

Files were added / deleted / renamed in directories with a scoped AGENTS.md,
but those AGENTS.md (and any sibling README.md) were not touched in this PR:
$drift_summary

Fix one of:
  1. Update the listed AGENTS.md (and README.md if present) so the
     'Hot files' / responsibilities reflect the new file inventory.
  2. If the change does not actually shift the documented surface (e.g.
     fixture-only test add, private internal rename), add a brief note in
     the PR description explaining why, and a maintainer can override
     by re-running this workflow off.

Enforcement: scripts/checks/check-agents-md-drift.sh + .github/workflows/agents-md-drift.yml
Rule:        root AGENTS.md, "Default rules for any agent in this repo".
EOF
    exit 1
    ;;
  claude-stop)
    hash=$(printf '%s' "$matched_dirs" | shasum -a 1 | awk '{print $1}')
    repo_key=$(printf '%s' "$git_root" | shasum -a 1 | awk '{print $1}')
    sentinel_dir="${TMPDIR:-/tmp}/claude-hooks/scoped-agents-md"
    mkdir -p "$sentinel_dir"
    sentinel_file="$sentinel_dir/${repo_key}-${SESSION_ID}"
    if [ -f "$sentinel_file" ] && grep -qxF "$hash" "$sentinel_file"; then
      exit 0
    fi
    echo "$hash" >> "$sentinel_file"

    reason=$(printf 'Scoped AGENTS.md drift check (Stop hook):

Files were added / deleted / renamed in directories with a scoped AGENTS.md, but those AGENTS.md (and any sibling README.md) were not touched this turn:%s

Before ending the turn: open each listed AGENTS.md and confirm its "Hot files" / responsibilities still reflect what now exists. Update if needed. If the changes do not actually shift the documented surface (fixture-only test add, internal rename of a private symbol), just acknowledge and stop again — this hook will not re-fire for the same drift set this session.

Enforcement is layered: this hook for Claude Code, plus a hard CI check at .github/workflows/agents-md-drift.yml, plus the rule in the root AGENTS.md. CI will block your PR if drift remains at merge time.' "$drift_summary")

    jq -n --arg r "$reason" '{decision:"block", reason:$r}'
    exit 0
    ;;
esac
