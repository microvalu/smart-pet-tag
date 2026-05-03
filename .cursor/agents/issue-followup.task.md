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
3. For **each** issue:
   - Open the issue body in mind (or `gh issue view N --json title,body`) so
     the comment matches the **reported** problem.
   - Draft a comment:
     - **Fix attempted** + branch/PR link
     - **How it was addressed** (bullet list: files, behaviour, config knobs)
     - **What to verify** (devices, meters, flows) if non-obvious
4. **Label**: run  
   `scripts/gh-issue-followup.sh ensure-label`  
   then  
   `scripts/gh-issue-followup.sh add-label N N N ...`
5. **Comments**: for each issue, either:
   - `gh issue comment N --body-file path/to/N.md`, or
   - pipe: `scripts/gh-issue-followup.sh comment N - <<'EOF'` … `EOF`
6. **PR description** (if open): add a line listing touched issues and the label used.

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
