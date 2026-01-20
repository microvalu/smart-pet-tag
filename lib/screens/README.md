# screens/ - UI Screens

Full-screen UI components.

## Screens

### `pets_list_screen.dart`
Main screen showing list of registered pets.
- Displays all pets
- Scan button for finding new tags
- Shows scan results with pet tag filtering
- Navigation to pet detail screen

### `pet_detail_screen.dart`
Pet details and management screen.
- View/edit pet information
- Upload/manage pet photo
- Trigger data sync
- Navigate to activity dashboard
- Delete pet

### `sync_screen.dart`
Data synchronization screen.
- Connection status display
- Sync progress indicator
- Real-time record count
- Error handling and retry
- Auto-close on completion

### `activity_dashboard.dart`
Activity visualization screen.
- Daily activity summary
- Pie chart for activity distribution
- Hourly bar chart breakdown
- Date selector
- Pull-to-refresh

## Pattern

Screens are StatefulWidgets that:
- Receive services via constructor
- Use setState for UI updates
- Listen to service streams
- Navigate using Navigator

**Example:**
```dart
class MyScreen extends StatefulWidget {
  final MyService service;
  const MyScreen({required this.service});
  
  @override
  State<MyScreen> createState() => _MyScreenState();
}

class _MyScreenState extends State<MyScreen> {
  @override
  Widget build(BuildContext context) {
    return Scaffold(...);
  }
}
```

## Navigation

Use MaterialPageRoute:
```dart
Navigator.push(
  context,
  MaterialPageRoute(
    builder: (context) => NextScreen(service: service),
  ),
);
```

## Adding New Screens

1. Create new file: `my_screen.dart`
2. Follow StatefulWidget pattern
3. Add navigation from appropriate screen
4. Update this README
