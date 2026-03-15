import 'package:smart_pet_tag/config/app_config.dart';
import 'package:smart_pet_tag/services/hour_record_parser.dart';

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

  /// Step count for this hour (v1 HourRecord only).
  final int? steps;

  /// Position changes during this hour (v1 HourRecord only).
  final int? posChanges;

  /// Die temperature in °C (v1 HourRecord only).
  final int? temperature;

  /// Battery voltage in millivolts (v1 HourRecord only).
  final int? batteryMv;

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
    this.steps,
    this.posChanges,
    this.temperature,
    this.batteryMv,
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
    'steps': steps,
    'posChanges': posChanges,
    'temperature': temperature,
    'batteryMv': batteryMv,
    'syncedAt': syncedAt?.toIso8601String(),
  };

  static (double sleep, double rest, double walk, double run)
      _parseActivityPercentages(Map<String, dynamic> map) {
    return (
      (map['sleep'] as num).toDouble(),
      (map['rest'] as num).toDouble(),
      (map['walk'] as num).toDouble(),
      (map['run'] as num).toDouble(),
    );
  }

  /// Deserializes from database map.
  factory ActivityHour.fromMap(Map<String, dynamic> map) {
    final pct = _parseActivityPercentages(map);
    return ActivityHour(
      id: map['id'] as int?,
      petId: map['petId'] as int,
      timestamp: map['timestamp'] as int,
      sleep: pct.$1,
      rest: pct.$2,
      walk: pct.$3,
      run: pct.$4,
      steps: map['steps'] as int?,
      posChanges: map['posChanges'] as int?,
      temperature: map['temperature'] as int?,
      batteryMv: map['batteryMv'] as int?,
      syncedAt: map['syncedAt'] != null
          ? DateTime.parse(map['syncedAt'] as String)
          : null,
    );
  }

  /// Creates an [ActivityHour] from a parsed firmware [HourRecordParsed].
  ///
  /// Maps firmware integer percentages (0-100) to 0.0-1.0 doubles.
  /// The firmware has no "rest" category, so rest is derived as
  /// `1.0 - sleep - walk - run` (clamped to 0).
  ///
  /// If the tag's RTC was wrong (year < 2020), uses [referenceDate] for the
  /// date and keeps the record's hour so data appears under the correct day.
  factory ActivityHour.fromHourRecord(
    HourRecordParsed rec,
    int petId, {
    DateTime? referenceDate,
  }) {
    final s = rec.sleepPct / 100.0;
    final w = rec.walkPct / 100.0;
    final r = rec.runPct / 100.0;
    final rest = (1.0 - s - w - r).clamp(0.0, 1.0);

    final DateTime dt;
    if (rec.year < 2020) {
      final ref = referenceDate ?? DateTime.now();
      dt = DateTime(ref.year, ref.month, ref.day, rec.hour);
    } else {
      dt = DateTime(rec.year, rec.month, rec.day, rec.hour);
    }
    return ActivityHour(
      petId: petId,
      timestamp: dt.millisecondsSinceEpoch ~/ 1000,
      sleep: s,
      rest: rest,
      walk: w,
      run: r,
      steps: rec.steps,
      posChanges: rec.posChanges,
      temperature: rec.temperature,
      batteryMv: rec.batteryMv,
      syncedAt: DateTime.now(),
    );
  }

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
    final pct = _parseActivityPercentages(activities);
    return ActivityHour(
      petId: petId,
      timestamp: json['timestamp'] as int,
      sleep: pct.$1,
      rest: pct.$2,
      walk: pct.$3,
      run: pct.$4,
      syncedAt: DateTime.now(),
    );
  }

  @override
  String toString() {
    final buf = StringBuffer('ActivityHour(')
      ..write('petId: $petId, ')
      ..write('timestamp: $timestamp, ')
      ..write('sleep: ${(sleep * 100).toStringAsFixed(1)}%, ')
      ..write('rest: ${(rest * 100).toStringAsFixed(1)}%, ')
      ..write('walk: ${(walk * 100).toStringAsFixed(1)}%, ')
      ..write('run: ${(run * 100).toStringAsFixed(1)}%');
    if (steps != null) buf.write(', steps: $steps');
    if (temperature != null) buf.write(', temp: $temperature°C');
    if (batteryMv != null) buf.write(', bat: ${batteryMv}mV');
    buf.write(')');
    return buf.toString();
  }
}
