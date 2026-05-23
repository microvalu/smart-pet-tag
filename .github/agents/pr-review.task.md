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
   3. Pin map vs schematic / EDA.
   4. `mounted` checks after async.
   5. Test coverage gate.
   6. Format + analyze drift.
   For each check, either record a finding or write a one-line "skipped:
   diff doesn't touch X" so the author can see it was considered.
5. **Decide severity** per finding (P0 / P1 / P2). Tally:
   - Any P0 → verdict `request-changes`.
   - Otherwise → verdict `comment`.
6. **Write both artifacts** at the repo root:
   - `pr-review-<N>.md` — human-readable review (schema below).
   - `pr-review-<N>.json` — machine-readable sidecar (schema below). The
     CI workflow uses this to post **inline review comments** anchored at
     each finding's `file:line`, so every finding **must** carry a
     non-null `path` and `line_start`.
7. **Posting**:
   - Under CI: `PR_REVIEW_DRY_RUN=1` is always set; the workflow does the
     posting from the JSON sidecar. **You do not call `gh pr review`.**
   - Interactive only: post with `gh pr review <N> <verb> --body-file
     pr-review-<N>.md`. Confirm with `gh pr view <N> --json reviews | tail`.

### Self-check before you finish

- [ ] Six checks each have a finding **or** a skip-reason — no silent skips.
- [ ] Every finding has `path`, `line_start`, and (where applicable)
      `line_end` in the JSON. The workflow drops findings without a line
      from the inline set; that's a regression in review value, so don't
      emit them.
- [ ] Every `body_md` is ≤ 280 chars. No "Why it's wrong" / "Failure
      path" / "Suggested fix" sub-headers. The reviewer flags; the
      resolver investigates.
- [ ] Markdown's `Findings: P0=N P1=N P2=N` line and JSON's `tally` agree.
- [ ] Posted at most **one** review (skip the call entirely under CI).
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
`path/to/file.ext:120-138` — <one-line statement of what's wrong; conflicts with `<authoritative source>` (`other/file:line`)>

(repeat per finding, sorted P0 → P2; **one line per finding** in the
markdown summary — no sub-headers, no Failure-path paragraph, no
Suggested-fix snippet. The resolver opens the file and investigates.)

## Checks considered (skipped, with reason)

- [3] Pin map vs schematic / EDA — skipped: PR touches no firmware files.
- [5] Test coverage gate — skipped: no new constants or wire-format bytes.

## Notes for the author

- (optional) "Firmware touched — `flutter test` does not compile the sketch;
  bench / collar verification still required."
- (optional) "Linked issues #X #Y — leave to the issue-followup agent after
  merge; do not pre-emptively label."
````

---

## Output schema — `pr-review-<N>.json`

```json
{
  "pr": 49,
  "verdict": "comment",
  "tally": {"p0": 0, "p1": 1, "p2": 0},
  "ci_status": "pass",
  "findings": [
    {
      "severity": "P1",
      "check": "Pin map vs schematic / EDA",
      "title": "MPU shorthand drifts from firmware_config_test.dart",
      "path": ".cursor/agents/pr-review.checklist.md",
      "line_start": 144,
      "line_end": 146,
      "body_md": "MPU pin numbers don't match `test/firmware/firmware_config_test.dart`. See that file for the authoritative pin map."
    }
  ],
  "skipped": [
    {"check": 1, "name": "Cross-stack contract", "reason": "diff touches no contract files"}
  ],
  "notes": [
    "Firmware not touched — no bench verification needed."
  ]
}
```

Rules for the JSON:

- `pr` — PR number, integer.
- `verdict` — `"comment"` if `tally.p0 == 0`, else `"request-changes"`.
- `tally.p0` / `p1` / `p2` — finding counts, must match the markdown header.
- `ci_status` — `"pass"`, `"fail"`, or `"unknown"`.
- `findings[]` — one entry per finding, sorted P0 → P2:
  - `severity` — `"P0"`, `"P1"`, or `"P2"`.
  - `check` — short check name (e.g. `"Cross-stack contract"`).
  - `title` — one-line title without severity prefix (the workflow adds it).
  - `path` — repo-relative path. **Must** be a file in the PR's diff,
    otherwise the GitHub API rejects the inline anchor.
  - `line_start` — required, the first line of the cited range.
  - `line_end` — optional; if present and `> line_start`, the inline
    comment is multi-line; if absent or equal to `line_start`, single-line.
  - `body_md` — **terse** markdown body for the inline comment. ≤ 280
    chars, ≈ 2–3 lines. State the problem in one clause and point at the
    authoritative source-of-truth (`see other/file:line`). **No** What /
    Why / Failure-path / Suggested-fix sub-headers, no code blocks, no
    rationale paragraphs — the resolver investigates from there. Token
    discipline matters; the per-finding text gets posted on every run.
- `skipped[]` — one entry per skipped check; `check` is the integer ID
  (1–6), `name` is the human-readable name, `reason` is the one-line skip
  reason.
- `notes[]` — author-facing notes (e.g. firmware verification reminder).
  Strings, not objects.

If there are zero findings, emit `findings: []` (a valid empty array). The
workflow handles it correctly.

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
