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

**Key Methods:**
- `startScan()` - Scan for pet tags
- `connectToDevice()` - Connect to BLE device
- `syncActivityData()` - Stream of activity data
- `sendSyncCommand()` - Send commands to device
- `disconnect()` - Disconnect from device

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
