# widgets/ - Reusable UI Components

Shared widgets used across multiple screens.

## Widgets

### `activity_charts.dart`
Chart widgets for activity visualization. All charts speak the **MLP**
vocabulary only — `active`, `rest`, and the scalar `activityIndex` (0..100).
Walk / run / steps / sleep are intentionally absent.

**Components:**
- `ActivityPieChart` - Pie chart showing active vs rest fraction
  - Two slices only (Active, Rest), colour-coded
- `HourlyBarChart` - Bar chart for hourly breakdown
  - One bar per hour, height = activityIndex (0..100)
- `ActivitySummaryCard` - Summary card with icons
  - Active minutes, Rest minutes, Activity Index
- `ActivityLegend` - Legend for the two pie slices

**Usage:**

```dart
ActivityPieChart(
  active: 0.30,
  rest:   0.70,
)
```

**Colors:**
- Active: Amber (#F59E0B)
- Rest:   Indigo (#6366F1)
- Activity Index hero: Emerald (#10B981)

See `docs/mlp-spec.md` for the canonical model.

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
