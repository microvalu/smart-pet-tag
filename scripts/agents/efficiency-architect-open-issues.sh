#!/usr/bin/env bash
#
# efficiency-architect-open-issues.sh
#
# Reads efficiency-architect-findings.json (produced by the scheduled
# Cursor agent) and opens a **parent issue with a task list of child
# issues** — the novel structure for this agent.
#
# Phased rollout (set EFFICIENCY_ARCHITECT_MODE in the workflow):
#   shadow  → do nothing, just print what would happen.
#   p0      → create the parent issue only; no children (week 2).
#   live    → create children first, then parent linking them as a
#             native GitHub task list (week 3+).
#
# Caps (matching .cursor/agents/efficiency-architect.system.md):
#   MAX_CHILDREN_PER_RUN     (default 8)
#   MAX_CHILDREN_PER_CATEGORY (default 3)
#
# Required tools: jq, gh (GitHub CLI), shasum (or sha256sum).
# Required env:   GH_TOKEN with `issues: write` on the repo.
#
# Exit non-zero only on hard errors (malformed JSON, gh auth failure).
# Skipped findings (over cap, already-open dupes) are logged but do not
# fail the script.

set -euo pipefail

FINDINGS_FILE="${FINDINGS_FILE:-efficiency-architect-findings.json}"
REPORT_FILE="${REPORT_FILE:-efficiency-architect-report.md}"
EFFICIENCY_ARCHITECT_MODE="${EFFICIENCY_ARCHITECT_MODE:-shadow}"
MAX_CHILDREN_PER_RUN="${MAX_CHILDREN_PER_RUN:-8}"
MAX_CHILDREN_PER_CATEGORY="${MAX_CHILDREN_PER_CATEGORY:-3}"
LABEL_AGENT="${LABEL_AGENT:-agent:efficiency-architect}"
LABEL_PARENT="${LABEL_PARENT:-long-term-efficiency}"
LABEL_AGENT_PRODUCTIVITY="${LABEL_AGENT_PRODUCTIVITY:-agent-productivity}"
TITLE_PREFIX="${TITLE_PREFIX:-[efficiency-architect]}"
REPORT_URL="${REPORT_URL:-}"

log() { printf '[efficiency-architect] %s\n' "$*" >&2; }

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

# Ensure a GitHub label exists. Idempotent. Mirrors bug-finder script.
# Args: name color description
ensure_label() {
  local name="$1"
  local color="$2"
  local desc="$3"
  if ! gh label create "$name" --color "$color" --description "$desc" --force >/dev/null 2>&1; then
    log "warn: could not ensure label '$name' (continuing)"
  fi
}

# Map child category to label color (stable, matches conceptual severity).
category_color() {
  case "$1" in
    bugs)               echo "d93f0b" ;; # orange — closer to severity:P1
    scaling)            echo "fbca04" ;; # amber — forward-looking risk
    refactors)          echo "1d76db" ;; # blue  — engineering work
    suggestions)        echo "0e8a16" ;; # green — nice-to-have
    agent-productivity) echo "5319e7" ;; # purple — meta
    *)                  echo "ededed" ;;
  esac
}

# Human-readable category label suffix.
category_type_label() {
  case "$1" in
    suggestions)        echo "type:suggestion" ;;
    bugs)               echo "type:bug" ;;
    refactors)          echo "type:refactor" ;;
    scaling)            echo "type:scaling" ;;
    agent-productivity) echo "type:agent-productivity" ;;
    *)                  echo "" ;;
  esac
}

# H2 heading used in the parent body for each category.
category_heading() {
  case "$1" in
    suggestions)        echo "Suggestions" ;;
    bugs)               echo "Bugs" ;;
    refactors)          echo "Refactors" ;;
    scaling)            echo "Scaling risks" ;;
    agent-productivity) echo "Agent productivity" ;;
    *)                  echo "Other" ;;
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

# Validate JSON shape: must be an object with parent + children keys.
if ! jq -e 'type == "object" and has("children")' "$FINDINGS_FILE" >/dev/null; then
  log "FATAL: $FINDINGS_FILE must be an object with a 'children' array"
  exit 3
fi

# Allow a no-finding shape: {"parent": null, "children": []}.
PARENT_NULL=$(jq -r '.parent == null' "$FINDINGS_FILE")
CHILDREN_COUNT=$(jq '.children | length' "$FINDINGS_FILE")

log "loaded parent=$([[ "$PARENT_NULL" == "true" ]] && echo "null" || echo "present") children=$CHILDREN_COUNT"
log "mode=$EFFICIENCY_ARCHITECT_MODE cap=$MAX_CHILDREN_PER_RUN per-category-cap=$MAX_CHILDREN_PER_CATEGORY"

if [[ "$PARENT_NULL" == "true" && "$CHILDREN_COUNT" -eq 0 ]]; then
  log "nothing to publish (zero findings); exiting cleanly"
  exit 0
fi

if [[ "$PARENT_NULL" == "true" ]]; then
  log "FATAL: children present but parent is null — refusing to orphan"
  exit 5
fi

# ── Mode dispatch ──────────────────────────────────────────────────
case "$EFFICIENCY_ARCHITECT_MODE" in
  shadow|p0|live) ;;
  *)
    log "FATAL: unknown EFFICIENCY_ARCHITECT_MODE=$EFFICIENCY_ARCHITECT_MODE (expected shadow|p0|live)"
    exit 4
    ;;
esac

# Ensure shared labels exist up front.
ensure_label "$LABEL_AGENT" "5319e7" \
  "Issue opened by the efficiency-architect agent."
ensure_label "$LABEL_PARENT" "0366d6" \
  "Long-term efficiency parent issue from the efficiency-architect agent."
ensure_label "$LABEL_AGENT_PRODUCTIVITY" "5319e7" \
  "Agent-productivity meta-review item from efficiency-architect."
for cat in suggestions bugs refactors scaling agent-productivity; do
  lbl=$(category_type_label "$cat")
  [[ -z "$lbl" ]] && continue
  ensure_label "$lbl" "$(category_color "$cat")" \
    "Efficiency-architect child category: $cat."
done

# ── Pull parent metadata ───────────────────────────────────────────
parent_title=$(jq -r '.parent.title // empty' "$FINDINGS_FILE")
parent_summary=$(jq -r '.parent.summary_md // empty' "$FINDINGS_FILE")
parent_fp=$(jq -r '.parent.fingerprint // empty' "$FINDINGS_FILE")

if [[ -z "$parent_title" || -z "$parent_summary" || -z "$parent_fp" || ${#parent_fp} -ne 64 ]]; then
  log "FATAL: parent missing title/summary/fingerprint or fingerprint not sha256"
  exit 6
fi

parent_fp_short="${parent_fp:0:12}"
parent_fp_label="fingerprint:$parent_fp_short"
ensure_label "$parent_fp_label" "ededed" \
  "Efficiency-architect parent fingerprint for dedupe."

# ── Walk children (with per-category cap) ──────────────────────────
# Build a flat array of [index, category, title, file, ls, le, body, fp]
# in stable order so per-category caps are predictable. Avoid mapfile so
# this stays portable to macOS bash 3.2 (CI is bash 5+, but locals aren't).
child_rows=()
while IFS= read -r row; do
  [[ -n "$row" ]] && child_rows+=("$row")
done < <(
  jq -c '.children[] |
    [.category, .title, .file, (.line_start // ""), (.line_end // ""), .body_md, (.fingerprint // "")]' \
    "$FINDINGS_FILE"
)

# Per-category counters as plain vars (bash 3.2 has no associative arrays).
# Keys: suggestions, bugs, refactors, scaling, agent-productivity.
cat_count_suggestions=0
cat_count_bugs=0
cat_count_refactors=0
cat_count_scaling=0
cat_count_agent_productivity=0

# Look up / mutate counters via indirect expansion.
# Hyphen in 'agent-productivity' is normalized to underscore for the var name.
_cat_var() { printf 'cat_count_%s' "$(echo "$1" | tr - _)"; }
cat_get()  { local v; v="$(_cat_var "$1")"; echo "${!v:-0}"; }
cat_incr() { local v; v="$(_cat_var "$1")"; eval "$v=\$(( ${!v:-0} + 1 ))"; }

created_children=()  # holds "NUMBER|CATEGORY|TITLE" for parent body assembly
skipped_cap=0
skipped_cat_cap=0
skipped_dupe=0
skipped_validate=0
dry_run=0
parent_only=0

case "$EFFICIENCY_ARCHITECT_MODE" in
  shadow) dry_run=1 ;;
  p0)     parent_only=1 ;;
  live)   ;;
esac

i=-1
for row in "${child_rows[@]}"; do
  i=$((i + 1))
  category=$(jq -r '.[0] // empty' <<<"$row")
  title=$(   jq -r '.[1] // empty' <<<"$row")
  file=$(    jq -r '.[2] // empty' <<<"$row")
  ls=$(      jq -r '.[3] // empty' <<<"$row")
  le=$(      jq -r '.[4] // empty' <<<"$row")
  body=$(    jq -r '.[5] // empty' <<<"$row")
  fp=$(      jq -r '.[6] // empty' <<<"$row")

  if [[ -z "$category" || -z "$title" || -z "$file" || -z "$body" ]]; then
    log "skip[$i]: missing required child fields"
    skipped_validate=$((skipped_validate + 1))
    continue
  fi

  # Compute / verify fingerprint.
  norm_title=$(echo -n "$title" | tr '[:upper:]' '[:lower:]' | tr -s '[:space:]' ' ' | sed 's/^ //;s/ $//')
  computed_fp=$(printf '%s:%s:%s' "$category" "$file" "$norm_title" | sha256)
  if [[ -z "$fp" || ${#fp} -ne 64 ]]; then
    fp="$computed_fp"
  fi
  fp_short="${fp:0:12}"
  fp_label="fingerprint:$fp_short"

  type_label=$(category_type_label "$category")
  if [[ -z "$type_label" ]]; then
    log "skip[$i]: unknown category '$category'"
    skipped_validate=$((skipped_validate + 1))
    continue
  fi

  if [[ "$dry_run" -eq 1 ]]; then
    # Preview: pretend the child was created so the parent body shows
    # what a live run would actually produce. Uses '?' as a placeholder
    # issue number — no gh calls in shadow mode.
    log "[shadow] would consider [$category] $title (fp=$fp_short, file=$file:$ls-$le)"
    created_children+=("?|$category|$title")
    cat_incr "$category"
    continue
  fi

  if [[ "$parent_only" -eq 1 ]]; then
    log "[p0] skipping child (parent-only mode) [$category] $title (fp=$fp_short)"
    continue
  fi

  if [[ "${#created_children[@]}" -ge "$MAX_CHILDREN_PER_RUN" ]]; then
    log "skip[$i]: per-run cap reached ($MAX_CHILDREN_PER_RUN), $category $title"
    skipped_cap=$((skipped_cap + 1))
    continue
  fi

  current_cat_count="$(cat_get "$category")"
  if [[ "$current_cat_count" -ge "$MAX_CHILDREN_PER_CATEGORY" ]]; then
    log "skip[$i]: per-category cap reached ($MAX_CHILDREN_PER_CATEGORY for $category), $title"
    skipped_cat_cap=$((skipped_cat_cap + 1))
    continue
  fi

  # Dedupe: any open issue carrying both the agent label and the fingerprint?
  existing=$(gh issue list \
    --state open \
    --label "$LABEL_AGENT" \
    --label "$fp_label" \
    --json number,title \
    --limit 5 \
    2>/dev/null || echo '[]')
  existing_count=$(jq 'length' <<<"$existing")

  if [[ "$existing_count" -gt 0 ]]; then
    nums=$(jq -r '[.[].number] | join(",#")' <<<"$existing")
    log "dupe[$i]: open issue #$nums already covers $fp_short ($title)"
    skipped_dupe=$((skipped_dupe + 1))
    # Still link the existing issue under the parent so the task list is complete.
    existing_num=$(jq -r '.[0].number' <<<"$existing")
    created_children+=("$existing_num|$category|$title")
    cat_incr "$category"
    continue
  fi

  # Build child body.
  range="$file"
  if [[ -n "$ls" && -n "$le" ]]; then
    range="$file:$ls-$le"
  elif [[ -n "$ls" ]]; then
    range="$file:$ls"
  fi

  body_file="$(mktemp)"
  {
    printf 'Category: `%s`\n' "$category"
    printf 'File: `%s`\n' "$range"
    printf 'Fingerprint: `%s`\n\n' "$fp_short"
    printf '%s\n\n' "$body"
    printf -- '---\n'
    if [[ -n "$REPORT_URL" ]]; then
      printf 'Full report: %s\n\n' "$REPORT_URL"
    elif [[ -f "$REPORT_FILE" ]]; then
      printf 'Full report attached as workflow artifact `efficiency-architect-report` (run `gh run download` to fetch).\n\n'
    fi
    printf '_Opened by `scripts/agents/efficiency-architect-open-issues.sh`. Close this child to check its box in the parent issue automatically._\n'
  } > "$body_file"

  full_title="$TITLE_PREFIX $category: $title"
  log "creating[$category] $full_title (fp=$fp_short)"

  ensure_label "$fp_label" "ededed" \
    "Efficiency-architect child fingerprint for dedupe — do not remove."

  # Build the gh issue create args. Agent-productivity gets an extra label.
  extra_label_args=()
  if [[ "$category" == "agent-productivity" ]]; then
    extra_label_args+=(--label "$LABEL_AGENT_PRODUCTIVITY")
  fi

  if new_url=$(gh issue create \
      --title "$full_title" \
      --body-file "$body_file" \
      --label "$LABEL_AGENT" \
      --label "$type_label" \
      --label "$fp_label" \
      "${extra_label_args[@]}" \
      2>/dev/null); then
    new_num="${new_url##*/}"
    created_children+=("$new_num|$category|$title")
    cat_incr "$category"
  else
    log "ERROR: gh issue create failed for $full_title"
  fi

  rm -f "$body_file"
done

# ── Build the parent body and create / find the parent issue ───────
parent_body_file="$(mktemp)"
trap 'rm -f "$parent_body_file"' EXIT

{
  printf 'Run date: `%s`\n' "$(jq -r '.run_date // "unknown"' "$FINDINGS_FILE")"
  printf 'Fingerprint: `%s`\n\n' "$parent_fp_short"
  printf '%s\n\n' "$parent_summary"
  printf -- '---\n\n'

  for cat in suggestions bugs refactors scaling agent-productivity; do
    heading=$(category_heading "$cat")
    printf '## %s\n\n' "$heading"
    any_in_cat=0
    for entry in "${created_children[@]:-}"; do
      [[ -z "$entry" ]] && continue
      IFS='|' read -r num c_cat c_title <<<"$entry"
      if [[ "$c_cat" == "$cat" ]]; then
        printf -- '- [ ] #%s — %s\n' "$num" "$c_title"
        any_in_cat=1
      fi
    done
    if [[ "$any_in_cat" -eq 0 ]]; then
      printf '_no signal this run_\n'
    fi
    printf '\n'
  done

  printf -- '---\n\n'
  if [[ -n "$REPORT_URL" ]]; then
    printf 'Full report: %s\n\n' "$REPORT_URL"
  elif [[ -f "$REPORT_FILE" ]]; then
    printf 'Full report attached as workflow artifact `efficiency-architect-report`.\n\n'
  fi
  printf '_Opened by `scripts/agents/efficiency-architect-open-issues.sh`. Closing a child checks its box here automatically._\n'
} > "$parent_body_file"

if [[ "$dry_run" -eq 1 ]]; then
  log "[shadow] would create parent issue: $parent_title (fp=$parent_fp_short)"
  log "[shadow] parent body preview:"
  sed 's/^/[shadow]   /' "$parent_body_file" >&2
  log "summary: mode=shadow children_considered=${#child_rows[@]} children_created=0 (dry-run)"
  exit 0
fi

# Dedupe parent by its fingerprint label.
existing_parent=$(gh issue list \
  --state open \
  --label "$LABEL_AGENT" \
  --label "$LABEL_PARENT" \
  --label "$parent_fp_label" \
  --json number,title \
  --limit 5 \
  2>/dev/null || echo '[]')
existing_parent_count=$(jq 'length' <<<"$existing_parent")

if [[ "$existing_parent_count" -gt 0 ]]; then
  parent_num=$(jq -r '.[0].number' <<<"$existing_parent")
  log "parent already open: #$parent_num (fp=$parent_fp_short) — skipping create"
else
  log "creating parent: $parent_title (fp=$parent_fp_short)"
  if parent_url=$(gh issue create \
      --title "$parent_title" \
      --body-file "$parent_body_file" \
      --label "$LABEL_AGENT" \
      --label "$LABEL_PARENT" \
      --label "$parent_fp_label" \
      2>/dev/null); then
    parent_num="${parent_url##*/}"
  else
    log "ERROR: gh issue create failed for parent ($parent_title)"
    parent_num=""
  fi
fi

log "summary: mode=$EFFICIENCY_ARCHITECT_MODE children_considered=${#child_rows[@]} children_created=${#created_children[@]} skipped_dupe=$skipped_dupe skipped_cap=$skipped_cap skipped_cat_cap=$skipped_cat_cap skipped_invalid=$skipped_validate parent=#${parent_num:-none}"
exit 0
