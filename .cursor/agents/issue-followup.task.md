# Issue follow-up — Task prompt (per run)

Copy this into a Cursor agent run (or hand it to `cursor-agent -p`) after a PR
implements fixes that reference GitHub issues.

---

## Inputs (fill in)

- **Branch**: e.g. `fix/agent-and-field-bugs`
- **PR** (optional): number or URL
- **Issue list**: explicit numbers **or** extract from `git log -1 --format=%B`
  (`#14`, `Phase A (GitHub #14–#18)`, etc.).
- **Default label**: `fix attempted — not tested` (override via env if needed).

---

## Steps

1. **`gh auth status`** — confirm logged in; repo is `gh repo view` from clone root.
2. Collect issue numbers; dedupe; **drop** any number not actually addressed
   by this branch’s diff.
3. For **each** issue, **draft** the comment (before posting):
   - Open the issue in mind (or `gh issue view N --json title,body`) so the
     text matches the **reported** problem.
   - **Fix attempted** + branch/PR link (**not field-tested** when true).
   - **How it was addressed** (bullets: files, behaviour, config knobs).
   - **What to verify** (devices, meters, flows) if non-obvious.
4. **Labels (mandatory):** run  
   `scripts/agents/gh-issue-followup.sh ensure-label`  
   then  
   `scripts/agents/gh-issue-followup.sh add-label N N N ...`  
   for **every** issue from step 2.
5. **Comments (mandatory):** for **each** of those **same** issue numbers, post
   using either:
   - `gh issue comment N --body-file path/to/N.md`, or
   - `scripts/agents/gh-issue-followup.sh comment N - <<'EOF'` … `EOF`  
   **Do not** end the run after step 4 only — every labeled issue must have a
   matching explanatory comment.
6. **PR description** (if open): add a line listing touched issues, the label
   used, and that **per-issue comments** were posted.

### Self-check before you finish

- [ ] Every touched issue has **`fix attempted — not tested`** (or override label).
- [ ] Every touched issue has a **new comment** describing the fix and verification gap.

---

## Comment template (markdown)

Use as a starting point; **customize per issue**.

```markdown
**Fix attempted** (branch `YOUR-BRANCH` / PR #YOUR_PR — **not field-tested**)

**How it was addressed:**
- …

**Please verify:**
- …
```

---

## When blocked

- No `gh`: instruct user to install and `gh auth login`.
- Permission denied on org repo: user must run labeling locally with repo write.
- Unsure if an issue is fixed: label only after user confirms, or comment
  “partial / related” without claiming resolution.
