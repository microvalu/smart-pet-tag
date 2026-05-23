# Efficiency-Architect — Task Prompt (per-run)

This is the prompt the workflow passes to `cursor-agent -p`. Iterate here
when you want to change *what* the agent does this run; iterate in
`efficiency-architect.system.md` only when you want to change *who it is*.

---

## Today

- **Date (UTC)**: substituted as `${EFFICIENCY_ARCHITECT_DATE}` (e.g.
  `2026-05-22`).
- **Run window**: substituted as `${EFFICIENCY_ARCHITECT_WINDOW}` — the
  lookback span (default `14 days`, matching the 1st-and-15th cadence with
  a small overlap buffer for missed runs).

## Steps

1. Read `.cursor/agents/efficiency-architect.system.md` first, then
   `.cursor/agents/efficiency-architect.checklist.md`.
2. Read the project foundation at `AGENTS.md` and every scoped `AGENTS.md`
   for directories you plan to comment on.
3. Read the pre-collected signals under `.efficiency-architect/`:
   - `analyze.txt`, `tests.txt`, `loc.txt`, `outdated.txt`
   - `bug-finder-recent.json` (last 4 bug-finder runs)
   - `pr-review-recent.json` (last 8 pr-review runs)
   - `labels.txt` (full repo label list — for fingerprint sprawl)
   - `previous-report.md` (last efficiency-architect run, for dedupe)
4. Build the working set:
   - All of `lib/`, `hardware/firmware/`, `hardware/eda/`, `test/`,
     `docs/`, `scripts/`, `.cursor/agents/`, `.github/workflows/`.
   - Diff lookback: `git log --since="${EFFICIENCY_ARCHITECT_WINDOW}"
     --stat` and `git diff "@{${EFFICIENCY_ARCHITECT_WINDOW} ago}"..HEAD`.
5. Walk the **five categories** in
   `.cursor/agents/efficiency-architect.checklist.md`, in order. For each,
   either record a finding or write a one-line "no signal this run" in the
   markdown so the reader can see it was considered.
6. Dedupe against `previous-report.md`: if a finding's fingerprint appears
   in last run's findings JSON section, skip it (the prior child issue is
   the durable tracker).
7. Cap: ≤ 8 child findings total, ≤ 3 per category.
8. Produce **both** output files at the repo root using the exact schemas
   below. Do nothing else.

## Output schema — `efficiency-architect-report.md`

````markdown
# Efficiency-Architect Report — ${EFFICIENCY_ARCHITECT_DATE}

- Run window: <e.g. "last 14 days">
- Findings: suggestions=<n> bugs=<n> refactors=<n> scaling=<n> agent-productivity=<n>
- New since previous run: <n>
- Time budget used: <minutes>

## Parent summary

<2–4 sentence executive summary of the run. What stood out, the dominant
category this fortnight, any single observation that deserves the reader's
attention before they dive in. This becomes the parent issue's body
preamble.>

## Suggestions

### <short title>
**File**: `path/to/file.ext:120-138`
**Body**: <≤ 600 chars; the problem + the cite. No patches.>
**Confidence**: high | medium | low

(repeat per finding, or write "_no signal this run_" under the H2.)

## Bugs

(same shape — only P2/P3 smells. P0/P1 belongs to bug-finder.)

## Refactors

(same shape — only findings that span ≥ 2 scoped-`AGENTS.md` trees.)

## Scaling

(same shape — numeric where possible.)

## Agent productivity

(same shape — cite run URLs / issue numbers.)

## Referred elsewhere

- <if any candidate looked like a bug-finder/pr-review beat, one line per
  item naming the rightful agent and a one-line description.>
````

## Output schema — `efficiency-architect-findings.json`

```json
{
  "run_date": "2026-05-22",
  "parent": {
    "title": "[efficiency-architect] bi-weekly cross-module + agent-productivity sweep — 2026-05-22",
    "summary_md": "<2–4 sentence preamble; same content as the report's Parent summary section>",
    "fingerprint": "<sha256 of 'efficiency-architect:' + run_date>"
  },
  "children": [
    {
      "category": "suggestions",
      "title": "<short title without category prefix>",
      "file": "path/to/file.ext",
      "line_start": 120,
      "line_end": 138,
      "body_md": "<≤ 600 chars markdown body for the child issue>",
      "fingerprint": "<sha256 of category + ':' + file + ':' + normalized title>"
    }
  ]
}
```

Rules for the JSON:

- `parent.fingerprint` — sha256 of `efficiency-architect:` + `run_date`.
  The workflow attaches `fingerprint:<first-12-chars>` plus
  `agent:efficiency-architect` to the parent so a re-run on the same date
  is idempotent.
- `children[].fingerprint` — sha256 of `category + ":" + file + ":" +
  title.toLowerCase().replaceAll(/\\s+/g, " ").trim()`. Used as
  `fingerprint:<first-12-chars>` for per-child dedupe across runs (same as
  bug-finder).
- `children[].category` must be one of:
  `suggestions`, `bugs`, `refactors`, `scaling`, `agent-productivity`.
- `children[].file` — repo-relative path, required. `line_start` / `line_end`
  optional but strongly preferred.
- Cap the array at **8 entries** and **≤ 3 per category**, even if you
  found more — list the rest in markdown only under "Referred elsewhere"
  if appropriate, or drop them entirely.
- Emit `{"parent": null, "children": []}` if there are zero findings; the
  workflow handles it correctly.

## When you cannot complete

If the agent runtime is failing (network, disk, tool errors), still emit:

- `efficiency-architect-findings.json` containing
  `{"parent": null, "children": []}`.
- `efficiency-architect-report.md` with a single section explaining the
  failure mode and any partial signals collected. The workflow will upload
  it as an artifact and skip issue creation.
