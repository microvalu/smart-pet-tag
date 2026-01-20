# widgets/ - Reusable UI Components

Shared widgets used across multiple screens.

## Widgets

### `activity_charts.dart`
Chart widgets for activity visualization.

**Components:**
- `ActivityPieChart` - Pie chart showing activity distribution
  - Shows sleep, rest, walk, run percentages
  - Color-coded sections
- `HourlyBarChart` - Bar chart for hourly breakdown
  - Stacked bars per hour
  - Shows all activity types
- `ActivitySummaryCard` - Summary card with icons
  - Displays daily averages
  - Icon-based visualization
- `ActivityLegend` - Legend for chart colors

**Usage:**
```dart
ActivityPieChart(
  sleep: 0.5,
  rest: 0.3,
  walk: 0.15,
  run: 0.05,
)
```

**Colors:**
- Sleep: Blue (#3B82F6)
- Rest: Green (#10B981)
- Walk: Orange (#F59E0B)
- Run: Red (#EF4444)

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
