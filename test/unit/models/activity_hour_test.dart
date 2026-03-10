import 'package:flutter_test/flutter_test.dart';
import 'package:smart_pet_tag/models/activity_hour.dart';
import 'package:smart_pet_tag/config/app_config.dart';
import 'package:smart_pet_tag/services/hour_record_parser.dart';
import '../../helpers/mock_data.dart';

void main() {
  group('ActivityHour Model', () {
    test('creates activity hour with required fields', () {
      final timestamp = DateTime.now().millisecondsSinceEpoch ~/ 1000;
      final activity = ActivityHour(
        petId: 1,
        timestamp: timestamp,
        sleep: 0.5,
        rest: 0.3,
        walk: 0.15,
        run: 0.05,
      );

      expect(activity.petId, 1);
      expect(activity.timestamp, timestamp);
      expect(activity.sleep, 0.5);
      expect(activity.rest, 0.3);
      expect(activity.walk, 0.15);
      expect(activity.run, 0.05);
      expect(activity.id, isNull);
      expect(activity.syncedAt, isNull);
    });

    test('isValid returns true when percentages sum to ~1.0', () {
      final activity = ActivityHour(
        petId: 1,
        timestamp: DateTime.now().millisecondsSinceEpoch ~/ 1000,
        sleep: 0.5,
        rest: 0.3,
        walk: 0.15,
        run: 0.05,
      );

      expect(activity.isValid, isTrue);
    });

    test('isValid returns true when sum is within tolerance', () {
      final tolerance = ActivityConfig.validationTolerance;
      final activity = ActivityHour(
        petId: 1,
        timestamp: DateTime.now().millisecondsSinceEpoch ~/ 1000,
        sleep: 0.5,
        rest: 0.3,
        walk: 0.15,
        run: 0.05 + tolerance,
      );

      expect(activity.isValid, isTrue);
    });

    test('isValid returns false when sum exceeds tolerance', () {
      final activity = ActivityHour(
        petId: 1,
        timestamp: DateTime.now().millisecondsSinceEpoch ~/ 1000,
        sleep: 0.5,
        rest: 0.3,
        walk: 0.15,
        run: 0.2, // Sum = 1.15, exceeds tolerance
      );

      expect(activity.isValid, isFalse);
    });

    test('isValid returns false when sum is below tolerance', () {
      final activity = ActivityHour(
        petId: 1,
        timestamp: DateTime.now().millisecondsSinceEpoch ~/ 1000,
        sleep: 0.3,
        rest: 0.2,
        walk: 0.1,
        run: 0.05, // Sum = 0.65, below tolerance
      );

      expect(activity.isValid, isFalse);
    });

    test('dateTime converts timestamp correctly', () {
      final dateTime = DateTime(2024, 1, 15, 14, 30, 0);
      final timestamp = dateTime.millisecondsSinceEpoch ~/ 1000;

      final activity = ActivityHour(
        petId: 1,
        timestamp: timestamp,
        sleep: 0.5,
        rest: 0.3,
        walk: 0.15,
        run: 0.05,
      );

      final converted = activity.dateTime;
      expect(converted.year, dateTime.year);
      expect(converted.month, dateTime.month);
      expect(converted.day, dateTime.day);
      expect(converted.hour, dateTime.hour);
    });

    test('dateString returns formatted date', () {
      final dateTime = DateTime(2024, 1, 15, 14, 30, 0);
      final timestamp = dateTime.millisecondsSinceEpoch ~/ 1000;

      final activity = ActivityHour(
        petId: 1,
        timestamp: timestamp,
        sleep: 0.5,
        rest: 0.3,
        walk: 0.15,
        run: 0.05,
      );

      expect(activity.dateString, '2024-01-15');
    });

    test('timeString returns formatted time', () {
      final dateTime = DateTime(2024, 1, 15, 14, 30, 0);
      final timestamp = dateTime.millisecondsSinceEpoch ~/ 1000;

      final activity = ActivityHour(
        petId: 1,
        timestamp: timestamp,
        sleep: 0.5,
        rest: 0.3,
        walk: 0.15,
        run: 0.05,
      );

      expect(activity.timeString, '14:00');
    });

    test('timeString pads single digit hours', () {
      final dateTime = DateTime(2024, 1, 15, 5, 0, 0);
      final timestamp = dateTime.millisecondsSinceEpoch ~/ 1000;

      final activity = ActivityHour(
        petId: 1,
        timestamp: timestamp,
        sleep: 0.5,
        rest: 0.3,
        walk: 0.15,
        run: 0.05,
      );

      expect(activity.timeString, '05:00');
    });

    test('serializes to map correctly', () {
      final syncedAt = DateTime(2024, 1, 15, 12, 0, 0);
      final activity = ActivityHour(
        id: 1,
        petId: 1,
        timestamp: 1705320000,
        sleep: 0.5,
        rest: 0.3,
        walk: 0.15,
        run: 0.05,
        syncedAt: syncedAt,
      );

      final map = activity.toMap();

      expect(map['id'], 1);
      expect(map['petId'], 1);
      expect(map['timestamp'], 1705320000);
      expect(map['sleep'], 0.5);
      expect(map['rest'], 0.3);
      expect(map['walk'], 0.15);
      expect(map['run'], 0.05);
      expect(map['syncedAt'], syncedAt.toIso8601String());
    });

    test('serializes to map with null syncedAt', () {
      final activity = ActivityHour(
        petId: 1,
        timestamp: 1705320000,
        sleep: 0.5,
        rest: 0.3,
        walk: 0.15,
        run: 0.05,
      );

      final map = activity.toMap();

      expect(map['syncedAt'], isNull);
    });

    test('deserializes from map correctly', () {
      final syncedAt = DateTime(2024, 1, 15, 12, 0, 0);
      final map = {
        'id': 1,
        'petId': 1,
        'timestamp': 1705320000,
        'sleep': 0.5,
        'rest': 0.3,
        'walk': 0.15,
        'run': 0.05,
        'syncedAt': syncedAt.toIso8601String(),
      };

      final activity = ActivityHour.fromMap(map);

      expect(activity.id, 1);
      expect(activity.petId, 1);
      expect(activity.timestamp, 1705320000);
      expect(activity.sleep, 0.5);
      expect(activity.rest, 0.3);
      expect(activity.walk, 0.15);
      expect(activity.run, 0.05);
      expect(activity.syncedAt, syncedAt);
    });

    test('deserializes from map with integer values', () {
      final map = {
        'id': 1,
        'petId': 1,
        'timestamp': 1705320000,
        'sleep': 1, // Integer instead of double
        'rest': 0,
        'walk': 0,
        'run': 0,
      };

      final activity = ActivityHour.fromMap(map);

      expect(activity.sleep, 1.0);
      expect(activity.rest, 0.0);
    });

    test('serializes to JSON correctly', () {
      final activity = ActivityHour(
        petId: 1,
        timestamp: 1705320000,
        sleep: 0.5,
        rest: 0.3,
        walk: 0.15,
        run: 0.05,
      );

      final json = activity.toJson();

      expect(json['timestamp'], 1705320000);
      expect(json['activities'], isA<Map<String, dynamic>>());
      expect(json['activities']['sleep'], 0.5);
      expect(json['activities']['rest'], 0.3);
      expect(json['activities']['walk'], 0.15);
      expect(json['activities']['run'], 0.05);
    });

    test('deserializes from JSON correctly', () {
      final json = {
        'timestamp': 1705320000,
        'activities': {'sleep': 0.5, 'rest': 0.3, 'walk': 0.15, 'run': 0.05},
      };

      final activity = ActivityHour.fromJson(json, 1);

      expect(activity.petId, 1);
      expect(activity.timestamp, 1705320000);
      expect(activity.sleep, 0.5);
      expect(activity.rest, 0.3);
      expect(activity.walk, 0.15);
      expect(activity.run, 0.05);
      expect(activity.syncedAt, isNotNull);
    });

    test('fromJson sets syncedAt to current time', () {
      final before = DateTime.now();
      final json = {
        'timestamp': 1705320000,
        'activities': {'sleep': 0.5, 'rest': 0.3, 'walk': 0.15, 'run': 0.05},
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

    test('toString returns formatted string', () {
      final activity = MockData.createActivityHour(
        petId: 1,
        sleep: 0.5,
        rest: 0.3,
        walk: 0.15,
        run: 0.05,
      );

      final str = activity.toString();

      expect(str, contains('ActivityHour'));
      expect(str, contains('petId: 1'));
      expect(str, contains('50.0%')); // sleep percentage
    });

    test('toMap includes v1 fields when present', () {
      final activity = ActivityHour(
        petId: 1,
        timestamp: 1705320000,
        sleep: 0.6,
        rest: 0.0,
        walk: 0.25,
        run: 0.15,
        steps: 1234,
        posChanges: 42,
        temperature: 25,
        batteryMv: 3000,
      );

      final map = activity.toMap();

      expect(map['steps'], 1234);
      expect(map['posChanges'], 42);
      expect(map['temperature'], 25);
      expect(map['batteryMv'], 3000);
    });

    test('toMap has null v1 fields when absent', () {
      final activity = ActivityHour(
        petId: 1,
        timestamp: 1705320000,
        sleep: 0.5,
        rest: 0.3,
        walk: 0.15,
        run: 0.05,
      );

      final map = activity.toMap();

      expect(map['steps'], isNull);
      expect(map['posChanges'], isNull);
      expect(map['temperature'], isNull);
      expect(map['batteryMv'], isNull);
    });

    test('fromMap round-trips v1 fields', () {
      final original = ActivityHour(
        id: 1,
        petId: 1,
        timestamp: 1705320000,
        sleep: 0.6,
        rest: 0.0,
        walk: 0.25,
        run: 0.15,
        steps: 1234,
        posChanges: 42,
        temperature: -5,
        batteryMv: 3200,
      );

      final restored = ActivityHour.fromMap(original.toMap());

      expect(restored.steps, 1234);
      expect(restored.posChanges, 42);
      expect(restored.temperature, -5);
      expect(restored.batteryMv, 3200);
    });

    test('fromMap handles missing v1 fields gracefully', () {
      final map = {
        'id': 1,
        'petId': 1,
        'timestamp': 1705320000,
        'sleep': 0.5,
        'rest': 0.3,
        'walk': 0.15,
        'run': 0.05,
      };

      final activity = ActivityHour.fromMap(map);

      expect(activity.steps, isNull);
      expect(activity.posChanges, isNull);
      expect(activity.temperature, isNull);
      expect(activity.batteryMv, isNull);
    });

    test('toString includes v1 fields when present', () {
      final activity = ActivityHour(
        petId: 1,
        timestamp: 1705320000,
        sleep: 0.6,
        rest: 0.0,
        walk: 0.25,
        run: 0.15,
        steps: 500,
        temperature: 22,
        batteryMv: 3100,
      );

      final str = activity.toString();

      expect(str, contains('steps: 500'));
      expect(str, contains('temp: 22°C'));
      expect(str, contains('bat: 3100mV'));
    });
  });

  group('ActivityHour.fromHourRecord', () {
    test('maps firmware percentages to 0.0-1.0 doubles', () {
      final rec = HourRecordParsed(
        version: 1,
        year: 2026,
        month: 3,
        day: 15,
        hour: 14,
        sleepPct: 60,
        walkPct: 25,
        runPct: 15,
        steps: 1234,
        posChanges: 42,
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
      expect(activity.posChanges, 42);
      expect(activity.temperature, 25);
      expect(activity.batteryMv, 3000);
      expect(activity.syncedAt, isNotNull);
    });

    test('derives rest when percentages sum to less than 100', () {
      final rec = HourRecordParsed(
        version: 1,
        year: 2026,
        month: 3,
        day: 15,
        hour: 14,
        sleepPct: 50,
        walkPct: 20,
        runPct: 10,
        steps: 0,
        posChanges: 0,
      );

      final activity = ActivityHour.fromHourRecord(rec, 1);

      expect(activity.rest, closeTo(0.2, 0.001));
    });

    test('clamps rest to 0 when percentages exceed 100', () {
      final rec = HourRecordParsed(
        version: 1,
        year: 2026,
        month: 3,
        day: 15,
        hour: 14,
        sleepPct: 60,
        walkPct: 30,
        runPct: 20,
        steps: 0,
        posChanges: 0,
      );

      final activity = ActivityHour.fromHourRecord(rec, 1);

      expect(activity.rest, 0.0);
    });

    test('computes correct timestamp from date fields', () {
      final rec = HourRecordParsed(
        version: 1,
        year: 2026,
        month: 3,
        day: 15,
        hour: 14,
        sleepPct: 50,
        walkPct: 30,
        runPct: 20,
        steps: 0,
        posChanges: 0,
      );

      final activity = ActivityHour.fromHourRecord(rec, 1);
      final dt = activity.dateTime;

      expect(dt.year, 2026);
      expect(dt.month, 3);
      expect(dt.day, 15);
      expect(dt.hour, 14);
    });
  });
}
