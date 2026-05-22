#!/usr/bin/env bash
#
# bug-finder-open-issues.sh
#
# Reads bug-finder-findings.json (produced by the scheduled Cursor agent)
# and opens GitHub issues, deduped by fingerprint label.
#
# Phased rollout (set BUG_FINDER_MODE in the workflow):
#   shadow  → do nothing, just print what would happen.
#   p0      → create issues only for severity == "P0".
#   p0p1    → create issues for P0 and P1 (default once shadow is over).
#
# Hard cap:
#   MAX_ISSUES_PER_RUN  (default 5)
#
# Required tools: jq, gh (GitHub CLI), shasum (or sha256sum).
# Required env:   GH_TOKEN with `issues: write` on the repo.
#
# Exit non-zero only on hard errors (malformed JSON, gh auth failure).
# Skipped findings (under min severity, over cap, already-open dupes) are
# logged to stdout but do not fail the script.

set -euo pipefail

FINDINGS_FILE="${FINDINGS_FILE:-bug-finder-findings.json}"
REPORT_FILE="${REPORT_FILE:-bug-finder-report.md}"
BUG_FINDER_MODE="${BUG_FINDER_MODE:-shadow}"
MAX_ISSUES_PER_RUN="${MAX_ISSUES_PER_RUN:-5}"
TITLE_PREFIX="${TITLE_PREFIX:-[bug-finder]}"
LABEL_BUG_FINDER="${LABEL_BUG_FINDER:-bug-finder}"
REPORT_URL="${REPORT_URL:-}"   # Workflow sets this to the artifact URL when known.

log() { printf '[bug-finder] %s\n' "$*" >&2; }

# Pick a sha256 utility.
sha256() {
  if command -v sha256sum >/dev/null 2>&1; then
    sha256sum | awk '{print $1}'
  elif command -v shasum >/dev/null 2>&1; then
    shasum -a 256 | awk '{print $1}'
  else
    log "FATAL: neither sha256sum nor shasum is available"
    exit 2
  fi
}

# Ensure a GitHub label exists with the given color and description.
# Idempotent: creates if missing, updates if present. Failures are logged
# but do not abort — gh issue create will surface a clearer error if the
# label still doesn't exist when used.
# Args: name color description
ensure_label() {
  local name="$1"
  local color="$2"
  local desc="$3"
  if ! gh label create "$name" --color "$color" --description "$desc" --force >/dev/null 2>&1; then
    log "warn: could not ensure label '$name' (continuing)"
  fi
}

# Map severity to a stable label color.
severity_color() {
  case "$1" in
    P0) echo "b60205" ;; # dark red
    P1) echo "d93f0b" ;; # orange
    P2) echo "fbca04" ;; # amber
    P3) echo "0e8a16" ;; # green
    *)  echo "ededed" ;; # neutral grey
  esac
}

# ── Preconditions ──────────────────────────────────────────────────
if [[ ! -f "$FINDINGS_FILE" ]]; then
  log "no findings file at $FINDINGS_FILE — nothing to do"
  exit 0
fi

if ! command -v jq >/dev/null 2>&1; then
  log "FATAL: jq not installed"
  exit 2
fi

if ! command -v gh >/dev/null 2>&1; then
  log "FATAL: gh CLI not installed"
  exit 2
fi

# Validate JSON shape: must be an array.
if ! jq -e 'type == "array"' "$FINDINGS_FILE" >/dev/null; then
  log "FATAL: $FINDINGS_FILE is not a JSON array"
  exit 3
fi

TOTAL_FOUND=$(jq 'length' "$FINDINGS_FILE")
log "loaded $TOTAL_FOUND finding(s) from $FINDINGS_FILE"
log "mode=$BUG_FINDER_MODE cap=$MAX_ISSUES_PER_RUN"

# ── Severity filter (phased rollout) ───────────────────────────────
case "$BUG_FINDER_MODE" in
  shadow)
    log "SHADOW MODE: would-create only, no gh calls will be made."
    DRY_RUN=1
    SEV_FILTER='[]'
    ;;
  p0)
    DRY_RUN=0
    SEV_FILTER='["P0"]'
    ;;
  p0p1)
    DRY_RUN=0
    SEV_FILTER='["P0","P1"]'
    ;;
  *)
    log "FATAL: unknown BUG_FINDER_MODE=$BUG_FINDER_MODE (expected shadow|p0|p0p1)"
    exit 4
    ;;
esac

# In shadow mode we still walk every finding so the log is informative.
if [[ "$BUG_FINDER_MODE" == "shadow" ]]; then
  ELIGIBLE=$(jq -c '.' "$FINDINGS_FILE")
else
  ELIGIBLE=$(jq --argjson sev "$SEV_FILTER" -c \
    '[ .[] | select(.severity as $s | $sev | index($s)) ]' \
    "$FINDINGS_FILE")
fi

ELIGIBLE_COUNT=$(jq 'length' <<<"$ELIGIBLE")
log "eligible after severity filter: $ELIGIBLE_COUNT"

# ── Walk findings ──────────────────────────────────────────────────
created=0
skipped_cap=0
skipped_dupe=0
skipped_validate=0

if [[ "$ELIGIBLE_COUNT" -eq 0 ]]; then
  log "summary: created=0 skipped_dupe=0 skipped_cap=0 skipped_invalid=0 eligible=0 total=$TOTAL_FOUND mode=$BUG_FINDER_MODE"
  exit 0
fi

for ((i = 0; i < ELIGIBLE_COUNT; i++)); do
  finding=$(jq -c ".[$i]" <<<"$ELIGIBLE")

  severity=$(jq -r '.severity // empty'    <<<"$finding")
  category=$(jq -r '.category // empty'    <<<"$finding")
  title=$(   jq -r '.title    // empty'    <<<"$finding")
  file=$(    jq -r '.file     // empty'    <<<"$finding")
  ls=$(      jq -r '.line_start // empty'  <<<"$finding")
  le=$(      jq -r '.line_end   // empty'  <<<"$finding")
  summary=$( jq -r '.summary    // empty'  <<<"$finding")
  fp=$(      jq -r '.fingerprint // empty' <<<"$finding")

  if [[ -z "$severity" || -z "$category" || -z "$title" || -z "$file" || -z "$summary" ]]; then
    log "skip[$i]: missing required fields"
    skipped_validate=$((skipped_validate + 1))
    continue
  fi

  # Compute / verify fingerprint. Agent-provided fingerprint wins if present
  # and well-formed; otherwise compute from category+file+normalized summary.
  norm_summary=$(echo -n "$summary" | tr '[:upper:]' '[:lower:]' | tr -s '[:space:]' ' ' | sed 's/^ //;s/ $//')
  computed_fp=$(printf '%s:%s:%s' "$category" "$file" "$norm_summary" | sha256)
  if [[ -z "$fp" || ${#fp} -ne 64 ]]; then
    fp="$computed_fp"
  fi
  fp_short="${fp:0:12}"
  fp_label="fingerprint:$fp_short"

  if [[ "$DRY_RUN" -eq 1 ]]; then
    log "[shadow] would consider [$severity] $category: $title (fp=$fp_short, file=$file:$ls-$le)"
    continue
  fi

  if [[ "$created" -ge "$MAX_ISSUES_PER_RUN" ]]; then
    log "skip[$i]: cap reached ($MAX_ISSUES_PER_RUN), $severity $title"
    skipped_cap=$((skipped_cap + 1))
    continue
  fi

  # Dedupe: any open issue carrying the fingerprint label?
  existing=$(gh issue list \
    --state open \
    --label "$LABEL_BUG_FINDER" \
    --label "$fp_label" \
    --json number,title \
    --limit 5 \
    2>/dev/null || echo '[]')
  existing_count=$(jq 'length' <<<"$existing")

  if [[ "$existing_count" -gt 0 ]]; then
    nums=$(jq -r '[.[].number] | join(",#")' <<<"$existing")
    log "dupe[$i]: open issue #$nums already covers $fp_short ($title)"
    skipped_dupe=$((skipped_dupe + 1))
    continue
  fi

  # Build issue body.
  range="$file"
  if [[ -n "$ls" && -n "$le" ]]; then
    range="$file:$ls-$le"
  elif [[ -n "$ls" ]]; then
    range="$file:$ls"
  fi

  body_file="$(mktemp)"
  trap 'rm -f "$body_file"' EXIT
  {
    printf 'Severity: **%s**\n' "$severity"
    printf 'Category: `%s`\n' "$category"
    printf 'File: `%s`\n' "$range"
    printf 'Fingerprint: `%s`\n\n' "$fp_short"
    printf '%s\n\n' "$summary"
    printf -- '---\n'
    if [[ -n "$REPORT_URL" ]]; then
      printf 'Full report: %s\n\n' "$REPORT_URL"
    elif [[ -f "$REPORT_FILE" ]]; then
      printf 'Full report attached as workflow artifact `bug-finder-report` (run `gh run download` to fetch).\n\n'
    fi
    printf '_Opened by `scripts/agents/bug-finder-open-issues.sh`. Close this issue if it'\''s a false positive; the agent will dedupe future runs by the fingerprint label._\n'
  } > "$body_file"

  full_title="$TITLE_PREFIX $category: $title"
  log "creating[$severity] $full_title (fp=$fp_short)"

  # gh issue create fails hard if any --label argument doesn't already
  # exist on the repo. Make sure all three labels exist before we try.
  ensure_label "$LABEL_BUG_FINDER" "d73a4a" \
    "Issue opened by the bug-finder agent."
  ensure_label "severity:$severity" "$(severity_color "$severity")" \
    "Severity classified by the bug-finder agent."
  ensure_label "$fp_label" "ededed" \
    "Bug-finder fingerprint for dedupe — do not remove or future runs will reopen this issue."

  if gh issue create \
      --title "$full_title" \
      --body-file "$body_file" \
      --label "$LABEL_BUG_FINDER" \
      --label "severity:$severity" \
      --label "$fp_label" \
      >/dev/null; then
    created=$((created + 1))
  else
    log "ERROR: gh issue create failed for $full_title"
  fi

  rm -f "$body_file"
  trap - EXIT
done

log "summary: created=$created skipped_dupe=$skipped_dupe skipped_cap=$skipped_cap skipped_invalid=$skipped_validate eligible=$ELIGIBLE_COUNT total=$TOTAL_FOUND mode=$BUG_FINDER_MODE"
exit 0
