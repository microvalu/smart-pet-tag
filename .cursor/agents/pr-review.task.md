# PR-Review — Task prompt (per run)

Copy this into a Cursor agent run (or hand it to `cursor-agent -p`) when you
want a focused review of a single open PR.

---

## Inputs (fill in)

- **PR**: number or URL (e.g. `48`, or `https://github.com/.../pull/48`).
- **Reviewer mode** (optional, default `comment`):
  - `comment` — post the review as a regular comment.
  - `request-changes` — only when at least one P0 is present (the agent
    upgrades automatically; this lets a human force it).
- **Skip** (optional): a list of check IDs to skip with a reason, e.g.
  `skip: [3]  # firmware not touched in this PR`.
- **Branch fallback** (optional): if `gh pr view` fails (no PR yet),
  pass the branch name so the agent can still run on `git diff main..HEAD`.

---

## Steps

1. **`gh auth status`** — abort with a clear message if not authed.
2. **Pull the PR surface area:**
   ```bash
   gh pr view <N> --json title,body,state,baseRefName,headRefName,files
   gh pr diff <N>
   gh pr checks <N> || true   # may fail under tokens without checks:read
   ```
   Some tokens (notably `GITHUB_TOKEN` in older permission shapes) cannot
   read the commit's check rollup. If `gh pr checks` errors, **do not
   abort** — fall back to the workflow's pre-collected signals when present:
   - `.pr-review/analyze.txt` — output of `flutter analyze --no-fatal-infos`
   - `.pr-review/tests.txt` — output of `flutter test --reporter compact`
   If neither is available, state `CI status: unknown` in the report; that
   is honest and not a finding.

   If `<N>` is unset and a branch was passed, fall back to:
   ```bash
   git diff origin/main...HEAD --stat
   git diff origin/main...HEAD
   ```
3. **Read [`AGENTS.md`](../../AGENTS.md)** and **every scoped `AGENTS.md`** in
   the directories touched by the diff (e.g. if the diff touches `lib/services/`,
   read `lib/services/AGENTS.md`).
4. **Walk the six checks** in
   [`pr-review.checklist.md`](pr-review.checklist.md), in order:
   1. Cross-stack contract.
   2. LittleFS partition budget.
   3. Pin map vs schematic.
   4. `mounted` checks after async.
   5. Test coverage gate.
   6. Format + analyze drift.
   For each check, either record a finding or write a one-line "skipped:
   diff doesn't touch X" so the author can see it was considered.
5. **Decide severity** per finding (P0 / P1 / P2). Tally:
   - Any P0 → review verb is `--request-changes`.
   - Otherwise → review verb is `--comment`.
6. **Write `pr-review-<N>.md`** at the repo root using the schema below.
7. **Post one review** with `gh pr review <N> <verb> --body-file
   pr-review-<N>.md`. Confirm with `gh pr view <N> --json reviews | tail`.

### Self-check before you finish

- [ ] Six checks each have a finding **or** a skip-reason — no silent skips.
- [ ] No finding without a `file:line-line` citation.
- [ ] No suggested fix > 30 lines.
- [ ] Posted exactly **one** review (no duplicates).
- [ ] If the PR touches firmware, the review notes that bench / collar
      verification is still required.

---

## Output schema — `pr-review-<N>.md`

````markdown
# PR Review — #<N> <PR title>

- Branch: `<head>` → `<base>`
- Files changed: <n> (Dart: <n>, firmware: <n>, tests: <n>, other: <n>)
- Findings: P0=<n> P1=<n> P2=<n>
- Verdict: **request-changes** | **comment** (no blockers)
- CI status: <pass | fail — list failing checks>

## Findings

### [P0] <check name>: <short title>
**File**: `path/to/file.ext:120-138`
**What**: <≤ 10 lines of quoted code or one-paragraph description>
**Why it's wrong**: <hard contract / repo invariant violated>
**Failure path**: <user does X with device in state Y → result Z>
**Suggested fix** (≤ 30 lines): <patch sketch or description + link>

(repeat per finding, sorted P0 → P2)

## Checks considered (skipped, with reason)

- [3] Pin map vs schematic — skipped: PR touches no firmware files.
- [5] Test coverage gate — skipped: no new constants or wire-format bytes.

## Notes for the author

- (optional) "Firmware touched — `flutter test` does not compile the sketch;
  bench / collar verification still required."
- (optional) "Linked issues #X #Y — leave to the issue-followup agent after
  merge; do not pre-emptively label."
````

---

## When blocked

- **`gh` not authed** → abort, tell user `gh auth login`.
- **PR not yet open** → if branch was passed, run on `git diff
  origin/main...HEAD` and write the review file but **do not** post.
  Tell the user to open the PR and re-run the agent.
- **Diff > ~2000 lines** → flag it as a process issue: this PR is too large
  for a focused review; suggest splitting. Still walk the checks but cap each
  at the top 3 hits.
- **Mounted check ambiguous** (e.g. async inside a `Provider.of(context)`
  callback that may or may not be on a `State`) → demote to P2 and ask the
  author.
