/// Base class for application-specific errors.
abstract class AppError implements Exception {
  /// User-friendly error message.
  final String message;

  /// Technical error details (for debugging).
  final String? details;

  /// Creates an [AppError] with [message] and optional [details].
  AppError(this.message, [this.details]);

  @override
  String toString() => details != null ? '$message ($details)' : message;
}

/// Error thrown when BLE operations fail.
class BleError extends AppError {
  BleError(super.message, [super.details]);
}

/// Error thrown when device connection fails.
class ConnectionError extends BleError {
  ConnectionError(super.message, [super.details]);
}

/// Error thrown when data synchronization fails.
class SyncError extends AppError {
  SyncError(super.message, [super.details]);
}

/// Error thrown when storage operations fail.
class StorageError extends AppError {
  StorageError(super.message, [super.details]);
}

/// Error thrown when validation fails.
class ValidationError extends AppError {
  ValidationError(super.message, [super.details]);
}
