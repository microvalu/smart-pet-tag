# Bug-Finder Agent — Operator's Manual

Scheduled Cursor agent that scans the repo for real correctness bugs and
firmware-app contract drift, then opens deduped GitHub issues. Read-only on
the working tree. Capped at 5 issues per run.

**Schedule:** twice weekly at **13:00 UTC** (≈ 20:00 ICT) — **Mondays**
(weekly deep sweep + dependency review) and **Thursdays** (focused mid-week
catchup over the last **96 h** of diffs — sized for the Mon→Thu = 72 h gap
plus a 24 h buffer). Adjust the cron in
[.github/workflows/bug-finder.yml](../../.github/workflows/bug-finder.yml)
if you want a different cadence; `workflow_dispatch` is always available
for ad-hoc runs.

> **Where everything lives:**
>
> - System prompt (stable role): [.cursor/agents/bug-finder.system.md](../../.cursor/agents/bug-finder.system.md)
> - Task prompt (per-run): [.cursor/agents/bug-finder.task.md](../../.cursor/agents/bug-finder.task.md)
> - Checklist (T1/T2/T3): [.cursor/agents/bug-finder.checklist.md](../../.cursor/agents/bug-finder.checklist.md)
> - Auto-attached IDE rule: [.cursor/rules/bug-finder.mdc](../../.cursor/rules/bug-finder.mdc)
> - Issues script: [scripts/agents/bug-finder-open-issues.sh](../../scripts/agents/bug-finder-open-issues.sh)
> - Workflow: [.github/workflows/bug-finder.yml](../../.github/workflows/bug-finder.yml)
> - Project-wide agent foundation: [AGENTS.md](../../AGENTS.md)

## One-time setup

### 1. Required: `CURSOR_API_KEY` secret

Settings → Secrets and variables → Actions → **New repository secret**

- Name: `CURSOR_API_KEY`
- Value: an API key from your Cursor account (Settings → Integrations →
  API Keys → Create). The agent uses this to authenticate the
  `cursor-agent` CLI.

The workflow refuses to run without this secret and writes a clear error
into the workflow log.

### 2. Optional: pin a model

Settings → Secrets and variables → Actions → **Variables** tab → New
repository variable.

- Name: `CURSOR_AGENT_MODEL`
- Value: any model slug supported by `cursor-agent`. Suggested choices,
  in order of preference for this job:

  | Slug                       | When to use                                     |
  | -------------------------- | ----------------------------------------------- |
  | _(unset / `auto`)_         | First run; let Cursor pick the default.         |
  | (a strong reasoning model) | Steady state once the checklist is tuned.       |
  | (a fast/cheap model)       | Cost-sensitive deployments; expect more noise.  |

  The exact slugs change as Cursor updates its catalog. Pick whatever your
  Cursor account currently exposes; the variable can be edited any time
  without code changes.

### 3. Optional: choose a rollout phase

Settings → Variables → New repository variable.

- Name: `BUG_FINDER_MODE`
- Value: one of
  - `shadow` (default if unset) — run agent, upload artifacts, **do not**
    open issues. Use this for week 1 to tune the checklist for noise.
  - `p0` — open issues for severity P0 only.
  - `p0p1` — open P0 and P1, capped at 5 per run.

A single `workflow_dispatch` invocation can override this via the `mode`
input without changing the variable.

## Suggested rollout

Per the plan in [.cursor/plans/](../../.cursor/plans/). With the
twice-weekly cadence, expect ~2 scheduled runs per phase per week — give
each phase enough wall-clock to see real signal before promoting.

1. **Phase 1 — `shadow`.** Trigger `workflow_dispatch` 3–5 times. Read the
   `bug-finder-report` artifact. If a finding is a false positive, add the
   anti-pattern to the [checklist](../../.cursor/agents/bug-finder.checklist.md)
   under "Anti-patterns (do not flag)" and re-run. Repeat until signal:noise
   feels right.
2. **Phase 2 — `p0`.** Flip `BUG_FINDER_MODE=p0`. Watch the issue list. If
   any P0 is wrong, close it and edit the checklist; the fingerprint label
   prevents the same finding being reopened.
3. **Phase 3 — `p0p1`.** Flip `BUG_FINDER_MODE=p0p1`. The 5/run cap is
   enforced by the issues script; if the cap is being hit consistently,
   triage the backlog before relaxing.

> The Monday weekly sweep (full tree + dependency review) is built into
> the schedule from day one, since Mon is one of the two scheduled days.
> No separate flag to flip.

## How to trigger manually

```bash
gh workflow run bug-finder.yml \
  -f mode=shadow \
  -f deep_sweep=false
```

`mode` is one of `""` (use repo variable), `shadow`, `p0`, `p0p1`.
`deep_sweep=true` forces weekly-mode behavior on any day.

To watch the run:

```bash
gh run watch
gh run download --name bug-finder-report     # latest report + JSON
gh run download --name bug-finder-signals    # analyze.txt, tests.txt, agent log
```

## How to read a finding

Each issue body has the same shape:

```text
Severity: P0
Category: protocol-drift
File: lib/services/hour_record_parser.dart:42-58
Fingerprint: 6bf6326e3724

<1-3 sentence summary>
```

The full report (file/line context, suggested fix, confidence) lives in
the `bug-finder-report` artifact for the run linked at the bottom of the
issue. Open the artifact, search for the title, read the failure path, then
either:

- **Fix it.** Open a PR; close the issue with a reference to the PR.
- **Reject it as a false positive.** Close the issue with a one-line reason.
  The fingerprint label prevents re-opening for the same lines next run.
- **Defer it.** Add the `triaged` label and leave it open. The cap counts
  _open_ issues per run, so a deferred issue costs nothing for future runs.

## How dedupe works

The issues script computes (or trusts) a sha256 fingerprint over
`category + ":" + file + ":" + normalized_summary`. The first 12 chars are
attached as a label `fingerprint:<12chars>`. Before creating an issue, the
script searches open issues with both the `bug-finder` label **and** the
matching `fingerprint:` label. A hit means the issue already exists; the
script logs and skips.

To intentionally re-create a stale issue: delete the `fingerprint:<...>`
label from the closed issue, or close the issue and let the next run
re-evaluate.

## Updating the checklist when a false positive recurs

When the same false positive appears twice in a row:

1. Read the finding's "Failure path". If it can't survive scrutiny, the
   pattern itself is wrong — add it to the **"Anti-patterns (do not flag)"**
   section at the bottom of
   [.cursor/agents/bug-finder.checklist.md](../../.cursor/agents/bug-finder.checklist.md)
   with a one-line explanation.
2. If the rule itself is fine but the agent is mis-applying it, sharpen the
   _evidence_ line under the matching T1/T2/T3 item to reference the exact
   constant or function it should look at.
3. Never edit `bug-finder.system.md` reactively. That file is the stable
   role and severity rubric; tune behavior via the checklist or the rule.

## Running locally (without GitHub)

The agent itself can be run locally with Cursor's CLI, but the issues
script needs `gh` auth and the GitHub token. Useful patterns:

```bash
mkdir -p .bug-finder
flutter analyze --no-fatal-infos | tee .bug-finder/analyze.txt
flutter test --reporter compact   | tee .bug-finder/tests.txt

# Render the per-run prompt with today's substitutions:
BUG_FINDER_DATE=$(date -u +%F) BUG_FINDER_DOW=$(date -u +%u) \
  envsubst < .cursor/agents/bug-finder.task.md > /tmp/bf-task.md

cursor-agent -p "$(cat /tmp/bf-task.md)" --output-format text

# Then dry-run the issues script in shadow mode (no gh calls):
BUG_FINDER_MODE=shadow ./scripts/agents/bug-finder-open-issues.sh
```

## Failure modes and what to do

| Symptom                                         | Diagnosis                                       | Fix                                                                                                                        |
| ----------------------------------------------- | ----------------------------------------------- | -------------------------------------------------------------------------------------------------------------------------- |
| Workflow fails at "Run Cursor bug-finder agent" | Bad/missing `CURSOR_API_KEY`, model unavailable | Check the secret value; unset `CURSOR_AGENT_MODEL` to fall back                                                            |
| `bug-finder-findings.json` is not a JSON array  | Agent emitted malformed output                  | The validate step renames the file to `.invalid.json`; inspect via the `bug-finder-report` artifact and tighten the prompt |
| Cap reached every run                           | Either too noisy, or genuinely many P1s         | Triage the backlog; if noisy, sharpen the checklist                                                                        |
| Same finding re-opens after closing             | Closed issue lost its `fingerprint:` label      | Re-add the label, or open a new one and let dedupe close future runs                                                       |
| Run-time exceeds 25 min                         | Working set too large                           | Stay in focused mode; only use `deep_sweep=true` on Mondays                                                                |
