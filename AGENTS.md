# AGENTS.md

> Foundation document for any AI coding agent (Claude Code, OpenAI Codex,
> Gemini Code Assist, etc.) working in this repository.
>
> Read this file before doing anything else. It is intentionally small. Specialized
> agents have their own prompts under [.github/agents/](.github/agents/).

## What this repo is

Smart Pet Tag — a Flutter app + nRF52840 BLE pet tracker firmware.

```text
lib/                Flutter app (services, models, screens, widgets, database)
hardware/firmware/  Arduino/Bluefruit nRF52840 firmware (PET-TRACKER-ROM)
test/               Dart tests (unit, widget, protocol contract, firmware config)
docs/               Specs and diagrams (mlp-spec.md is the source of truth)
.github/agents/     Specialized agent prompts (bug-finder, pr-review, etc.)
.github/workflows/  CI + scheduled agents
```

The product surface is **MLP** (minimum lovable product): one **activity index**
(0–100), **Active vs Rest** labels, **trend**, **routine**, and **device trust**.
There is **no walk, no run, no step counter** in v1 — anywhere on the wire,
in the database, or in the UI. See [docs/mlp-spec.md](docs/mlp-spec.md).

## Hard contracts (changing any of these without updating both sides is a P0 bug)

- **`HourRecord` v4 is exactly 15 bytes**, packed little-endian.
  Layout in [hardware/firmware/types.h](hardware/firmware/types.h),
  parser in [lib/services/hour_record_parser.dart](lib/services/hour_record_parser.dart),
  fixtures in [test/protocol/hour_record_vectors.json](test/protocol/hour_record_vectors.json).
- **Time-sync packet is exactly 7 bytes**: `year(uint16 LE), month, day, hour, minute, second`.
  Constant `BLE_TIME_SYNC_LEN` in [hardware/firmware/config.h](hardware/firmware/config.h);
  app side in `BleService.syncTimeToTag()` in [lib/services/ble_service.dart](lib/services/ble_service.dart).
- **BLE UUIDs** must agree byte-for-byte between
  [hardware/firmware/config.h](hardware/firmware/config.h) (`SERVICE_UUID_STR`, `DATA_UUID_STR`, `TIME_UUID_STR`)
  and [lib/config/ble_config.dart](lib/config/ble_config.dart)
  (`romServiceUuid`, `romDataCharacteristicUuid`, `romTimeCharacteristicUuid`).
- **Command bytes**: `0x01` sync, `0x04` calibrate, `0x05` factory reset.
  Defined in `config.h`; mirrored in `BleConfig`.
- **Sync handshake**: phone writes 7B time → writes `0x01` → tag notifies N×15B records → tag notifies 15B all-zero end marker → phone writes 7B time again as ACK → tag clears storage. See `BleService.performRomSync` and `ble_execute_sync` / `on_time_write` in [hardware/firmware/ble_handler.cpp](hardware/firmware/ble_handler.cpp).
- **`WALL_TIME_SPEEDUP` is firmware-only** ([hardware/firmware/config.h](hardware/firmware/config.h)). The app must never reference it; it would silently break wall-clock arithmetic on the phone.
- **SQLite schema is at version 10 (MLP)** — see [lib/config/database_config.dart](lib/config/database_config.dart). Any schema change in [lib/database/database_helper.dart](lib/database/database_helper.dart) must bump the version and add an `_upgradeTables` branch.

## Conventions

- **Style is enforced.** `dart format` + `flutter analyze --no-fatal-infos` run on every PR via [.github/workflows/ci.yml](.github/workflows/ci.yml) and on every commit via [.githooks/pre-commit](.githooks/pre-commit). For Claude Code sessions, [.claude/settings.json](.claude/settings.json) also runs fast pre-stop checks (`dart format`, merge-conflict markers, scoped AGENTS.md drift) so issues get caught at end-of-turn before they hit the commit / CI gates. Do not hand-fix style; let the tools do it.
- **Lints**: see [analysis_options.yaml](analysis_options.yaml) — strict-casts/inference/raw-types are on, `prefer_single_quotes`, `require_trailing_commas`, `cancel_subscriptions`, `close_sinks`, `prefer_const_*`.
- **Imports**: `package:smart_pet_tag/...` only (relative imports are lint-banned).
- **UX tokens are enforced.** Colors, font sizes, and border radii in any `.dart` file must reference `AppColors` / `AppFontSizes` / `UiConfig.radius*` — never raw literals. CI runs [scripts/checks/check-ux-tokens.sh](scripts/checks/check-ux-tokens.sh) under the `Code Quality` job, and the same check fires as a Claude Code Stop hook ([.claude/settings.json](.claude/settings.json)). See [lib/theme/AGENTS.md](lib/theme/AGENTS.md) for the rules and the `// ux-tokens:allow` escape hatch.
- **Coverage gate**: 50% line coverage minimum on PR ([.github/workflows/ci.yml](.github/workflows/ci.yml) line 77).

## Off-limits without explicit ask

Never propose changes to these unless the user asks:

- [.github/workflows/](.github/workflows/) (CI plumbing)
- [.githooks/](.githooks/) (pre-commit)
- [pubspec.yaml](pubspec.yaml), [pubspec.lock](pubspec.lock)
- [analysis_options.yaml](analysis_options.yaml)
- [hardware/eda/pyproject.toml](hardware/eda/pyproject.toml), [hardware/eda/uv.lock](hardware/eda/uv.lock) (manage via `uv add` / `uv lock --upgrade-package`, never hand-edit)
- `ios/Podfile.lock`, `android/gradle/wrapper/gradle-wrapper.properties`

## Tracking field tests

Field tests on physical hardware (a tag + a phone) live in **[GitHub Discussions](https://github.com/microvalu/smart-pet-tag/discussions)**, not in the issue tracker and not as comments on the merged PR. Issues track the bug; the PR tracks the fix; the discussion tracks "did it actually work on a real tag in the wild."

Convention for every change that needs bench/field validation before it can be called done:

1. **Open a discussion** in the **Field Test** category (or General with the `[Field Test]` title prefix if the category doesn't exist yet — categories can only be created via the web UI).
2. **Title:** `[Field Test] PR #NN — short summary`.
3. **Body** must include, in order:
   - Link to the PR.
   - Link to every related issue.
   - Branch name.
   - `Status: field-test:pending` (flip to `pass` or `fail` after the test).
   - "What changed" — one paragraph the tester can read cold.
   - "Field test plan" — a markdown checkbox list, one box per concrete scenario (golden path, the specific failure mode the PR fixes, the edge case you most expect to regress).
   - "Result" section — left empty for the tester to fill in (device, build flavor, OS, observations).
4. **Back-link from the PR:** `gh pr comment <PR> --body "Field-test tracking: <discussion URL>"`. This is what reviewers and future-you click on when asking "is this safe to merge / safe to ship?"
5. **Don't duplicate the discussion's content in the PR description or the issue thread.** One source of truth per concern: bug in the issue, fix in the PR, field validation in the discussion.

Seed examples: discussions [#91](https://github.com/microvalu/smart-pet-tag/discussions/91), [#92](https://github.com/microvalu/smart-pet-tag/discussions/92), [#93](https://github.com/microvalu/smart-pet-tag/discussions/93).

## How agents are organized in this repo

- **Project-wide context (this file)** → general repo conventions, hard
  contracts, and the catalog below.
- **Scoped `AGENTS.md` per major directory** → focused guardrails for
  agents already working inside that subtree. Read the scoped file _in
  addition to_ this one when you're editing files in that directory.
- **Specialized agent role + invariants (stable)** → `.github/agents/<role>.system.md`.
- **Per-run instructions (changes per run)** → `.github/agents/<role>.task.md`.
- **Repo-specific checklists referenced by the role** → `.github/agents/<role>.checklist.md`.
- **Schedule + plumbing** → `.github/workflows/<role>.yml`.

### Scoped AGENTS.md catalog

- [lib/services/AGENTS.md](lib/services/AGENTS.md) — BLE, sync, parser,
  storage. The app side of the firmware-app contract.
- [lib/database/AGENTS.md](lib/database/AGENTS.md) — SQLite schema and
  migration ladder.
- [lib/config/AGENTS.md](lib/config/AGENTS.md) — config constants
  (BLE UUIDs, command bytes) mirrored with firmware.
- [lib/models/AGENTS.md](lib/models/AGENTS.md) — `ActivityHour`, `Pet`,
  shapes that span parser ↔ DB ↔ UI.
- [lib/screens/AGENTS.md](lib/screens/AGENTS.md) — screens, `mounted`
  checks, navigation.
- [lib/widgets/AGENTS.md](lib/widgets/AGENTS.md) — reusable presentational
  widgets, controller lifecycle.
- [hardware/firmware/AGENTS.md](hardware/firmware/AGENTS.md) — nRF52840
  firmware (Bluefruit, MPU6050, LittleFS, power).
- [hardware/eda/AGENTS.md](hardware/eda/AGENTS.md) — KiCad schematics,
  SKiDL codegen, ECOs.
- [test/AGENTS.md](test/AGENTS.md) — unit, widget, protocol-contract, and
  firmware-config tests; CI gates.

### Specialized agents

- **bug-finder** — twice-weekly read-only sweep for real correctness bugs and
  firmware-app contract drift. See [docs/bug-finder/README.md](docs/bug-finder/README.md).
- **issue-followup** — after a PR fixes GitHub issues, **in one pass**: add
  `fix attempted — not tested` **and** a **per-issue explanatory comment** for
  every touched issue (never label without commenting). Use `gh` /
  [scripts/agents/gh-issue-followup.sh](scripts/agents/gh-issue-followup.sh).
  Prompts: [.github/agents/issue-followup.system.md](.github/agents/issue-followup.system.md),
  [.github/agents/issue-followup.task.md](.github/agents/issue-followup.task.md);
  operator notes: [docs/issue-followup/README.md](docs/issue-followup/README.md).
- **pr-review** — walks an open PR against this repo's six known failure
  modes (cross-stack contract, LittleFS budget, pin map vs schematic,
  `mounted` after async, test coverage, format/analyze drift) and posts one
  review with **inline comments** at each cited `file:line` (or
  `--request-changes` on P0). Read-only on the worktree; never approves.
  Triggers: `pull_request` opened/ready-for-review (path-filtered to files
  the checks care about; pushes do **not** retrigger), `/review`
  issue-comment, or manual `workflow_dispatch`. Add `[skip-review]` to a
  PR title to suppress auto-runs on that PR. Phased rollout via repo var
  `PR_REVIEW_MODE` (`shadow` → `live`).
  Prompts: [.github/agents/pr-review.system.md](.github/agents/pr-review.system.md),
  [.github/agents/pr-review.task.md](.github/agents/pr-review.task.md),
  [.github/agents/pr-review.checklist.md](.github/agents/pr-review.checklist.md);
  workflow: [.github/workflows/pr-review.yml](.github/workflows/pr-review.yml).
- **efficiency-architect** — **bi-weekly** (1st + 15th of each month at
  13:07 UTC) reflective sweep for long-horizon, cross-module concerns the
  other three agents don't cover: architectural drift beyond the hard
  contracts, duplication spread across modules, scaling-headroom risks
  (LittleFS budget, SQLite migration ladder, label sprawl, test runtime),
  and agent-productivity meta-review (signal/noise of bug-finder,
  pr-review false-positive rate, prompt drift). Read-only on the worktree;
  output is a **parent issue with a task list of child issues** (≤ 8
  children per run, ≤ 3 per category). Phased rollout via repo var
  `EFFICIENCY_ARCHITECT_MODE` (`shadow` → `p0` → `live`). See
  [docs/efficiency-architect/README.md](docs/efficiency-architect/README.md).
  Prompts: [.github/agents/efficiency-architect.system.md](.github/agents/efficiency-architect.system.md),
  [.github/agents/efficiency-architect.task.md](.github/agents/efficiency-architect.task.md),
  [.github/agents/efficiency-architect.checklist.md](.github/agents/efficiency-architect.checklist.md);
  workflow: [.github/workflows/efficiency-architect.yml](.github/workflows/efficiency-architect.yml).

## Default rules for any agent in this repo

1. **Read before you write.** Always open the files you intend to modify; never edit blind.
2. **Two-sided changes.** If you touch any of the hard contracts above, update both sides and the protocol/firmware tests in the same change. CI in [.github/workflows/ci.yml](.github/workflows/ci.yml) will catch most drift.
3. **No new dependencies** without strong justification. Use `flutter pub add` (don't hand-edit `pubspec.yaml`) and commit the resulting `pubspec.lock`.
4. **No re-introducing walk/run/steps**. They were deliberately removed for MLP; see [docs/mlp-spec.md](docs/mlp-spec.md).
5. **Power and battery are first-class.** Changes in [hardware/firmware/power.cpp](hardware/firmware/power.cpp), [hardware/firmware/imu.cpp](hardware/firmware/imu.cpp), or sampling rates must keep [hardware/firmware/POWER_TODO.md](hardware/firmware/POWER_TODO.md) honest.
6. **No `print` in production paths.** Use `debugPrint`/`DBG_*` macros gated by debug level.
7. **Don't regenerate `*.g.dart` / `*.freezed.dart` by hand.** Use `dart run build_runner build`.
8. **Update scoped AGENTS.md / README.md when the file inventory of a scoped directory changes.** If you add, delete, or rename files in any directory listed in the "Scoped AGENTS.md catalog" above ([lib/services/](lib/services/AGENTS.md), [lib/config/](lib/config/AGENTS.md), [lib/models/](lib/models/AGENTS.md), [lib/screens/](lib/screens/AGENTS.md), [lib/widgets/](lib/widgets/AGENTS.md), [lib/database/](lib/database/AGENTS.md), [hardware/firmware/](hardware/firmware/AGENTS.md), [hardware/eda/](hardware/eda/AGENTS.md), [test/](test/AGENTS.md)), update that directory's `AGENTS.md` (and `README.md` if present) in the same change so the "Hot files" / responsibilities reflect what now exists. Pure modifications don't require a doc update — only adds, deletes, and renames do. Enforcement: a hard CI check ([.github/workflows/agents-md-drift.yml](.github/workflows/agents-md-drift.yml)) fails the PR if drift is detected, and the Claude Code Stop hook nudges in-session ([.claude/settings.json](.claude/settings.json)). Both call the same detector at [scripts/checks/check-agents-md-drift.sh](scripts/checks/check-agents-md-drift.sh).

## Local commands

```bash
flutter pub get
flutter analyze --no-fatal-infos
flutter test                      # all
flutter test test/protocol/       # firmware-app contract only
flutter test test/firmware/       # firmware config + pin map only
dart format .
```

## When in doubt

- Spec questions → [docs/mlp-spec.md](docs/mlp-spec.md).
- IMU rules → [hardware/firmware/imu.cpp](hardware/firmware/imu.cpp) (the code is the source of truth; see also the classifier note in [hardware/firmware/README_SKETCH.md](hardware/firmware/README_SKETCH.md)).
- Firmware sketch layout → [hardware/firmware/README_SKETCH.md](hardware/firmware/README_SKETCH.md).
- Power state → [hardware/firmware/POWER_TODO.md](hardware/firmware/POWER_TODO.md).
- Architecture overview → [docs/smart-pet-tag-architecture.drawio](docs/smart-pet-tag-architecture.drawio) and [README.md](README.md).
