import 'package:flutter_test/flutter_test.dart';
import 'package:smart_pet_tag/models/activity_hour.dart';
import 'package:smart_pet_tag/services/hour_record_parser.dart';
import '../../helpers/mock_data.dart';

ActivityHour _activity({
  int petId = 1,
  int? timestamp,
  int sleepSec = 1800,
  int restSec = 1080,
  int walkSec = 540,
  int runSec = 180,
  int totalSec = 3600,
  int? id,
  int? steps,
  int? temperature,
  int? batteryMv,
  DateTime? syncedAt,
}) {
  return ActivityHour(
    id: id,
    petId: petId,
    timestamp: timestamp ?? DateTime.now().millisecondsSinceEpoch ~/ 1000,
    sleepSec: sleepSec,
    restSec: restSec,
    walkSec: walkSec,
    runSec: runSec,
    totalSec: totalSec,
    steps: steps,
    temperature: temperature,
    batteryMv: batteryMv,
    syncedAt: syncedAt,
  );
}

void main() {
  group('ActivityHour Model', () {
    test('creates activity hour with required fields', () {
      final timestamp = DateTime.now().millisecondsSinceEpoch ~/ 1000;
      final activity = _activity(timestamp: timestamp);

      expect(activity.petId, 1);
      expect(activity.timestamp, timestamp);
      expect(activity.sleep, closeTo(0.5, 0.001));
      expect(activity.rest, closeTo(0.3, 0.001));
      expect(activity.walk, closeTo(0.15, 0.001));
      expect(activity.run, closeTo(0.05, 0.001));
      expect(activity.id, isNull);
      expect(activity.syncedAt, isNull);
    });

    test('fraction getters sum to 1 when components fill the hour', () {
      final activity = _activity();
      final sum = activity.sleep + activity.rest + activity.walk + activity.run;
      expect(sum, closeTo(1.0, 0.001));
    });

    test('dateTime converts timestamp correctly', () {
      final dateTime = DateTime(2024, 1, 15, 14, 30, 0);
      final timestamp = dateTime.millisecondsSinceEpoch ~/ 1000;

      final activity = _activity(timestamp: timestamp);

      final converted = activity.dateTime;
      expect(converted.year, dateTime.year);
      expect(converted.month, dateTime.month);
      expect(converted.day, dateTime.day);
      expect(converted.hour, dateTime.hour);
    });

    test('dateString returns formatted date', () {
      final dateTime = DateTime(2024, 1, 15, 14, 30, 0);
      final timestamp = dateTime.millisecondsSinceEpoch ~/ 1000;

      final activity = _activity(timestamp: timestamp);

      expect(activity.dateString, '2024-01-15');
    });

    test('timeString returns formatted time', () {
      final dateTime = DateTime(2024, 1, 15, 14, 30, 0);
      final timestamp = dateTime.millisecondsSinceEpoch ~/ 1000;

      final activity = _activity(timestamp: timestamp);

      expect(activity.timeString, '14:00');
    });

    test('timeString pads single digit hours', () {
      final dateTime = DateTime(2024, 1, 15, 5, 0, 0);
      final timestamp = dateTime.millisecondsSinceEpoch ~/ 1000;

      final activity = _activity(timestamp: timestamp);

      expect(activity.timeString, '05:00');
    });

    test('serializes to map correctly (v3 seconds)', () {
      final syncedAt = DateTime(2024, 1, 15, 12, 0, 0);
      final activity = ActivityHour(
        id: 1,
        petId: 1,
        timestamp: 1705320000,
        sleepSec: 1800,
        restSec: 1080,
        walkSec: 540,
        runSec: 180,
        syncedAt: syncedAt,
      );

      final map = activity.toMap();

      expect(map['id'], 1);
      expect(map['petId'], 1);
      expect(map['timestamp'], 1705320000);
      expect(map['sleep'], 1800);
      expect(map['rest'], 1080);
      expect(map['walk'], 540);
      expect(map['run'], 180);
      expect(map['dataVersion'], 3);
      expect(map['syncedAt'], syncedAt.toIso8601String());
    });

    test('serializes to map with null syncedAt', () {
      final activity = _activity(timestamp: 1705320000);

      final map = activity.toMap();

      expect(map['syncedAt'], isNull);
    });

    test('deserializes from map correctly (v3)', () {
      final syncedAt = DateTime(2024, 1, 15, 12, 0, 0);
      final map = {
        'id': 1,
        'petId': 1,
        'timestamp': 1705320000,
        'sleep': 1800,
        'rest': 1080,
        'walk': 540,
        'run': 180,
        'dataVersion': 3,
        'totalMinutes': 3600,
        'syncedAt': syncedAt.toIso8601String(),
      };

      final activity = ActivityHour.fromMap(map);

      expect(activity.id, 1);
      expect(activity.petId, 1);
      expect(activity.timestamp, 1705320000);
      expect(activity.sleepSec, 1800);
      expect(activity.restSec, 1080);
      expect(activity.walkSec, 540);
      expect(activity.runSec, 180);
      expect(activity.syncedAt, syncedAt);
    });

    test('deserializes legacy fractional map without dataVersion', () {
      final map = {
        'id': 1,
        'petId': 1,
        'timestamp': 1705320000,
        'sleep': 1,
        'rest': 0,
        'walk': 0,
        'run': 0,
      };

      final activity = ActivityHour.fromMap(map);

      expect(activity.sleepSec, 3600);
      expect(activity.restSec, 0);
    });

    test('serializes to JSON correctly', () {
      final activity = _activity(timestamp: 1705320000);

      final json = activity.toJson();

      expect(json['timestamp'], 1705320000);
      expect(json['activities'], isA<Map<String, dynamic>>());
      expect(json['activities']['sleep'], 1800);
      expect(json['activities']['rest'], 1080);
      expect(json['activities']['walk'], 540);
      expect(json['activities']['run'], 180);
    });

    test('deserializes from JSON correctly', () {
      final json = {
        'timestamp': 1705320000,
        'activities': {'sleep': 1800, 'rest': 1080, 'walk': 540, 'run': 180},
        'totalSec': 3600,
      };

      final activity = ActivityHour.fromJson(json, 1);

      expect(activity.petId, 1);
      expect(activity.timestamp, 1705320000);
      expect(activity.sleep, closeTo(0.5, 0.001));
      expect(activity.syncedAt, isNotNull);
    });

    test('fromJson sets syncedAt to current time', () {
      final before = DateTime.now();
      final json = {
        'timestamp': 1705320000,
        'activities': {'sleep': 1800, 'rest': 1080, 'walk': 540, 'run': 180},
        'totalSec': 3600,
      };

      final activity = ActivityHour.fromJson(json, 1);
      final after = DateTime.now();

      expect(activity.syncedAt, isNotNull);
      expect(
        activity.syncedAt!.isAfter(before.subtract(const Duration(seconds: 1))),
        isTrue,
      );
      expect(
        activity.syncedAt!.isBefore(after.add(const Duration(seconds: 1))),
        isTrue,
      );
    });

    test('toMap includes optional fields when present', () {
      final activity = ActivityHour(
        petId: 1,
        timestamp: 1705320000,
        sleepSec: 2160,
        restSec: 0,
        walkSec: 900,
        runSec: 540,
        steps: 1234,
        temperature: 25,
        batteryMv: 3000,
      );

      final map = activity.toMap();

      expect(map['steps'], 1234);
      expect(map['temperature'], 25);
      expect(map['batteryMv'], 3000);
    });

    test('toMap has null optional fields when absent', () {
      final activity = _activity(timestamp: 1705320000);

      final map = activity.toMap();

      expect(map['steps'], isNull);
      expect(map['temperature'], isNull);
      expect(map['batteryMv'], isNull);
    });

    test('fromMap round-trips optional fields', () {
      final original = ActivityHour(
        id: 1,
        petId: 1,
        timestamp: 1705320000,
        sleepSec: 2160,
        restSec: 0,
        walkSec: 900,
        runSec: 540,
        steps: 1234,
        temperature: -5,
        batteryMv: 3200,
      );

      final restored = ActivityHour.fromMap(original.toMap());

      expect(restored.steps, 1234);
      expect(restored.temperature, -5);
      expect(restored.batteryMv, 3200);
    });

    test('fromMap handles missing optional fields gracefully', () {
      final map = {
        'petId': 1,
        'timestamp': 1705320000,
        'sleep': 1800,
        'rest': 1080,
        'walk': 540,
        'run': 180,
        'dataVersion': 3,
        'totalMinutes': 3600,
      };

      final activity = ActivityHour.fromMap(map);

      expect(activity.steps, isNull);
      expect(activity.temperature, isNull);
      expect(activity.batteryMv, isNull);
    });

    test('MockData.createActivityHour uses seconds', () {
      final activity = MockData.createActivityHour(
        petId: 1,
        sleepSec: 100,
        restSec: 200,
        walkSec: 300,
        runSec: 400,
      );

      expect(activity.sleepSec, 100);
      expect(activity.totalSec, 3600);
    });
  });

  group('ActivityHour.fromHourRecord', () {
    test('maps firmware seconds to 0.0-1.0 fractions', () {
      const rec = HourRecordParsed(
        version: 3,
        year: 2026,
        month: 3,
        day: 15,
        hour: 14,
        sleepSec: 2160,
        walkSec: 900,
        runSec: 540,
        steps: 1234,
        temperature: 25,
        batteryEncoded: 100,
      );

      final activity = ActivityHour.fromHourRecord(rec, 1);

      expect(activity.petId, 1);
      expect(activity.sleep, closeTo(0.6, 0.001));
      expect(activity.walk, closeTo(0.25, 0.001));
      expect(activity.run, closeTo(0.15, 0.001));
      expect(activity.rest, closeTo(0.0, 0.001));
      expect(activity.steps, 1234);
      expect(activity.temperature, 25);
      expect(activity.batteryMv, 3000);
      expect(activity.syncedAt, isNotNull);
    });

    test('derives rest when seconds sum to less than total', () {
      const rec = HourRecordParsed(
        version: 3,
        year: 2026,
        month: 3,
        day: 15,
        hour: 14,
        sleepSec: 1800,
        walkSec: 720,
        runSec: 360,
        steps: 0,
      );

      final activity = ActivityHour.fromHourRecord(rec, 1);

      expect(activity.rest, closeTo(0.2, 0.001));
    });

    test('clamps rest to 0 when seconds exceed total', () {
      const rec = HourRecordParsed(
        version: 3,
        year: 2026,
        month: 3,
        day: 15,
        hour: 14,
        sleepSec: 2160,
        walkSec: 1080,
        runSec: 720,
        steps: 0,
      );

      final activity = ActivityHour.fromHourRecord(rec, 1);

      expect(activity.rest, 0.0);
    });

    test('computes correct timestamp from date fields', () {
      const rec = HourRecordParsed(
        version: 3,
        year: 2026,
        month: 3,
        day: 15,
        hour: 14,
        sleepSec: 1800,
        walkSec: 1080,
        runSec: 720,
        steps: 0,
      );

      final activity = ActivityHour.fromHourRecord(rec, 1);
      final dt = activity.dateTime;

      expect(dt.year, 2026);
      expect(dt.month, 3);
      expect(dt.day, 15);
      expect(dt.hour, 14);
    });

    test(
      'rejects year before 2020 — avoids fake local midnight on bad wall time',
      () {
        const rec = HourRecordParsed(
          version: 3,
          year: 0,
          month: 1,
          day: 1,
          hour: 0,
          sleepSec: 100,
          walkSec: 0,
          runSec: 0,
        );
        expect(
          () => ActivityHour.fromHourRecord(rec, 1),
          throwsA(isA<ArgumentError>()),
        );
      },
    );
  });
}
