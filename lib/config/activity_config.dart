/// Activity data validation and processing configuration.
abstract final class ActivityConfig {
  /// Tolerance for activity percentage sum validation (5%).
  static const double validationTolerance = 0.05;

  /// Maximum activity records to process in a single sync batch.
  static const int maxRecordsPerSync = 1000;

  /// Default daily activity goal in minutes.
  static const int dailyGoalMinutes = 120;
}

/// Activity display labels for the MLP binary classifier.
///
/// The tag emits exactly two motion states — `Active` and `Rest` — plus a
/// scalar `Activity Index` (0..100). There is no walk, run, step, sleep,
/// pottering, or play surface in the user-facing app. See `docs/mlp-spec.md`.
abstract final class ActivityLabels {
  /// Low-motion wall time (binary classifier output).
  static const String rest = 'Rest';

  /// Above-threshold motion wall time.
  static const String active = 'Active';

  /// Hero scalar score, 0..100.
  static const String activityIndex = 'Activity Index';
}
