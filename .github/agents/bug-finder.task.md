# Bug-Finder — Task Prompt (per-run)

This is the prompt the workflow passes to `cursor-agent -p`. Iterate here when
you want to change *what* the agent does this run; iterate in
`bug-finder.system.md` only when you want to change *who it is*.

---

## Today

- **Date (UTC)**: substituted by the workflow as `${BUG_FINDER_DATE}` (e.g. `2026-05-01`).
- **Day of week**: substituted as `${BUG_FINDER_DOW}` (`1`=Mon … `7`=Sun).
- **Mode**:
  - `1` (Mon) → **weekly sweep**: full tree pass + dependency review (T3).
  - `2`–`7` → **focused**: diffs from the last **96 hours** + T1 + T2 if budget allows.

> The 96 h window is sized for the twice-weekly (Mon + Thu) cron in
> `.github/workflows/bug-finder.yml`. The longest gap between scheduled runs
> is Mon→Thu = 72 h; 96 h adds a 24 h buffer for clock drift, late starts,
> or a skipped run. If the cron changes, update this number to match
> `<longest-gap-between-runs> + ~24 h buffer` (or wire it to an env var).

The workflow may also set `BUG_FINDER_DEEP_SWEEP=1` to force weekly mode on
demand from a `workflow_dispatch` invocation.

## Steps

1. Read `.cursor/agents/bug-finder.system.md`
   first, then `.cursor/agents/bug-finder.checklist.md`.
2. Read the project foundation at `AGENTS.md`.
3. Read pre-collected signals if they exist:
   - `.bug-finder/analyze.txt`
   - `.bug-finder/tests.txt`
   - `.bug-finder/outdated.txt` (Mondays / deep sweep only)
   - `.bug-finder/previous-report.md` (yesterday's report — use for dedupe)
4. Build the working set:
   - **Focused mode**: files appearing in
     `git log --since="96 hours ago" --name-only` and
     `git diff HEAD~7..HEAD -- lib/ hardware/`. Include any
     `hardware/eda/**/*.py`, `hardware/eda/pyproject.toml`,
     `hardware/eda/uv.lock`, and `hardware/eda/**/*.md` that appear in
     the lookback diff.
   - **Weekly mode**: all of `lib/services/`, `lib/database/`,
     `lib/config/`, `hardware/firmware/`, and `hardware/eda/`.
5. For each file in the working set, walk the **T1** checklist. Run **T2**
   only if you have budget. Run **T3** only on Mondays / deep sweep.
6. Dedupe: do not re-emit a finding whose lines and category match a finding
   in `.bug-finder/previous-report.md` whose body has not invalidated.
7. Produce **both** output files at the repo root using the exact schemas in
   the next section. Do nothing else.

## Output schema — `bug-finder-report.md`

````markdown
# Bug-Finder Report — ${BUG_FINDER_DATE}

- Mode: focused | weekly
- Files scanned: <n>
- Findings: P0=<n> P1=<n> P2=<n> P3=<n>
- New since previous run: <n>
- Time budget used: <minutes>

## Findings

### [P0] <category>: <short title>
**File**: `path/to/file.ext:120-138`
**Category**: protocol-drift | concurrency | null-safety | schema | time-clock | power | imu | storage | tests | deps | dead-code
**What**: …
**Why it's wrong**: …
**Failure path**: User does X with the device in state Y → result Z.
**Suggested fix** (≤ 30 lines): …
**Confidence**: high | medium | low

(repeat per finding, sorted P0 → P3)

## Signals

- analyze warnings: <n>
- failing tests: <n> (paste names)
- outdated deps (Mondays): <list, or "n/a">
````

## Output schema — `bug-finder-findings.json`

```json
[
  {
    "severity": "P0",
    "category": "protocol-drift",
    "title": "Hour-record parser reads 13 bytes but firmware writes 12",
    "file": "lib/services/hour_record_parser.dart",
    "line_start": 42,
    "line_end": 58,
    "summary": "<1-3 sentence description>",
    "fingerprint": "<sha256 of category + ':' + file + ':' + canonical-summary>"
  }
]
```

Rules for the JSON:

- **Only `P0` and `P1`** entries. P2 and P3 stay in markdown.
- `fingerprint` is `sha256(category + ":" + file + ":" + summary.toLowerCase().replaceAll(/\\s+/g, " ").trim())`. The workflow uses it as a GitHub label `fingerprint:<first-12-chars>` to dedupe issues.
- `category` must be one of the values listed in the markdown schema above.
- Cap the array at **5 entries**, even if you found more — list the rest in markdown only.
- Emit `[]` (a valid empty array) if there are zero P0/P1 findings. Do not omit the file.

## When you cannot complete

If the agent runtime is failing (network, disk, tool errors), still emit:

- `bug-finder-findings.json` containing exactly `[]`.
- `bug-finder-report.md` with a single section explaining the failure mode
  and any partial signals collected. The workflow will upload it as an
  artifact and skip issue creation.
