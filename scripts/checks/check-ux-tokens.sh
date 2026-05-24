#!/usr/bin/env bash
# Detect drift from the consolidated UX token system.
#
# Scope: every tracked (or untracked-in-working-tree) `.dart` file in the
# repo. The two token-definition files are allowlisted below.
#
# What this enforces:
#
#   1. No raw `Color(0xRRGGBB)` / `Color.fromARGB(...)` / `Color.fromRGBO(...)`.
#      Colors live in `lib/theme/app_theme.dart` as `AppColors.*`.
#   2. No raw numeric `fontSize: <number>`. Use `AppFontSizes.*`.
#   3. No raw numeric `BorderRadius.circular(<number>)`. Use
#      `UiConfig.radius*`.
#
# Tokens themselves are defined in the allowlisted files below — they're
# the home of the constants, so they're not flagged.
#
# Escape hatch: any flagged line that ends with `// ux-tokens:allow` is
# ignored. Use sparingly and include a brief reason in a regular comment
# above, e.g. computed dynamic font size:
#
#     fontSize: size * 0.4, // ux-tokens:allow
#
# Two modes share the detection logic so CI and Claude Code stay aligned:
#
#   --mode=ci
#     Walk every tracked `.dart` file in the repo. Print a human report
#     to stdout. Exit 1 if drift is found, 0 otherwise.
#
#   --mode=claude-stop
#     Same detection. If drift is found AND we haven't already nudged the
#     agent for this exact drift set this session, print a single JSON
#     object {"decision":"block","reason":"..."} for the Claude Code Stop
#     hook. Otherwise print nothing. Best-effort silent on tool failure
#     so a missing dep doesn't spam the user.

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

SESSION_ID="anon"
if [ "$MODE" = "claude-stop" ]; then
  hook_stdin=$(cat 2>/dev/null || true)
  if [ -n "$hook_stdin" ]; then
    sid=$(printf '%s' "$hook_stdin" | jq -r '.session_id // empty' 2>/dev/null || true)
    [ -n "$sid" ] && SESSION_ID="$sid"
  fi
fi

# Allowlist — files that ARE the source of truth and are allowed to
# contain the raw literals. Keep this list small.
ALLOW=(
  "lib/theme/app_theme.dart"
  "lib/config/ui_config.dart"
)

is_allowed() {
  local f="$1"
  for a in "${ALLOW[@]}"; do
    [ "$f" = "$a" ] && return 0
  done
  return 1
}

# Detection regexes — POSIX-ERE. Each must match a single line.
#
# `RE_COLOR` catches `Color(0x...)`, `Color.fromARGB(...)`, `Color.fromRGBO(...)`.
RE_COLOR='(Color[[:space:]]*\([[:space:]]*0x|Color\.fromARGB[[:space:]]*\(|Color\.fromRGBO[[:space:]]*\()'

# Numeric `fontSize: 12` or `fontSize: 12.5` — followed by `,` or `)`.
# Allows `fontSize: AppFontSizes.body`, `fontSize: size * 0.4`, etc.
RE_FONT='fontSize:[[:space:]]*[0-9]+(\.[0-9]+)?[[:space:]]*[,)]'

# Numeric `BorderRadius.circular(8)` / `BorderRadius.circular(8.0)`.
# Allows `BorderRadius.circular(UiConfig.radiusSmall)`.
RE_RADIUS='BorderRadius\.circular\([[:space:]]*[0-9]+(\.[0-9]+)?[[:space:]]*\)'

# Run `git grep` for each pattern, drop allowlisted files, drop lines with
# the `// ux-tokens:allow` escape hatch, prepend a tag so the user can see
# which rule fired. Pipe through `awk` to filter.

scan() {
  local label="$1" pattern="$2"
  git grep -nE --untracked "$pattern" -- '*.dart' 2>/dev/null \
    | while IFS= read -r line; do
        file="${line%%:*}"
        if is_allowed "$file"; then continue; fi
        case "$line" in
          *'// ux-tokens:allow'*) continue ;;
        esac
        printf '[%s] %s\n' "$label" "$line"
      done
}

color_hits=$(scan "raw-color" "$RE_COLOR" || true)
font_hits=$(scan "raw-font-size" "$RE_FONT" || true)
radius_hits=$(scan "raw-radius" "$RE_RADIUS" || true)

matches=$(printf '%s\n%s\n%s\n' "$color_hits" "$font_hits" "$radius_hits" \
  | awk 'NF' | sort -u)

[ -z "$matches" ] && exit 0

case "$MODE" in
  ci)
    cat <<EOF
UX token drift found. The repo's UX tokens live in:

  - lib/theme/app_theme.dart  (AppColors, AppFontSizes, AppTextStyles)
  - lib/config/ui_config.dart (UiConfig.padding*, UiConfig.radius*, ...)

Replace the raw literal with the matching token. If a literal is truly
one-off and intentional, add a trailing \`// ux-tokens:allow\` comment
with a brief reason above the line.

$matches
EOF
    exit 1
    ;;
  claude-stop)
    # Hash file:rule pairs so the same drift in the same files doesn't
    # re-fire within a session. Don't hash line numbers or content —
    # they shift across edits and we don't want to keep re-nudging for
    # the same logical issue.
    #
    # Each `matches` line looks like:  [tag] path/to/file.dart:NN:source
    # `awk -F:` puts "[tag] path/to/file.dart" in $1; strip the bracket
    # prefix to get the path, strip everything but the tag to get the
    # rule.
    key=$(printf '%s\n' "$matches" \
      | awk -F: '{
          tag=$1; sub(/^\[/, "", tag); sub(/\] .*$/, "", tag);
          path=$1; sub(/^\[[^]]*\] /, "", path);
          print path":"tag
        }' \
      | sort -u)
    repo_key=$(printf '%s' "$git_root" | shasum -a 1 | awk '{print $1}')
    hash=$(printf '%s' "$key" | shasum -a 1 | awk '{print $1}')
    sentinel_dir="${TMPDIR:-/tmp}/claude-hooks/ux-tokens"
    mkdir -p "$sentinel_dir"
    sentinel_file="$sentinel_dir/${repo_key}-${SESSION_ID}"
    if [ -f "$sentinel_file" ] && grep -qxF "$hash" "$sentinel_file"; then
      exit 0
    fi
    echo "$hash" >> "$sentinel_file"

    listing=$(printf '%s\n' "$matches" | sed 's/^/  /')
    reason=$(printf 'UX token check (Stop hook):

Raw UX literals found that should use the consolidated tokens:

  - Colors → `AppColors.*` in lib/theme/app_theme.dart
  - Font sizes → `AppFontSizes.*` in lib/theme/app_theme.dart
  - Border radii → `UiConfig.radius*` in lib/config/ui_config.dart

%s

If a literal is genuinely one-off, append `// ux-tokens:allow` to the line and explain why in a comment above it. This nudge will not re-fire for the same set of file/rule pairs this session.' "$listing")

    jq -n --arg r "$reason" '{decision:"block", reason:$r}'
    exit 0
    ;;
esac
