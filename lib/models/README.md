# models/ - Data Models

Data structures representing app entities.

## Models

### `pet_model.dart`
Pet entity with tag information.
- Fields: `id`, `tagId`, `petName`, `tagName`, `imagePath`, `createdAt`, `updatedAt`
- Methods: `toMap()`, `fromMap()`, `toJson()`, `fromJson()`, `copyWith()`

### `activity_hour.dart`
Hourly activity data for a pet.
- Fields: `id`, `petId`, `timestamp`, `sleep`, `rest`, `walk`, `run`, `syncedAt`
- Validation: `isValid` getter checks percentages sum to ~1.0
- Helpers: `dateTime`, `dateString`, `timeString`

### `sync_progress.dart`
Sync operation state tracking.
- Status enum: `idle`, `connecting`, `syncing`, `completed`, `error`, `cancelled`
- Progress tracking: `recordsSynced`, `totalRecords`, `progressPercent`
- Factory constructors for each state

## Pattern

All models follow this pattern:
```dart
class MyModel {
  // Fields
  final int id;
  final String name;
  
  // Constructors
  MyModel({required this.id, required this.name});
  
  // Serialization
  Map<String, dynamic> toMap() => {...};
  factory MyModel.fromMap(Map<String, dynamic> map) => ...;
  
  // JSON (for API/BLE)
  Map<String, dynamic> toJson() => {...};
  factory MyModel.fromJson(Map<String, dynamic> json) => ...;
  
  // Immutability
  MyModel copyWith({...}) => ...;
}
```

## Adding New Models

1. Create new file: `my_model.dart`
2. Follow the pattern above
3. Add to this README
