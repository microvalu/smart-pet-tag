import 'package:smart_pet_tag/services/hour_record_parser.dart';

class ActivityHour {
  final int? id;
  final int petId;
  final int timestamp;
  final int sleepSec;
  final int restSec;
  final int walkSec;
  final int runSec;
  final int totalSec;
  final int? steps;
  final int? temperature;
  final int? batteryMv;
  final DateTime? syncedAt;

  ActivityHour({
    required this.petId,
    required this.timestamp,
    required this.sleepSec,
    required this.restSec,
    required this.walkSec,
    required this.runSec,
    this.totalSec = 3600,
    this.id,
    this.steps,
    this.temperature,
    this.batteryMv,
    this.syncedAt,
  });

  // Derived minutes (for display)
  int get sleepMin => (sleepSec / 60).round();
  int get restMin => (restSec / 60).round();
  int get walkMin => (walkSec / 60).round();
  int get runMin => (runSec / 60).round();
  int get totalMin => (totalSec / 60).round();

  // Fractions (0.0-1.0) for proportional charts
  double get sleep => totalSec > 0 ? sleepSec / totalSec : 0;
  double get rest => totalSec > 0 ? restSec / totalSec : 0;
  double get walk => totalSec > 0 ? walkSec / totalSec : 0;
  double get run => totalSec > 0 ? runSec / totalSec : 0;

  // Date helpers
  DateTime get dateTime =>
      DateTime.fromMillisecondsSinceEpoch(timestamp * 1000);
  String get dateString => dateTime.toIso8601String().split('T')[0];
  String get timeString => '${dateTime.hour.toString().padLeft(2, '0')}:00';

  Map<String, dynamic> toMap() => {
    'id': id,
    'petId': petId,
    'timestamp': timestamp,
    'sleep': sleepSec,
    'rest': restSec,
    'walk': walkSec,
    'run': runSec,
    'totalMinutes': totalSec,
    'dataVersion': 3,
    'steps': steps,
    'temperature': temperature,
    'batteryMv': batteryMv,
    'syncedAt': syncedAt?.toIso8601String(),
  };

  factory ActivityHour.fromMap(Map<String, dynamic> map) {
    final rawSleep = (map['sleep'] as num).toDouble();
    final rawRest = (map['rest'] as num).toDouble();
    final rawWalk = (map['walk'] as num).toDouble();
    final rawRun = (map['run'] as num).toDouble();
    final rawTotal = map['totalMinutes'] as int?;
    final dv = map['dataVersion'] as int?;

    int sSec, rSec, wSec, rnSec, tSec;

    if (dv != null && dv >= 3) {
      sSec = rawSleep.round();
      rSec = rawRest.round();
      wSec = rawWalk.round();
      rnSec = rawRun.round();
      tSec = rawTotal ?? 3600;
    } else if (rawTotal != null) {
      sSec = (rawSleep * 60).round();
      rSec = (rawRest * 60).round();
      wSec = (rawWalk * 60).round();
      rnSec = (rawRun * 60).round();
      tSec = rawTotal * 60;
    } else {
      sSec = (rawSleep * 3600).round();
      rSec = (rawRest * 3600).round();
      wSec = (rawWalk * 3600).round();
      rnSec = (rawRun * 3600).round();
      tSec = 3600;
    }

    return ActivityHour(
      id: map['id'] as int?,
      petId: map['petId'] as int,
      timestamp: map['timestamp'] as int,
      sleepSec: sSec,
      restSec: rSec,
      walkSec: wSec,
      runSec: rnSec,
      totalSec: tSec,
      steps: map['steps'] as int?,
      temperature: map['temperature'] as int?,
      batteryMv: map['batteryMv'] as int?,
      syncedAt: map['syncedAt'] != null
          ? DateTime.parse(map['syncedAt'] as String)
          : null,
    );
  }

  factory ActivityHour.fromHourRecord(
    HourRecordParsed rec,
    int petId, {
    DateTime? referenceDate,
  }) {
    final total = rec.totalSec;
    final restSec = (total - rec.sleepSec - rec.walkSec - rec.runSec).clamp(
      0,
      3600,
    );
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
      sleepSec: rec.sleepSec,
      restSec: restSec,
      walkSec: rec.walkSec,
      runSec: rec.runSec,
      totalSec: total,
      steps: rec.steps,
      temperature: rec.temperature,
      batteryMv: rec.batteryMv,
      syncedAt: DateTime.now(),
    );
  }

  Map<String, dynamic> toJson() => {
    'timestamp': timestamp,
    'activities': {
      'sleep': sleepSec,
      'rest': restSec,
      'walk': walkSec,
      'run': runSec,
    },
    'totalSec': totalSec,
  };

  factory ActivityHour.fromJson(Map<String, dynamic> json, int petId) {
    final a = json['activities'] as Map<String, dynamic>;
    return ActivityHour(
      petId: petId,
      timestamp: json['timestamp'] as int,
      sleepSec: (a['sleep'] as num).round(),
      restSec: (a['rest'] as num).round(),
      walkSec: (a['walk'] as num).round(),
      runSec: (a['run'] as num).round(),
      totalSec: json['totalSec'] as int? ?? 3600,
      syncedAt: DateTime.now(),
    );
  }
}
