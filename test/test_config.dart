/// Test configuration and setup utilities.
///
/// This file can be imported in test files that need shared test configuration.
library;

/// Initializes test environment for database tests.
///
/// Call this in setUpAll() for tests that use SQLite.
void initDatabaseTests() {
  // This is handled in individual test files using sqflite_common_ffi
  // Kept here for potential future shared configuration
}
