# core/ - Core Utilities

Shared utilities used across the entire app.

## Structure

### `constants/app_constants.dart`

Centralized app constants:

- BLE UUIDs and commands
- Timeouts and limits
- UI constants
- Database configuration

**Usage:**

```dart
import 'package:smart-pet-tag/core/constants/app_constants.dart';

final uuid = AppConstants.serviceUuid;
final timeout = AppConstants.bleConnectionTimeout;
```

### `errors/app_error.dart`

Custom error classes for typed error handling:

- `AppError` - Base error class
- `BleError` - BLE operation errors
- `ConnectionError` - Connection failures
- `SyncError` - Sync operation errors
- `StorageError` - Database errors
- `ValidationError` - Data validation errors

**Usage:**

```dart
import 'package:smart-pet-tag/core/errors/app_error.dart';

throw BleError('Failed to connect', details);
```

## Adding New Constants

Add to `constants/app_constants.dart`:

```dart
static const String myConstant = 'value';
```

## Adding New Error Types

Extend `AppError` in `errors/app_error.dart`:

```dart
class MyError extends AppError {
  MyError(super.message, [super.details]);
}
```
