# widgets/ - Reusable UI Components

Shared widgets used across multiple screens. See [AGENTS.md](AGENTS.md)
for invariants (no services / BLE / DB from widgets).

## Activity & dashboard

### `activity_charts.dart`
Chart widgets for activity visualization. All charts speak the **MLP**
vocabulary only — `active`, `rest`, and the scalar `activityIndex` (0..100).
Walk / run / steps / sleep are intentionally absent.

**Components:**
- `ActivityPieChart` — pie chart showing active vs rest fraction
  (two slices only, colour-coded)
- `HourlyBarChart` — bar chart for hourly breakdown
  (one bar per hour, height = activityIndex)
- `ActivitySummaryCard` — summary card with icons for active / rest
  minutes and Motion Index
- `ActivityLegend` — legend for the two pie slices

**Colors:** Active amber `#F59E0B`, Rest indigo `#6366F1`, Motion Index
hero emerald `#10B981`. See [docs/mlp-spec.md](../../docs/mlp-spec.md).

### `activity_rhythm_chart.dart`
Compact 24-hour rhythm strip used by `daily_goal_card.dart`. One column
per hour, height encodes `activityIndex`.

### `daily_goal_card.dart`
Hero card on the dashboard. Shows today's Motion Index alongside the
rhythm chart and the day's progress against the configured goal.

## Sync & connection

### `persistent_sync_bar.dart`
Bottom-pinned status banner that adapts to how recently the tag was
last synced — drives the "Sync now" CTA from anywhere in the app.

### `tag_connection_sheet.dart`
Modal sheet that walks the user through scan → connect → sync. See
[AGENTS.md](AGENTS.md) for the `mounted`-after-`await` invariants this
sheet has to follow (see #83).

### `calibration_sheet.dart`
Modal that issues the `calibrateCommand` to the tag and surfaces the
on-tag step counter while the user provokes motion.

### `scan_card.dart`
Single scan result row used inside `pets_list_screen` and the connection
sheet. Wraps a `flutter_blue_plus` `ScanResult`.

## Pet / identity primitives

### `add_pet_sheet.dart`
Modal form for registering a new pet (name, type, sex, photo).

### `edit_profile_sheet.dart`
Modal form for editing an existing pet's profile fields.

### `pet_list_card.dart`
Pet card rendered in the pets list — photo ring, name, last-sync chip,
status badge.

### `pet_image_picker.dart`
Photo picker tile used by `add_pet_sheet` / `edit_profile_sheet`. Wraps
`image_picker` so the screens stay free of plugin calls.

### `pet_type_chip.dart`
Selectable chip for pet type (dog / cat) or sex (male / female).

### `profile_photo_ring.dart`
Circular pet avatar with a colored ring. Falls back to an initial when
no photo is set.

### `status_badge.dart`
Small pill used to label sync / connection / battery state.

## Date scrubber

### `date_navigator.dart`
Prev / next / today arrow row paired with the day header.

### `day_header_strip.dart`
Horizontally-scrolling day strip that owns the selected-day state for
the dashboard.

## Notifications & environment

### `app_snackbars.dart`
Standardized success / info / error snackbar factories. Use these in
screens instead of hand-rolled `SnackBar` widgets.

### `app_env_chip.dart`
Small "DEV" pill driven by `AppEnv.current` — invisible on prod builds.
Drop in `AppBar.actions` to surface which app variant is running.

## Pattern

Widgets are typically StatelessWidgets:
```dart
class MyWidget extends StatelessWidget {
  final String title;
  const MyWidget({required this.title});
  
  @override
  Widget build(BuildContext context) {
    return Container(...);
  }
}
```

## Adding New Widgets

1. Create new file: `my_widget.dart`
2. Make it reusable and configurable
3. Use const constructor when possible
4. Add to this README
