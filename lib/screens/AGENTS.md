# lib/screens/ — Agent Notes

Top-level UI surfaces. Most user-visible bugs land here, even when the
root cause is upstream.

> Read first: root [AGENTS.md](../../AGENTS.md), then [README.md](README.md).

## Local invariants

- **`mounted` checks after every `await` in `State`** that subsequently
  calls `setState`, `Navigator.of(context)`, `ScaffoldMessenger.of(context)`,
  or accesses `context`. The user can pop the screen between awaits.
- **No business logic in `build()`**. If you compute it, you'll rebuild it
  on every frame. Cache via `late final` fields, `initState`, or services.
- **Streams subscribed in `initState` cancel in `dispose`.** Same for
  `Timer`s. The lints `cancel_subscriptions` and `close_sinks` are on.
- **No direct DB access.** Go through `StorageService`. No direct BLE
  calls — go through `BleService` or `AutoSyncService`.
- **Navigation argument types are stable.** Routes that take a `Pet`,
  `int petId`, etc. should keep that signature unless the call sites
  are migrated together.
- **No locale-hardcoded strings.** Use `intl` formatters where dates and
  numbers are user-visible.

## Common pitfalls

- `setState` after `await` without `if (!mounted) return` → `setState
  called after dispose` runtime error.
- Subscribing to a service stream in `build()` instead of `initState` →
  duplicate subscriptions, missed events, and resource leaks.
- Using `Navigator.of(context).pop(value)` after `await` without checking
  `mounted` → noisy logs and lost state.
- Forgetting to dispose `TextEditingController`, `AnimationController`,
  `ScrollController`.
- Heavy work in `build()` (parsing, DB queries) — push it to `initState`
  with a `Future` cached on the `State`.
- Calling `setState` from async callbacks after the user already navigated
  away.

## Tests that gate changes here

- `test/widget/screens/` — widget tests. Add one when adding a screen.
- The CI coverage gate (≥50%) covers screens too; large new screens with
  no tests can drag the line ratio under threshold.

## Off-limits without explicit ask

- Adding a new top-level navigation entry that bypasses
  `AutoSyncService` or `BleService` lifecycle (e.g. doing your own
  `flutter_blue_plus` calls in a screen).
- Re-introducing walk/run/sleep/steps as user-visible concepts —
  see [docs/mlp-spec.md](../../docs/mlp-spec.md).
