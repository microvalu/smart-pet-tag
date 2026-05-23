# GitHub issue follow-up (after a fix PR)

Use this flow when a **PR fixes or partially fixes** one or more GitHub issues and
you want the issues to reflect **what landed** without pretending **field proof**
has happened.

This is **separate** from the scheduled [bug-finder](../bug-finder/README.md)
agent (which opens findings). The **issue-followup** agent prompts live in
[`.github/agents/issue-followup.system.md`](../../.github/agents/issue-followup.system.md)
and [`.github/agents/issue-followup.task.md`](../../.github/agents/issue-followup.task.md).

## Prerequisites

- [GitHub CLI](https://cli.github.com/) (`gh`) installed.
- `gh auth login` with access to **`smartpettag/smart-pet-tag`** (or your fork;
  set `GH_REPO=owner/name` when working from a fork).

## Label

Default label: **`fix attempted — not tested`** (yellow).

GitHub **rejects commas** in label names. If you prefer another name, export:

```bash
export ISSUE_FOLLOWUP_LABEL='your-label-here'
```

## Required flow (agents + humans)

When a fix **lands** for one or more GitHub issues, **both** steps apply to **each**
touched issue in the **same** pass:

1. **Add the label** — `ensure-label` then `add-label` (board shows “attempted, not verified”).
2. **Post a comment** — Explain **what** changed, **where** (paths / knobs), and **what**
   still needs field or bench proof. No issue should be labeled without a comment, and
   comments without the label are incomplete for this workflow.

Agent prompts that encode this: [`.github/agents/issue-followup.system.md`](../../.github/agents/issue-followup.system.md)
and [`.github/agents/issue-followup.task.md`](../../.github/agents/issue-followup.task.md).

## Script helper

From repo root:

```bash
chmod +x scripts/agents/gh-issue-followup.sh   # once

scripts/agents/gh-issue-followup.sh ensure-label
scripts/agents/gh-issue-followup.sh add-label 14 15 16

# Comment from file:
scripts/agents/gh-issue-followup.sh comment 14 /tmp/issue-14.md

# Comment from heredoc:
scripts/agents/gh-issue-followup.sh comment 14 - <<'EOF'
**Fix attempted** …
EOF
```

Dry run:

```bash
DRY_RUN=1 scripts/agents/gh-issue-followup.sh add-label 14 15
```

## Invoking the Claude Code agent

1. Open **Claude Code agent** with the **issue-followup** task file pasted or referenced.
2. Supply: branch name, PR link, and issue numbers (or ask the agent to parse the
   latest commit message).
3. Confirm the agent completes **label + comment** for every issue (see **Required flow**).
4. Review drafted comments before posting if the run is sensitive.

## After verification

Remove the label or add one such as **`verified`** / **`field-tested`**, and
close the issue or leave a final comment with test evidence — team convention.
