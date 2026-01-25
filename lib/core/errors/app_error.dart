/// Base class for application-specific exceptions.
///
/// Provides a user-friendly message and optional technical details
/// for debugging purposes.
abstract class AppError implements Exception {
  /// User-friendly error description.
  final String message;

  /// Technical details for debugging.
  final String? details;

  /// Creates an application error.
  AppError(this.message, [this.details]);

  @override
  String toString() => details != null ? '$message ($details)' : message;
}

/// Error during BLE operations.
class BleError extends AppError {
  BleError(super.message, [super.details]);
}

/// Error during device connection.
class ConnectionError extends BleError {
  ConnectionError(super.message, [super.details]);
}

/// Error during data synchronization.
class SyncError extends AppError {
  SyncError(super.message, [super.details]);
}

/// Error during storage operations.
class StorageError extends AppError {
  StorageError(super.message, [super.details]);
}

/// Error during data validation.
class ValidationError extends AppError {
  ValidationError(super.message, [super.details]);
}
