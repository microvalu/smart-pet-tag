import 'package:smart_pet_tag/services/hour_record_parser.dart';

/// One hour of pet motion in the MLP shape.
///
/// MLP keeps two motion buckets only — **active** and **rest** —
/// plus an explicit `activityIndex` (0..100) computed on the device.
/// There is no walk, run, sleep, or step count anywhere in this model.
class ActivityHour {
  final int? id;
  final int petId;

  /// Hour-aligned unix seconds.
  final int timestamp;

  final int activeSec;
  final int restSec;
  final int totalSec;

  /// 0..100. Read from the firmware record verbatim; the app never
  /// recomputes it from `activeSec/totalSec` to keep one source of truth.
  final int activityIndex;

  final int? temperature;
  final int? batteryMv;
  final DateTime? syncedAt;

  ActivityHour({
    required this.petId,
    required this.timestamp,
    required this.activeSec,
    required this.restSec,
    required this.activityIndex,
    this.totalSec = 3600,
    this.id,
    this.temperature,
    this.batteryMv,
    this.syncedAt,
  });

  int get activeMin => (activeSec / 60).round();
  int get restMin => (restSec / 60).round();
  int get totalMin => (totalSec / 60).round();

  /// 0.0..1.0 fractions for proportional charts.
  double get activeFraction => totalSec > 0 ? activeSec / totalSec : 0;
  double get restFraction => totalSec > 0 ? restSec / totalSec : 0;

  DateTime get dateTime =>
      DateTime.fromMillisecondsSinceEpoch(timestamp * 1000);
  String get dateString => dateTime.toIso8601String().split('T')[0];
  String get timeString => '${dateTime.hour.toString().padLeft(2, '0')}:00';

  Map<String, dynamic> toMap() => {
    'id': id,
    'petId': petId,
    'timestamp': timestamp,
    'activeSec': activeSec,
    'restSec': restSec,
    'totalSec': totalSec,
    'activityIndex': activityIndex,
    'temperature': temperature,
    'batteryMv': batteryMv,
    'syncedAt': syncedAt?.toIso8601String(),
  };

  factory ActivityHour.fromMap(Map<String, dynamic> map) {
    return ActivityHour(
      id: map['id'] as int?,
      petId: map['petId'] as int,
      timestamp: map['timestamp'] as int,
      activeSec: (map['activeSec'] as num).round(),
      restSec: (map['restSec'] as num).round(),
      totalSec: (map['totalSec'] as num?)?.round() ?? 3600,
      activityIndex: (map['activityIndex'] as num?)?.round() ?? 0,
      temperature: map['temperature'] as int?,
      batteryMv: map['batteryMv'] as int?,
      syncedAt: map['syncedAt'] != null
          ? DateTime.parse(map['syncedAt'] as String)
          : null,
    );
  }

  factory ActivityHour.fromHourRecord(HourRecordParsed rec, int petId) {
    if (rec.year < 2020) {
      throw ArgumentError(
        'HourRecord has no valid wall time (year ${rec.year}). '
        'Sync 7-byte time to the tag first; do not map to a fake local midnight.',
      );
    }
    final dt = DateTime(rec.year, rec.month, rec.day, rec.hour);
    return ActivityHour(
      petId: petId,
      timestamp: dt.millisecondsSinceEpoch ~/ 1000,
      activeSec: rec.activeSec,
      restSec: rec.restSec,
      totalSec: rec.totalSec,
      activityIndex: rec.activityIndex,
      temperature: rec.temperature,
      batteryMv: rec.batteryMv,
      syncedAt: DateTime.now(),
    );
  }

  Map<String, dynamic> toJson() => {
    'timestamp': timestamp,
    'activeSec': activeSec,
    'restSec': restSec,
    'totalSec': totalSec,
    'activityIndex': activityIndex,
  };

  factory ActivityHour.fromJson(Map<String, dynamic> json, int petId) {
    final active = (json['activeSec'] as num).round();
    final total = (json['totalSec'] as num?)?.round() ?? 3600;
    return ActivityHour(
      petId: petId,
      timestamp: json['timestamp'] as int,
      activeSec: active,
      restSec: (json['restSec'] as num?)?.round() ?? (total - active),
      totalSec: total,
      activityIndex:
          (json['activityIndex'] as num?)?.round() ??
          (total > 0 ? ((active * 100) / total).round().clamp(0, 100) : 0),
      syncedAt: DateTime.now(),
    );
  }
}
