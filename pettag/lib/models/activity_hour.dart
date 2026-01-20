/// Model representing hourly activity data for a pet.
///
/// Stores activity percentages (0.0-1.0) for four categories: sleep, rest,
/// walk, and run. Percentages should sum to approximately 1.0.
class ActivityHour {
  /// Primary key from database. Null if not yet saved.
  final int? id;

  /// Foreign key to the pets table.
  final int petId;

  /// Unix timestamp representing the start of the hour.
  final int timestamp;

  /// Percentage of time spent sleeping (0.0 - 1.0).
  final double sleep;

  /// Percentage of time spent resting (0.0 - 1.0).
  final double rest;

  /// Percentage of time spent walking (0.0 - 1.0).
  final double walk;

  /// Percentage of time spent running (0.0 - 1.0).
  final double run;

  /// Timestamp when this record was synced from the tag.
  final DateTime? syncedAt;

  /// Creates an [ActivityHour] instance.
  ///
  /// [petId], [timestamp], and all activity percentages are required.
  ActivityHour({
    this.id,
    required this.petId,
    required this.timestamp,
    required this.sleep,
    required this.rest,
    required this.walk,
    required this.run,
    this.syncedAt,
  });

  /// Validates that activity percentages sum to approximately 1.0.
  ///
  /// Allows 5% tolerance for floating point errors.
  bool get isValid {
    final sum = sleep + rest + walk + run;
    return sum >= 0.95 && sum <= 1.05;
  }

  /// Converts activity to Map for database storage.
  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'petId': petId,
      'timestamp': timestamp,
      'sleep': sleep,
      'rest': rest,
      'walk': walk,
      'run': run,
      'syncedAt': syncedAt?.toIso8601String(),
    };
  }

  /// Creates [ActivityHour] from database Map.
  factory ActivityHour.fromMap(Map<String, dynamic> map) {
    return ActivityHour(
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
  }

  /// Converts activity to JSON (for BLE sync format).
  Map<String, dynamic> toJson() {
    return {
      'timestamp': timestamp,
      'activities': {
        'sleep': sleep,
        'rest': rest,
        'walk': walk,
        'run': run,
      },
    };
  }

  /// Creates [ActivityHour] from JSON (from BLE sync).
  ///
  /// [petId] must be provided separately as it's not in the JSON payload.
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

  /// Gets [DateTime] from unix timestamp.
  DateTime get dateTime {
    return DateTime.fromMillisecondsSinceEpoch(timestamp * 1000);
  }

  /// Gets formatted date string (YYYY-MM-DD).
  String get dateString {
    return dateTime.toIso8601String().split('T')[0];
  }

  /// Gets formatted time string (HH:00).
  String get timeString {
    final hour = dateTime.hour;
    return '${hour.toString().padLeft(2, '0')}:00';
  }

  @override
  String toString() {
    return 'ActivityHour(id: $id, petId: $petId, timestamp: $timestamp, sleep: ${(sleep * 100).toStringAsFixed(1)}%, rest: ${(rest * 100).toStringAsFixed(1)}%, walk: ${(walk * 100).toStringAsFixed(1)}%, run: ${(run * 100).toStringAsFixed(1)}%)';
  }
}
