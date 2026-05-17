# screens/ - UI Screens

Full-screen UI components.

## Screens

### `login_screen.dart`
Google Sign-In entry point. Shown until `AuthService.authStateChanges`
emits a non-null user; the root navigator then swaps to
`pets_list_screen.dart`.
- Google button → `AuthService.signInWithGoogle()`
- Inline error surface (cancelled / network / disallowed)
- Tagline + app branding from `AppInfo`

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

### `login_screen.dart`
Google Sign-In + Firebase Auth entry point. Drives `AuthService.signInWithGoogle()`
and routes signed-in users to `pets_list_screen.dart`.

### `firmware_update_screen.dart`
OTA firmware update flow (per #73). State machine:
idle → fetching manifest → update available → downloading → flashing (DFU) →
verifying → done. Reads channel state from `FirmwareChannelService`; pulls
manifest + image via `FirmwareReleaseService`; flashes via
`BleService.startDfu()` over the standard Nordic Secure DFU service that
Adafruit's `BLEDfu` exposes on the tag. Dev channel adds a "Pick local .zip"
side-load button so firmware iteration doesn't require a Firebase round-trip.

### `postmortem_viewer_screen.dart`
Read-only viewer for a parsed `postmortem.log` pulled from the tag via
`BleService.readPostMortem()`. Used for #26 forensics.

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
