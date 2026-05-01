# lib/widgets/ — Agent Notes

Reusable presentational widgets. Stateless by default; stateful only when
the widget owns local interaction state (controllers, animations).

> Read first: root [AGENTS.md](../../AGENTS.md), then [README.md](README.md).

## Local invariants

- **No services, no DB, no BLE.** Widgets are pure UI. Receive data via
  constructor parameters, emit via callbacks (`VoidCallback`,
  `ValueChanged<T>`).
- **`const` constructors wherever possible.** The lints
  `prefer_const_constructors`, `prefer_const_constructors_in_immutables`,
  and `prefer_const_declarations` are on.
- **Stateful widgets dispose their controllers.** Every
  `TextEditingController`, `AnimationController`, `ScrollController`,
  `FocusNode` created in `initState` (or as a field) must be disposed in
  `dispose`.
- **Don't subscribe to global streams here.** A widget that calls
  `BleService.activityDataStream.listen(...)` is in the wrong layer; do it
  in a screen and pass data down.
- **Locale-aware formatting** — use `intl` for dates, durations, and
  numbers shown to users.

## Common pitfalls

- A `StatefulWidget` that holds a controller as a non-`final` field and
  reassigns it on `didUpdateWidget` without disposing the old one.
- `setState` from a callback after the widget was unmounted.
- Hardcoded colors / spacings / fonts — use the theme in `lib/theme/`.
- Returning early from `build` based on async state without a
  `FutureBuilder`/`StreamBuilder` — leads to flicker.
- Wrapping in unnecessary `Container`s (lint `avoid_unnecessary_containers`
  is on).

## Tests that gate changes here

- `test/widget/` — golden / structural widget tests when present.
- Coverage gate (≥50%) at the workflow level.

## Off-limits without explicit ask

- Reaching into singletons (`BleService`, `StorageService`) from a widget.
- Reading `pet.tagId` directly to drive BLE actions — that's screen-level.
