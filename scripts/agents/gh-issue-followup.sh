#!/usr/bin/env bash
# gh-issue-followup.sh — label + comment helper after a PR fixes GitHub issues.
#
# Requires: GitHub CLI (`gh`) authenticated for the repo (`gh auth login`).
#
# Usage:
#   scripts/agents/gh-issue-followup.sh ensure-label
#   scripts/agents/gh-issue-followup.sh add-label 14 15 16
#   scripts/agents/gh-issue-followup.sh comment 14 path/to/body.md
#   scripts/agents/gh-issue-followup.sh comment 14 -        # body from stdin
#   scripts/agents/gh-issue-followup.sh repo                # print owner/repo
#
# Env:
#   GH_REPO                 Owner/repo (default: `gh repo view` from cwd).
#   ISSUE_FOLLOWUP_LABEL    Label name (default below). Avoid commas — GitHub
#                           rejects them in label names (HTTP 422).
#   DRY_RUN=1               Print actions only; do not call gh.

set -euo pipefail

ISSUE_FOLLOWUP_LABEL="${ISSUE_FOLLOWUP_LABEL:-fix attempted — not tested}"
LABEL_COLOR="${ISSUE_FOLLOWUP_LABEL_COLOR:-FBCA04}"
LABEL_DESC="${ISSUE_FOLLOWUP_LABEL_DESC:-Fix landed in a PR; field/hardware verification still pending}"

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
cd "$SCRIPT_DIR/.."

resolve_repo() {
  if [[ -n "${GH_REPO:-}" ]]; then
    echo "$GH_REPO"
    return
  fi
  gh repo view --json nameWithOwner -q .nameWithOwner 2>/dev/null \
    || { echo "error: could not resolve repo; set GH_REPO=owner/name" >&2; exit 1; }
}

ensure_label() {
  local repo="$1"
  if [[ -n "${DRY_RUN:-}" ]]; then
    echo "[dry-run] gh label create \"$ISSUE_FOLLOWUP_LABEL\" (if missing) --repo $repo"
    return
  fi
  if gh label create "$ISSUE_FOLLOWUP_LABEL" \
    --repo "$repo" \
    --color "$LABEL_COLOR" \
    --description "$LABEL_DESC" 2>/dev/null; then
    echo "Created label: $ISSUE_FOLLOWUP_LABEL"
  else
    echo "Label exists or create skipped: $ISSUE_FOLLOWUP_LABEL"
  fi
}

add_label() {
  local repo="$1"
  shift
  local n
  for n in "$@"; do
    n="${n#\#}"
    if [[ -n "${DRY_RUN:-}" ]]; then
      echo "[dry-run] gh issue edit $n --repo $repo --add-label \"$ISSUE_FOLLOWUP_LABEL\""
      continue
    fi
    gh issue edit "$n" --repo "$repo" --add-label "$ISSUE_FOLLOWUP_LABEL"
    echo "Labeled #$n"
  done
}

post_comment() {
  local repo="$1"
  local num="$2"
  local body_src="$3"
  num="${num#\#}"
  if [[ -n "${DRY_RUN:-}" ]]; then
    echo "[dry-run] gh issue comment $num --repo $repo --body-file ${body_src:--}"
    return
  fi
  if [[ "$body_src" == "-" ]]; then
    gh issue comment "$num" --repo "$repo" --body-file /dev/stdin
  else
    [[ -f "$body_src" ]] || { echo "error: missing file: $body_src" >&2; exit 1; }
    gh issue comment "$num" --repo "$repo" --body-file "$body_src"
  fi
  echo "Commented #$num"
}

cmd="${1:-}"
case "$cmd" in
  repo)
    resolve_repo
    ;;
  ensure-label)
    ensure_label "$(resolve_repo)"
    ;;
  add-label)
    shift
    [[ $# -gt 0 ]] || { echo "usage: $0 add-label ISSUE [ISSUE...]" >&2; exit 1; }
    add_label "$(resolve_repo)" "$@"
    ;;
  comment)
    shift
    [[ $# -eq 2 ]] || { echo "usage: $0 comment ISSUE FILE|- " >&2; exit 1; }
    post_comment "$(resolve_repo)" "$1" "$2"
    ;;
  ""|help|-h|--help)
    sed -n '1,35p' "$0" | tail -n +2
    ;;
  *)
    echo "unknown command: $cmd (try: ensure-label, add-label, comment, repo)" >&2
    exit 1
    ;;
esac
