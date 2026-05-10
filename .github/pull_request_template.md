<!-- markdownlint-disable-file MD041 -->
<!--
Thanks for the PR. The checklist below is the same drift the scheduled
bug-finder agent looks for; running it at write-time saves a round-trip.
Skip items that don't apply, but don't delete them — reviewers scan for the
unchecked ones.
-->

## Summary

<!-- 1–3 sentences. Why this PR exists, not what it does line-by-line. -->

## Type of change

- [ ] Feature
- [ ] Fix
- [ ] Refactor / cleanup
- [ ] Docs / agent guidance
- [ ] CI / tooling
- [ ] Firmware (`hardware/firmware/`)

## Drift checklist

Touched the **firmware-app contract**? (`HourRecord`, time-sync packet, BLE UUIDs, command bytes)

- [ ] Both sides updated in this PR — `hardware/firmware/types.h` / `config.h` _and_ `lib/services/hour_record_parser.dart` / `lib/config/ble_config.dart`.
- [ ] Fixtures in [test/protocol/hour_record_vectors.json](../test/protocol/hour_record_vectors.json) updated, and `flutter test test/protocol/` passes locally.

Changed **SQLite schema** in [lib/database/database_helper.dart](../lib/database/database_helper.dart)?

- [ ] Bumped `DatabaseConfig.version` in [lib/config/database_config.dart](../lib/config/database_config.dart).
- [ ] Added a matching `if (oldVersion < N)` branch in `_upgradeTables` that does not drop user data.

Added or modified a **service / screen / widget** under `lib/`?

- [ ] At least one new test, or rationale for why none.
- [ ] All new `StreamController` / `StreamSubscription` / `Timer` instances are closed/cancelled in `dispose()` (lints `cancel_subscriptions`, `close_sinks`).
- [ ] `mounted` checked after every `await` in widget `State` before touching `context`.

**Power, IMU, or sleep state** in `hardware/firmware/`?

- [ ] Bench-validated (or explicitly noted as untested).
- [ ] No regression against [hardware/firmware/POWER_TODO.md](../hardware/firmware/POWER_TODO.md).

**MLP scope guard**:

- [ ] This PR does **not** re-introduce `walk`, `run`, `steps`, or `sleep` as a wire field, DB column, or user-visible concept. (If it does and that is intentional, link the plan that supersedes the MLP scope.)

**Tooling baseline**:

- [ ] `dart format .` clean.
- [ ] `flutter analyze --no-fatal-infos` clean.
- [ ] `flutter test` passes locally.

**Merge readiness** (last gate — check immediately before merging, not at PR open):

- [ ] Every review thread on this PR is **resolved** (replied to and marked _Resolve conversation_). No rebase/squash/merge into `main` while any thread is open. See rule 9 in [AGENTS.md](../AGENTS.md).

## Test plan

<!-- How a reviewer would verify this. Bench device steps, screenshots, or
specific test commands. "CI" alone is not a test plan. -->

## Linked work

<!-- Plan in .cursor/plans/, ADR in docs/adr/, issue, or related PR. -->
