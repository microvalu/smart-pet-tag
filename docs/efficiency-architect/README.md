# Efficiency-Architect Agent — Operator's Manual

Scheduled Cursor agent that performs a slow **bi-weekly cross-module +
agent-productivity sweep** and opens a **parent issue with a task list of
child issues**. Read-only on the working tree. Capped at **8 children per
run**, **3 per category**.

**Schedule:** every other week, **13:07 UTC** (≈ 20:07 ICT) on the **1st
and 15th** of each month. Predictable calendar; off-:00 minute to avoid
the cron stampede (matches the convention used by bug-finder). Adjust the
cron in [.github/workflows/efficiency-architect.yml](../../.github/workflows/efficiency-architect.yml)
if you want a different cadence; `workflow_dispatch` is always available
for ad-hoc runs.

> **Where everything lives:**
>
> - System prompt (stable role): [.cursor/agents/efficiency-architect.system.md](../../.cursor/agents/efficiency-architect.system.md)
> - Task prompt (per-run): [.cursor/agents/efficiency-architect.task.md](../../.cursor/agents/efficiency-architect.task.md)
> - Checklist (the five categories): [.cursor/agents/efficiency-architect.checklist.md](../../.cursor/agents/efficiency-architect.checklist.md)
> - Issues script: [scripts/agents/efficiency-architect-open-issues.sh](../../scripts/agents/efficiency-architect-open-issues.sh)
> - Workflow: [.github/workflows/efficiency-architect.yml](../../.github/workflows/efficiency-architect.yml)
> - Project-wide agent foundation: [AGENTS.md](../../AGENTS.md)
> - Original proposal: [GitHub issue #77](https://github.com/smartpettag/smart-pet-tag/issues/77)

## What it is (and isn't)

This agent is **reflective**, not reactive. It looks at the seams between
modules, scaling headroom, and the productivity of the other AI agents.
It's the slowest cadence in the agent set, and the issue tree it produces
is meant to be triaged in a sitting rather than read live.

It is explicitly **not**:

- **bug-finder** — owns P0/P1 correctness sweeps. Hard-contract drift
  (15 B record, 7 B time packet, BLE UUIDs, schema-without-migration)
  belongs there.
- **pr-review** — owns per-PR checks against six failure modes.
- **issue-followup** — owns post-merge labeling.

If a candidate finding fits one of those beats, the architect refers it
under a "Referred elsewhere" section in the report and drops it from the
issue tree.

## The five categories

| Category | What belongs here |
|----------|-------------------|
| **Suggestions** | Forward-looking improvements that don't fit the other four. Lower bar. |
| **Bugs** | P2/P3 smells only. **Never** P0/P1 — those go to bug-finder. |
| **Refactors** | Duplication / diverged patterns spanning ≥ 2 scoped-`AGENTS.md` trees. Single-tree refactors are normal authorship, not architect scope. |
| **Scaling** | Numeric headroom risks (LittleFS budget, schema ladder, label sprawl, test runtime, CI minutes). |
| **Agent productivity** | Signal/noise of bug-finder + pr-review, prompt drift vs current AGENTS.md, fingerprint-label sprawl. |

See [.cursor/agents/efficiency-architect.checklist.md](../../.cursor/agents/efficiency-architect.checklist.md)
for the specific checks under each.

## Output shape — parent + children

Each run produces:

- **One parent issue** titled `[efficiency-architect] bi-weekly cross-module + agent-productivity sweep — <date>`, labeled
  `agent:efficiency-architect` + `long-term-efficiency` + `fingerprint:<12hex>`.
  Body has one H2 per category with a GitHub task list (`- [ ] #N`)
  linking to child issues from this run. Closing a child checks its box
  in the parent automatically (native GH behavior).
- **Up to 8 child issues**, one per finding, capped at 3 per category.
  Each child is labeled `agent:efficiency-architect` + `type:<category>`
  + `fingerprint:<12hex>`. Agent-productivity children additionally get
  `agent-productivity`.

Dedupe is per-fingerprint, same as bug-finder. A child that already has
an open issue with its fingerprint is **linked under the new parent**
rather than recreated.

## One-time setup

### 1. Required: `CURSOR_API_KEY` secret

Settings → Secrets and variables → Actions → **New repository secret**

- Name: `CURSOR_API_KEY`
- Value: a Cursor API key (same secret already used by bug-finder and
  pr-review; if those agents work, this one will too).

### 2. Optional: pin a model

Settings → Variables → New repository variable.

- Name: `EFFICIENCY_ARCHITECT_MODEL`
- Value: any model slug `cursor-agent` accepts. Suggested order:
  - _(unset / `auto`)_ — first run; let Cursor pick.
  - Strong reasoning model (Opus-class) — steady state. Long-horizon
    reasoning is the core value here; the bi-weekly cadence makes the
    extra cost easy to absorb.
  - Fast/cheap model — cost-sensitive; expect more noise.

### 3. Optional: choose a rollout phase

Settings → Variables → New repository variable.

- Name: `EFFICIENCY_ARCHITECT_MODE`
- Value:
  - `shadow` (default if unset) — run agent, upload artifacts, **do not**
    open issues. Use for week 1 to tune the checklist for noise.
  - `p0` — open the **parent** issue only; no children.
  - `live` — open parent + children, capped at 8/run and 3/category.

A single `workflow_dispatch` invocation can override this via the `mode`
input without changing the variable.

## Suggested rollout

The cadence is slow (every 2 weeks), so don't rush phases. The signal
density per run is low by design; that's the point.

1. **Phase 1 — `shadow` (Run #1 only).** Trigger
   `workflow_dispatch` once. Read the `efficiency-architect-report`
   artifact end-to-end. If a finding is clearly out of scope, add the
   pattern to the **"Anti-patterns (do not flag)"** section at the
   bottom of [.cursor/agents/efficiency-architect.checklist.md](../../.cursor/agents/efficiency-architect.checklist.md)
   with a one-line reason and re-run.
2. **Phase 2 — `p0` (Runs #2–3).** Flip
   `EFFICIENCY_ARCHITECT_MODE=p0`. The parent issue gets created, but
   children stay in the artifact. Triage the body's task-list claims; if
   the parent summary reads like a useful 2-week digest, promote.
3. **Phase 3 — `live` (Run #4+).** Flip
   `EFFICIENCY_ARCHITECT_MODE=live`. The 8/run + 3/category caps are
   enforced by the issues script.

## How to trigger manually

```bash
gh workflow run efficiency-architect.yml \
  -f mode=shadow \
  -f window="14 days"
```

`mode` is one of `""` (use repo variable), `shadow`, `p0`, `live`.
`window` is any string `git log --since=` accepts (`"14 days"`, `"30
days"`, `"1 month"`).

To watch / pull artifacts:

```bash
gh run watch
gh run download --name efficiency-architect-report   # report + JSON
gh run download --name efficiency-architect-signals  # pre-collected signals
```

## How to read a finding

Each **child** issue body has the same shape:

```text
Category: scaling
File: lib/database/database_helper.dart:120-138
Fingerprint: 6bf6326e3724

<≤ 600 char body — the problem, the cite, no patches>
```

The **parent** issue body has the run summary (2–4 sentences) and the
five H2 task lists. Close child issues normally (PR reference or
"won't-do" reason); the parent's task-list checkbox flips automatically.

## How dedupe works

Two layers:

- **Parent fingerprint** — sha256 of `efficiency-architect:` + run date.
  The first 12 chars become `fingerprint:<12hex>`. Re-running the same
  workflow on the same day finds the existing parent and skips creating
  a duplicate.
- **Child fingerprint** — sha256 of `category + ":" + file + ":" +
  normalized_title`. Same scheme as bug-finder. If a child finding's
  fingerprint already has an open issue, the script links the existing
  issue under the new parent rather than recreating it.

To force a re-create: delete the `fingerprint:<...>` label from the
closed issue, or close + let the next run re-evaluate.

## Updating the checklist when a false positive recurs

Same playbook as bug-finder:

1. If the rule itself is wrong, add the case to **"Anti-patterns (do not
   flag)"** at the bottom of [.cursor/agents/efficiency-architect.checklist.md](../../.cursor/agents/efficiency-architect.checklist.md)
   with a one-line reason.
2. If the rule is fine but the agent is mis-applying it, sharpen the
   *evidence* line under the matching C1–C5 entry to reference the
   specific file/constant.
3. **Don't** edit `efficiency-architect.system.md` reactively. That file
   is the stable role and severity rubric; tune via the checklist.

## Running locally (without GitHub)

The agent can be exercised locally with Cursor's CLI; the issues script
needs `gh` auth and the token.

```bash
mkdir -p .efficiency-architect
flutter analyze --no-fatal-infos | tee .efficiency-architect/analyze.txt
flutter test --reporter compact   | tee .efficiency-architect/tests.txt
find lib hardware/firmware -name '*.dart' -o -name '*.cpp' -o -name '*.h' \
  | xargs wc -l > .efficiency-architect/loc.txt
gh label list --limit 200 > .efficiency-architect/labels.txt

# Render the per-run prompt with today's substitutions:
EFFICIENCY_ARCHITECT_DATE=$(date -u +%F) \
  EFFICIENCY_ARCHITECT_WINDOW="14 days" \
  envsubst < .cursor/agents/efficiency-architect.task.md > /tmp/ea-task.md

cursor-agent -p "$(cat /tmp/ea-task.md)" --output-format text

# Dry-run the issues script in shadow mode (no gh calls):
EFFICIENCY_ARCHITECT_MODE=shadow ./scripts/agents/efficiency-architect-open-issues.sh
```

## Open questions (from the original proposal)

The four open questions in [issue #77](https://github.com/smartpettag/smart-pet-tag/issues/77)
are not yet finalized; defaults below match the v1 scaffold:

1. **Model selection** — defaulted to `auto`. Override via repo var
   `EFFICIENCY_ARCHITECT_MODEL`.
2. **Child cap per run** — **8**, with a **3-per-category** sub-cap so a
   single category can't monopolize the parent.
3. **Parent retention** — **one parent per run**. Old parents stay open
   as rolling trackers; humans close them when triaged. The
   "rolling-tracker append-to-existing-parent" alternative is on the
   table for v2 if the per-run parents prove too chatty.
4. **Agent-productivity isolation** — kept in the **same parent** for
   now (under its own H2 section). The `agent-productivity` label is
   attached to those children so they can be filtered out later if the
   noise complains.

## Failure modes and what to do

| Symptom | Diagnosis | Fix |
|---|---|---|
| Workflow fails at "Run Cursor efficiency-architect agent" | Bad/missing `CURSOR_API_KEY`, model unavailable | Check secret; unset `EFFICIENCY_ARCHITECT_MODEL` to fall back to `auto` |
| `efficiency-architect-findings.json` validation warning | Agent emitted malformed object | The validate step renames to `.invalid.json`; inspect via artifact and tighten the prompt |
| Parent created but no children | Mode is `p0` (parent-only) — expected | Promote to `live` once parent summaries read well |
| Same child re-opens after closing | Closed issue lost its `fingerprint:` label | Re-add the label or open a new issue and let dedupe close future runs |
| One category dominates the parent | Per-category cap not enforced | The script enforces 3/category; if you're seeing 4+, the cap env var was overridden — check `MAX_CHILDREN_PER_CATEGORY` |
| Parent body says "_no signal this run_" under every H2 | Genuinely quiet fortnight, or prompt too strict | Read the artifact's "Referred elsewhere" section; if findings landed in other agents' beats, that's healthy |
