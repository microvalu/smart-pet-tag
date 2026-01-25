import 'package:smart_pet_tag/core/config/app_config.dart';

/// Hourly activity data model for a pet.
///
/// Stores activity percentages (0.0-1.0) across four categories:
/// sleep, rest, walk, and run. Values should sum to approximately 1.0.
class ActivityHour {
  /// Database primary key. Null for unsaved instances.
  final int? id;

  /// Foreign key reference to pet record.
  final int petId;

  /// Unix timestamp marking the start of this hour.
  final int timestamp;

  /// Percentage of hour spent sleeping (0.0-1.0).
  final double sleep;

  /// Percentage of hour spent resting (0.0-1.0).
  final double rest;

  /// Percentage of hour spent walking (0.0-1.0).
  final double walk;

  /// Percentage of hour spent running (0.0-1.0).
  final double run;

  /// Timestamp when this record was synced from the tag.
  final DateTime? syncedAt;

  /// Creates an [ActivityHour] instance.
  ///
  /// All percentage values and [petId], [timestamp] are required.
  ActivityHour({
    required this.petId,
    required this.timestamp,
    required this.sleep,
    required this.rest,
    required this.walk,
    required this.run,
    this.id,
    this.syncedAt,
  });

  /// Validates that percentages sum to approximately 1.0.
  ///
  /// Uses [ActivityConfig.validationTolerance] for acceptable variance.
  bool get isValid {
    final sum = sleep + rest + walk + run;
    return sum >= (1.0 - ActivityConfig.validationTolerance) &&
        sum <= (1.0 + ActivityConfig.validationTolerance);
  }

  /// Converts timestamp to [DateTime].
  DateTime get dateTime =>
      DateTime.fromMillisecondsSinceEpoch(timestamp * 1000);

  /// Returns formatted date string (YYYY-MM-DD).
  String get dateString => dateTime.toIso8601String().split('T')[0];

  /// Returns formatted time string (HH:00).
  String get timeString => '${dateTime.hour.toString().padLeft(2, '0')}:00';

  /// Serializes to database-compatible map.
  Map<String, dynamic> toMap() => {
    'id': id,
    'petId': petId,
    'timestamp': timestamp,
    'sleep': sleep,
    'rest': rest,
    'walk': walk,
    'run': run,
    'syncedAt': syncedAt?.toIso8601String(),
  };

  /// Deserializes from database map.
  factory ActivityHour.fromMap(Map<String, dynamic> map) => ActivityHour(
    id: map['id'] as int?,
    petId: map['petId'] as int,
    timestamp: map['timestamp'] as int,
    sleep: (map['sleep'] as num).toDouble(),
    rest: (map['rest'] as num).toDouble(),
    walk: (map['walk'] as num).toDouble(),
    run: (map['run'] as num).toDouble(),
    syncedAt: map['syncedAt'] != null
        ? DateTime.parse(map['syncedAt'] as String)
        : null,
  );

  /// Serializes to BLE sync JSON format.
  Map<String, dynamic> toJson() => {
    'timestamp': timestamp,
    'activities': {'sleep': sleep, 'rest': rest, 'walk': walk, 'run': run},
  };

  /// Deserializes from BLE sync JSON payload.
  ///
  /// Parameter [petId] must be provided separately as it's not in the payload.
  factory ActivityHour.fromJson(Map<String, dynamic> json, int petId) {
    final activities = json['activities'] as Map<String, dynamic>;
    return ActivityHour(
      petId: petId,
      timestamp: json['timestamp'] as int,
      sleep: (activities['sleep'] as num).toDouble(),
      rest: (activities['rest'] as num).toDouble(),
      walk: (activities['walk'] as num).toDouble(),
      run: (activities['run'] as num).toDouble(),
      syncedAt: DateTime.now(),
    );
  }

  @override
  String toString() =>
      'ActivityHour('
      'petId: $petId, '
      'timestamp: $timestamp, '
      'sleep: ${(sleep * 100).toStringAsFixed(1)}%, '
      'rest: ${(rest * 100).toStringAsFixed(1)}%, '
      'walk: ${(walk * 100).toStringAsFixed(1)}%, '
      'run: ${(run * 100).toStringAsFixed(1)}%)';
}
