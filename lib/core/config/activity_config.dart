/// Activity data validation and processing configuration.
abstract final class ActivityConfig {
  /// Tolerance for activity percentage sum validation (5%).
  static const double validationTolerance = 0.05;

  /// Maximum activity records to process in a single sync batch.
  static const int maxRecordsPerSync = 1000;

  /// Default daily activity goal in minutes.
  static const int dailyGoalMinutes = 120;
}

/// Activity display labels mapping raw types to user-friendly names.
abstract final class ActivityLabels {
  /// Label for sleep + rest combined activity.
  static const String rest = 'Rest';

  /// Label for light activity (rest category from tag).
  static const String pottering = 'Pottering';

  /// Label for walk + run combined activity.
  static const String play = 'Play';
}
