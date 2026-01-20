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

- `models/` - Model tests (to be implemented)
- `services/` - Service tests (to be implemented)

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
```

## Writing Tests

### Unit Test Example

```dart
import 'package:flutter_test/flutter_test.dart';
import 'package:smart-pet-tag/models/pet_model.dart';
import 'package:smart-pet-tag/test/helpers/mock_data.dart';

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
