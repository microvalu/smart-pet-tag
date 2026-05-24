# lib/theme/ — Agent Notes

The UX token home. Every color, font size, text style, decoration, and
chart helper lives here — and is **enforced by CI**, see below.

> Read first: root [AGENTS.md](../../AGENTS.md), then
> [lib/config/AGENTS.md](../config/AGENTS.md) for the spacing / radius /
> elevation tokens that live one directory over.

## Where the tokens live

| Token surface             | File                                                   | Class                |
| ------------------------- | ------------------------------------------------------ | -------------------- |
| Colors                    | [app_theme.dart](app_theme.dart)                       | `AppColors`          |
| Font size scale (numeric) | [app_theme.dart](app_theme.dart)                       | `AppFontSizes`       |
| Text styles               | [app_theme.dart](app_theme.dart)                       | `AppTextStyles`      |
| Decorations (card, chip…) | [app_theme.dart](app_theme.dart)                       | `AppDecorations`     |
| Chart helpers             | [app_theme.dart](app_theme.dart)                       | `AppChart`           |
| Padding / radius / icon   | [../config/ui_config.dart](../config/ui_config.dart)   | `UiConfig`           |
| Standard `EdgeInsets`     | [../config/ui_config.dart](../config/ui_config.dart)   | `UiInsets`           |
| Elevation                 | [../config/ui_config.dart](../config/ui_config.dart)   | `UiElevation`        |
| Card / overlay shadow     | [../config/ui_config.dart](../config/ui_config.dart)   | `UiShadow`           |

`AppTheme.light` in [app_theme.dart](app_theme.dart) wires these into a
single Material `ThemeData` — most widgets should never need to reach
past `Theme.of(context)`.

## CI-enforced rules (every `.dart` file in the repo)

The check is
[scripts/checks/check-ux-tokens.sh](../../scripts/checks/check-ux-tokens.sh).
It scans every tracked `.dart` file — `lib/`, `test/`, anywhere — and
fails the PR on any of:

1. **Raw `Color(0x…)` / `Color.fromARGB(…)` / `Color.fromRGBO(…)`** —
   define it on `AppColors` and reference the token. The only file
   allowed to contain raw color literals is `lib/theme/app_theme.dart`.
2. **Raw numeric `fontSize: N`** — use `AppFontSizes.*`. Dynamic
   expressions (`fontSize: size * 0.4`) and named tokens
   (`fontSize: AppFontSizes.body`) are both fine; only fixed numeric
   literals are flagged.
3. **Raw numeric `BorderRadius.circular(N)`** — use `UiConfig.radius*`.
   `lib/config/ui_config.dart` is allowlisted for the definitions
   themselves.

### Escape hatch

If a literal is genuinely one-off and intentional, append a trailing
`// ux-tokens:allow` comment to the offending line and put a brief
**why** in a regular comment above it. Use sparingly — a new token is
usually the right call.

```dart
// 60% scale font size, computed from the photo ring diameter; not a
// token because the size is dynamic per call site.
fontSize: size * 0.4, // ux-tokens:allow
```

## Not (yet) enforced — soft guidance

- **`EdgeInsets.all/symmetric/fromLTRB` with raw numbers** — pick the
  closest `UiConfig.padding*` or a recipe from `UiInsets`. The check
  doesn't flag these because layouts legitimately need one-off insets,
  but reviewers will push back on a new bare literal that has a token
  one keystroke away.
- **`SizedBox(height: N)` / `SizedBox(width: N)`** — same reasoning.
- **`Duration(milliseconds: N)`** in UI files — prefer
  `UiConfig.animationFast/Normal/Slow`. Services that pick their own
  timeouts (BLE, HTTP) are outside this concern.

If a class of literal starts to drift, extend the script — see the
`RE_*` constants — and call it out in the PR.

## Common pitfalls

- Reaching for `Colors.black.withValues(…)` for a one-off shadow when
  `UiShadow.cardAlpha` / `overlayAlpha` already exists.
- Adding a new color directly to a widget "just for this screen". If
  it's worth picking once, it's worth naming once — add it to
  `AppColors`.
- Picking `fontSize: 13` because `12` looked too small and `14` too big.
  The scale is intentionally coarse so the app reads as one product. If
  you genuinely need a new step, add it to `AppFontSizes`.
- Using `BorderRadius.circular(999)` for a pill instead of
  `UiConfig.radiusPill`.

## Off-limits without explicit ask

- Removing or renaming `AppColors` semantic slots (`primary`, `success`,
  `error`, `activityRest`, `activityActive`, `activityIndex`,
  `chartLine`). Screens and tests reference these by name.
- Removing the CI check or the allowlist mechanism without a replacement
  (e.g. a `custom_lint`).
