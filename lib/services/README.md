# services/ - Business Logic Services

Services handle core application functionality.

## Services

### `ble_service.dart`
Bluetooth Low Energy communication service.

**Responsibilities:**
- Device scanning (filtered for pet tags)
- Connection management
- Command sending (SYNC_START, SYNC_STOP)
- Activity data synchronization
- Stream-based reactive updates
- **7-byte timestamp to the tag** after a successful connection (and again after a sync completes when the **end marker** was received), so firmware can anchor scaled wall time and complete the post-sync ACK path — matches **`hardware/firmware/README_SKETCH.md`** (“Wall time and hour rollover”).

**Key Methods:**
- `startScan()` - Scan for pet tags
- `connectToDevice()` - Connect to BLE device
- `syncActivityData()` - Stream of activity data
- `sendSyncCommand()` - Send commands to device
- `disconnect()` - Disconnect from device
- `readSoftwareRevision()` - Read `FW_VERSION_STR` from DIS (0x2A28); used
  by the OTA flow to show the current version and verify post-flash.
- `startDfu({deviceAddress, zipPath})` - Trigger Adafruit BLEDfu via
  `nordic_dfu`; returns a `Stream<DfuProgress>` of connecting → uploading
  (percent) → completed events. See `firmware_update_screen.dart`.

**Streams:**
- `scanResultsStream` - Filtered scan results
- `activityDataStream` - Received activity data
- `connectionStateStream` - Connection state changes
- `syncProgressStream` - Sync progress updates

**Usage:**
```dart
final bleService = BleService();
await bleService.startScan();
bleService.scanResultsStream.listen((results) {
  // Handle scan results
});
```

### `firmware_channel_service.dart`
Runtime state for the OTA firmware-update channel.

**Responsibilities:**
- Persist the currently-selected channel (`prod` default).
- Track the hidden dev-toggle unlock — visible when running the dev
  flavor (`AppEnv.current.isDev`), when `--dart-define=DEV_CHANNEL=true`,
  or when the user has done the 7-tap long-press on the version label.
  Prod flavor stays clean even in debug builds.
- Backed by `SharedPreferences`.

**Const config**: [`lib/config/firmware_channel.dart`](../config/firmware_channel.dart).

### `firmware_release_service.dart`
Cloud-side firmware release fetch + verify + cache.

**Responsibilities:**
- Pick the right channel via `FirmwareChannelService`.
- Read the manifest doc (`firmware/{prod,dev}` in Firestore).
- Download the `.zip` from Firebase Storage, sha256-verify, cache by hash.
- Validate side-loaded `.zip`s for the dev path.

Does **not** flash a tag — that lives in `ble_service.dart` (PR 2/3 of #73).

### `firmware_release_source.dart`
Abstract `FirmwareReleaseSource` + `FirebaseFirmwareReleaseSource` impl.
Keeps `FirmwareReleaseService` unit-testable without `fake_cloud_firestore`
or storage mocks.

### `auth_service.dart`
Google Sign-In + Firebase Auth wrapper.

**Responsibilities:**
- `signInWithGoogle()`, `signOut()`, `currentUser`, `authStateChanges`.
- Maps `FirebaseAuthException` codes to user-facing messages.

Called out as load-bearing in the root [AGENTS.md](../../AGENTS.md) — UI
gates the cloud-sync surface on `authStateChanges`.

### `hour_record_parser.dart`
Parses the **15-byte HourRecord v4** wire frame received from the tag
during ROM sync. The decoded `HourRecordParsed` is what the rest of the
app sees — no other code touches the raw bytes.

**Wire contract (P0):** the layout is fixed in
[hardware/firmware/types.h](../../hardware/firmware/types.h); any change
must update [test/protocol/hour_record_vectors.json](../../test/protocol/hour_record_vectors.json)
in the same PR, or `protocol-contract` CI fails.

### `postmortem_log_service.dart`
Fetches and decodes the post-mortem ring-buffer log from a tag (the
firmware-side fault/crash trail). Decodes the on-tag wire format defined
in [docs/postmortem-log-design.md](../../docs/postmortem-log-design.md)
and implemented in
[hardware/firmware/postmortem.cpp](../../hardware/firmware/postmortem.cpp).
Caches the parsed `PostMortemFile` to disk so the viewer screen can
re-open it offline. Surfaces a `isVersionMismatch` flag when the on-tag
format version drifts from `BleConfig.postMortemFormatVersion`.

### `storage_service.dart`
Database operations service.

**Responsibilities:**
- Pet CRUD operations
- Activity data storage
- Sync history logging
- Statistics calculation

**Key Methods:**
- `createPet()`, `getPet()`, `updatePet()`, `deletePet()`
- `saveActivityData()`, `getActivityData()`
- `getActivitiesForDateRange()`, `getActivityStats()`
- `logSyncHistory()`, `getLastSyncTime()`

**Usage:**
```dart
final storageService = StorageService();
await storageService.initDatabase();
final pet = await storageService.createPet(newPet);
```

## Pattern

Services are typically singletons and expose streams:
```dart
class MyService {
  final _controller = StreamController<Data>.broadcast();
  Stream<Data> get dataStream => _controller.stream;
  
  Future<void> doSomething() async {
    // Implementation
    _controller.add(data);
  }
  
  void dispose() {
    _controller.close();
  }
}
```

## Adding New Services

1. Create new file: `my_service.dart`
2. Follow singleton pattern
3. Use streams for reactive updates
4. Add dispose method for cleanup
