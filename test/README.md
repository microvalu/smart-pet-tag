# test/ - Tests

Test files and utilities.

## Structure

### `helpers/mock_data.dart`

Factory functions for creating test data.

- `MockData.createPet()` - Creates mock Pet
- `MockData.createActivityHour()` - Creates mock ActivityHour
- `MockData.createDailyActivities()` - Creates day of activities

### `unit/` - Unit Tests

Tests for models, services, utilities.

- `models/` - Model tests
  - `pet_model_test.dart` - Pet model serialization, deserialization, copyWith
  - `activity_hour_test.dart` - ActivityHour validation, date/time helpers, serialization
  - `sync_progress_test.dart` - SyncProgress state management, progress calculation
- `services/` - Service tests
  - `storage_service_test.dart` - CRUD operations, activity data, sync history
  - **Note**: Requires `sqflite_common_ffi` package for database testing
- `database/` - Database tests
  - `database_helper_test.dart` - Schema validation, constraints, indexes
  - **Note**: Requires `sqflite_common_ffi` package for database testing

### `widget/` - Widget Tests

Tests for screens and widgets.

- `screens/` - Screen tests (to be implemented)

## Running Tests

```bash
# Run all tests
flutter test

# Run with coverage
flutter test --coverage

# Run specific test
flutter test test/unit/models/pet_model_test.dart

# Run only model tests (no database dependency)
flutter test test/unit/models/
```

## Database Testing

Database tests (`storage_service_test.dart` and `database_helper_test.dart`) require the `sqflite_common_ffi` package to run in tests.

To enable database tests, add to `pubspec.yaml`:
```yaml
dev_dependencies:
  sqflite_common_ffi: ^2.3.0
```

Without this package, database tests will fail. Model tests can run independently.

## Writing Tests

### Unit Test Example

```dart
import 'package:flutter_test/flutter_test.dart';
import 'package:smart_pet_tag/models/pet_model.dart';
import 'package:smart_pet_tag/test/helpers/mock_data.dart';

void main() {
  group('Pet Model', () {
    test('creates pet from map', () {
      final pet = MockData.createPet();
      expect(pet.petName, 'Test Pet');
    });
  });
}
```

## Test Coverage Goal

Target: **70%+ coverage**

View coverage:

```bash
flutter test --coverage
genhtml coverage/lcov.info -o coverage/html
open coverage/html/index.html
```
