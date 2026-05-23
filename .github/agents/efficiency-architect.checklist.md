# Efficiency-Architect Checklist (project-specific)

Five categories, in order. **Walk every category each run** — even if the
result is "no signal this run". Silence is allowed but must be explicit so
the reader knows it was considered.

Findings are deduped per-child by `fingerprint:<12hex>` label, same as
bug-finder. If a category produces nothing, write a one-line "no signal
this run" under its H2 in the report and move on.

---

## C1 — Suggestions

Lower bar than the other categories. Forward-looking improvements that
don't fit the other four buckets. Examples that have surfaced before:

- An entire surface area with no tests (e.g. all of `lib/screens/` has 0
  widget tests for a screen).
- Missing instrumentation: a code path that fails silently (`catch (_)
  {}`) where adding a `debugPrint` would have shortened a debug session.
- DX wins: a `Makefile` / `just` target that everyone in the repo
  reinvents in shell history.
- Documentation gaps that aren't drift but are missing-by-design (e.g.
  no `lib/services/AGENTS.md` field exists for an active subsystem).

**Do not** propose:

- New dependencies (`AGENTS.md` rule 3 — observation only).
- New abstractions inside one file (no premature abstraction).
- Style fixes (handled by `dart format` and `flutter analyze`).

**Evidence**: cite the file/range or the search command (`rg -c '^void
test' test/widgets/ | wc -l`).

---

## C2 — Bugs (P2 / P3 only)

Risky patterns that aren't yet failing but will under foreseeable change.
**Never** P0 or P1 — those belong to bug-finder. If a candidate looks
P0/P1, drop it and write one line under "Referred elsewhere" naming
bug-finder.

Examples:

- A `Timer` that's cancelled but the cancel races a `setState`.
- A constant duplicated in two files where both happen to agree today but
  there's no test pinning them together.
- A try/catch that swallows a specific exception type that downstream code
  also catches, masking the original.

**Evidence**: cite `file:line` and a one-sentence "what changes will
unmask this".

---

## C3 — Refactors (cross-module only)

The defining test: a refactor finding here must span **≥ 2 scoped
`AGENTS.md` trees** (i.e. ≥ 2 of: `lib/services/`, `lib/database/`,
`lib/config/`, `lib/models/`, `lib/screens/`, `lib/widgets/`,
`hardware/firmware/`, `hardware/eda/`, `test/`). If it lives entirely in
one tree, it belongs in that scope's day-to-day work, not here.

Examples:

- Same error-handling pattern diverging across `BleService`, `StorageService`,
  and `AutoSyncService` (3 peers in `lib/services/`) — these all share a
  scoped `AGENTS.md`, so this is **inside** one tree → not a refactor
  finding here.
- A config constant duplicated between `lib/config/ble_config.dart` and
  `hardware/firmware/config.h` (the firmware-app contract surface). If
  there's no protocol test pinning them, that's a cross-tree refactor.
- A widget controller lifecycle pattern (`dispose()` ordering) repeated
  across `lib/widgets/` and `lib/screens/` — two trees → eligible.

**Do not** propose:

- A new layer of abstraction "for future flexibility". Three similar lines
  is better than a premature abstraction (`AGENTS.md` agent rules).
- Renaming for taste.

**Evidence**: cite all files in scope (`file:line`, repeated). Quantify
duplication ("the same 12-line block appears in 3 files").

---

## C4 — Scaling

Numeric headroom risks the team will hit if growth continues. Always
quantify; without numbers, demote to Suggestion.

Specific checks:

### C4.1 — LittleFS partition budget (firmware)

- Adafruit BSP gives LittleFS **7 × 4096 = 28 KB** in the production
  partition.
- Current usage:
  - `hours.bin` = `STORAGE_MAX_RECORDS × HOUR_RECORD_SIZE` (see
    `hardware/firmware/config.h` + `hardware/firmware/types.h`).
  - `last_sync.bin` = `BLE_TIME_SYNC_LEN` = 7 bytes.
- Flag when total > 24 KB (85% of budget) **and** the diff lookback shows
  growth.

### C4.2 — SQLite migration ladder length

- `DatabaseConfig.version` in `lib/config/database_config.dart` — current
  is **10**.
- Each step ≥ ~5 lines in `_upgradeTables` in
  `lib/database/database_helper.dart`. Long ladders slow first-open on
  upgrade users.
- Flag when:
  - Version > 15 (proxy for "consider a baseline migration").
  - Or a single `_upgradeTables` branch > 30 lines (it's doing too much).

### C4.3 — Test runtime growth

- Read `.efficiency-architect/tests.txt`. Total runtime, and per-suite
  breakdown if available.
- Flag when total runtime > 90 s, or when a single test file > 15 s.
  Slow tests are the leading indicator of CI minute bloat.

### C4.4 — Label sprawl

- Read `.efficiency-architect/labels.txt`.
- `fingerprint:<12hex>` labels are durable per-finding dedupers. The
  count grows monotonically with closed findings (we don't reap them).
- Flag when count > **40** with a short note suggesting a sweep of closed
  issues older than 90 days to delete their fingerprint labels.

### C4.5 — BLE MTU usage

- Default ATT MTU is 23 bytes payload (`23 - 3 = 20` data bytes per
  notification). Current 15-byte HourRecord fits with headroom.
- Flag if a recent diff to `hardware/firmware/types.h` grows
  `HOUR_RECORD_SIZE` past 18 bytes (margin before MTU exchange becomes
  required).

### C4.6 — CI minute consumption

- Read `gh run list --limit 50 --json conclusion,durationMs` if
  available. Flag the **median** workflow duration when > 8 min — a
  proxy for "CI is now the slow path", not the lint."

---

## C5 — Agent productivity

Meta-review of the other AI agents. **Cite run URLs or issue numbers**;
without citations, drop the finding.

### C5.1 — Bug-finder signal/noise

- Read `.efficiency-architect/bug-finder-recent.json` (last 4 runs).
- For each finding, check the linked issue's state:
  - Closed with a fix-up PR → **signal**.
  - Closed with "false positive" or "wontfix" → **noise**.
  - Open and unaddressed > 30 days → **stale**.
- Flag when noise rate > 30% across the lookback window.

### C5.2 — pr-review false positives

- Read `.efficiency-architect/pr-review-recent.json` (last 8 runs).
- Find findings that the PR author marked resolved without a code change
  (`gh pr view <N> --json reviewThreads`).
- Flag when > 25% of findings are dismissed without change.

### C5.3 — Prompt drift vs current `AGENTS.md`

- Diff `.cursor/agents/<name>.{system,task,checklist}.md` references
  against the current `AGENTS.md`:
  - Hard contracts that have changed (15B record, schema version,
    UUIDs) but the agent prompt still cites old values.
  - Scoped `AGENTS.md` files that exist but aren't read by the agent.
- Flag specific stale citations with both the agent file and the
  authoritative `AGENTS.md` line.

### C5.4 — Fingerprint-label sprawl

- See C4.4. Cross-listed because it affects bug-finder dedup performance.

### C5.5 — Agent runs timing out or emitting `[]`

- `gh run list --workflow=bug-finder.yml --limit 8 --json
  conclusion,durationMs,databaseId`. If > 2 of 8 emitted `[]` (zero
  findings) **and** the lookback diff is non-trivial, that's a signal the
  prompt has drifted from real bug surface.
- Same drill for `pr-review.yml` if applicable.

### C5.6 — Anti-pattern accretion in checklists

- `bug-finder.checklist.md` has an "Anti-patterns (do not flag)" section
  that grows monotonically. If it grew by > 5 entries since the last
  efficiency-architect run, the rule itself may be too coarse — surface
  for human review.

---

## Anti-patterns (do not flag)

- A finding that would fit bug-finder's beat (P0/P1, hard-contract,
  protocol-drift) — refer it instead.
- A finding that lives in one scoped `AGENTS.md` tree — it belongs in
  that subteam's regular work.
- "We should add walks / runs / steps / sleep" — architecturally
  forbidden by MLP (`docs/mlp-spec.md`).
- "Add dependency X" — agent rule 3 says we observe; we don't propose.
- Style/format/lint findings — the lint config and pre-commit hook own
  those.
- Single-file refactors — those are normal authorship; not architect
  scope.
- Findings without numeric evidence in Scaling, or without run URLs in
  Agent productivity. Demote or drop.
