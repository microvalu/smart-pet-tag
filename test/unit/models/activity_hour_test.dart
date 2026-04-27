import 'package:flutter_test/flutter_test.dart';
import 'package:smart_pet_tag/models/activity_hour.dart';
import 'package:smart_pet_tag/services/hour_record_parser.dart';
import '../../helpers/mock_data.dart';

ActivityHour _activity({
  int petId = 1,
  int? timestamp,
  int activeSec = 720,
  int restSec = 2880,
  int totalSec = 3600,
  int? activityIndex,
  int? id,
  int? temperature,
  int? batteryMv,
  DateTime? syncedAt,
}) {
  final idx =
      activityIndex ??
      (totalSec > 0
          ? ((activeSec * 100 + totalSec ~/ 2) ~/ totalSec).clamp(0, 100)
          : 0);
  return ActivityHour(
    id: id,
    petId: petId,
    timestamp: timestamp ?? DateTime.now().millisecondsSinceEpoch ~/ 1000,
    activeSec: activeSec,
    restSec: restSec,
    totalSec: totalSec,
    activityIndex: idx,
    temperature: temperature,
    batteryMv: batteryMv,
    syncedAt: syncedAt,
  );
}

void main() {
  group('ActivityHour Model (MLP)', () {
    test('creates activity hour with required fields', () {
      final timestamp = DateTime.now().millisecondsSinceEpoch ~/ 1000;
      final activity = _activity(timestamp: timestamp);

      expect(activity.petId, 1);
      expect(activity.timestamp, timestamp);
      expect(activity.activeSec, 720);
      expect(activity.restSec, 2880);
      expect(activity.totalSec, 3600);
      expect(activity.activityIndex, 20);
      expect(activity.activeFraction, closeTo(0.2, 0.001));
      expect(activity.restFraction, closeTo(0.8, 0.001));
      expect(activity.id, isNull);
      expect(activity.syncedAt, isNull);
    });

    test('fractions sum to 1 when active + rest fill the hour', () {
      final activity = _activity();
      expect(
        activity.activeFraction + activity.restFraction,
        closeTo(1.0, 0.001),
      );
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

    test('serializes to map (MLP schema)', () {
      final syncedAt = DateTime(2024, 1, 15, 12, 0, 0);
      final activity = ActivityHour(
        id: 1,
        petId: 1,
        timestamp: 1705320000,
        activeSec: 900,
        restSec: 2700,
        totalSec: 3600,
        activityIndex: 25,
        syncedAt: syncedAt,
      );

      final map = activity.toMap();

      expect(map['id'], 1);
      expect(map['petId'], 1);
      expect(map['timestamp'], 1705320000);
      expect(map['activeSec'], 900);
      expect(map['restSec'], 2700);
      expect(map['totalSec'], 3600);
      expect(map['activityIndex'], 25);
      expect(map['syncedAt'], syncedAt.toIso8601String());
    });

    test('toMap omits syncedAt when null', () {
      final activity = _activity(timestamp: 1705320000);
      expect(activity.toMap()['syncedAt'], isNull);
    });

    test('deserializes from map', () {
      final syncedAt = DateTime(2024, 1, 15, 12, 0, 0);
      final map = {
        'id': 1,
        'petId': 1,
        'timestamp': 1705320000,
        'activeSec': 900,
        'restSec': 2700,
        'totalSec': 3600,
        'activityIndex': 25,
        'syncedAt': syncedAt.toIso8601String(),
      };

      final activity = ActivityHour.fromMap(map);

      expect(activity.id, 1);
      expect(activity.petId, 1);
      expect(activity.timestamp, 1705320000);
      expect(activity.activeSec, 900);
      expect(activity.restSec, 2700);
      expect(activity.totalSec, 3600);
      expect(activity.activityIndex, 25);
      expect(activity.syncedAt, syncedAt);
    });

    test('fromMap defaults totalSec/activityIndex when missing', () {
      final map = {
        'petId': 1,
        'timestamp': 1705320000,
        'activeSec': 900,
        'restSec': 2700,
      };

      final activity = ActivityHour.fromMap(map);

      expect(activity.totalSec, 3600);
      expect(activity.activityIndex, 0);
    });

    test('serializes to JSON (MLP shape)', () {
      final activity = _activity(
        timestamp: 1705320000,
        activeSec: 900,
        restSec: 2700,
        activityIndex: 25,
      );

      final json = activity.toJson();

      expect(json['timestamp'], 1705320000);
      expect(json['activeSec'], 900);
      expect(json['restSec'], 2700);
      expect(json['totalSec'], 3600);
      expect(json['activityIndex'], 25);
    });

    test('deserializes from JSON', () {
      final json = {
        'timestamp': 1705320000,
        'activeSec': 900,
        'restSec': 2700,
        'totalSec': 3600,
        'activityIndex': 25,
      };

      final activity = ActivityHour.fromJson(json, 1);

      expect(activity.petId, 1);
      expect(activity.timestamp, 1705320000);
      expect(activity.activeSec, 900);
      expect(activity.restSec, 2700);
      expect(activity.activityIndex, 25);
      expect(activity.syncedAt, isNotNull);
    });

    test('fromJson derives restSec / activityIndex when omitted', () {
      final json = {
        'timestamp': 1705320000,
        'activeSec': 900,
        'totalSec': 3600,
      };

      final activity = ActivityHour.fromJson(json, 1);

      expect(activity.restSec, 2700);
      expect(activity.activityIndex, 25);
    });

    test('fromJson sets syncedAt to current time', () {
      final before = DateTime.now();
      final json = {
        'timestamp': 1705320000,
        'activeSec': 900,
        'restSec': 2700,
        'totalSec': 3600,
        'activityIndex': 25,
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
        activeSec: 1440,
        restSec: 2160,
        totalSec: 3600,
        activityIndex: 40,
        temperature: 25,
        batteryMv: 3000,
      );

      final map = activity.toMap();

      expect(map['temperature'], 25);
      expect(map['batteryMv'], 3000);
    });

    test('toMap has null optional fields when absent', () {
      final activity = _activity(timestamp: 1705320000);
      final map = activity.toMap();
      expect(map['temperature'], isNull);
      expect(map['batteryMv'], isNull);
    });

    test('fromMap round-trips optional fields', () {
      final original = ActivityHour(
        id: 1,
        petId: 1,
        timestamp: 1705320000,
        activeSec: 1440,
        restSec: 2160,
        totalSec: 3600,
        activityIndex: 40,
        temperature: -5,
        batteryMv: 3200,
      );

      final restored = ActivityHour.fromMap(original.toMap());

      expect(restored.temperature, -5);
      expect(restored.batteryMv, 3200);
    });

    test('MockData.createActivityHour respects seconds + computes index', () {
      final activity = MockData.createActivityHour(
        petId: 1,
        activeSec: 900,
        restSec: 2700,
      );

      expect(activity.activeSec, 900);
      expect(activity.restSec, 2700);
      expect(activity.totalSec, 3600);
      expect(activity.activityIndex, 25);
    });
  });

  group('ActivityHour.fromHourRecord', () {
    test('maps v4 record fields verbatim', () {
      const rec = HourRecordParsed(
        version: 4,
        year: 2026,
        month: 3,
        day: 15,
        hour: 14,
        activeSec: 900,
        restSec: 2700,
        totalSec: 3600,
        activityIndex: 25,
        temperature: 25,
        batteryEncoded: 100,
      );

      final activity = ActivityHour.fromHourRecord(rec, 1);

      expect(activity.petId, 1);
      expect(activity.activeSec, 900);
      expect(activity.restSec, 2700);
      expect(activity.totalSec, 3600);
      expect(activity.activityIndex, 25);
      expect(activity.activeFraction, closeTo(0.25, 0.001));
      expect(activity.restFraction, closeTo(0.75, 0.001));
      expect(activity.temperature, 25);
      expect(activity.batteryMv, 3000);
      expect(activity.syncedAt, isNotNull);
    });

    test('preserves device-computed activity index — does not recompute', () {
      // Even if active/total don't match exactly (e.g. rounding on device),
      // the model trusts the firmware's value.
      const rec = HourRecordParsed(
        version: 4,
        year: 2026,
        month: 3,
        day: 15,
        hour: 14,
        activeSec: 1799,
        restSec: 1801,
        totalSec: 3600,
        activityIndex: 50,
      );

      final activity = ActivityHour.fromHourRecord(rec, 1);
      expect(activity.activityIndex, 50);
    });

    test('computes correct timestamp from date fields', () {
      const rec = HourRecordParsed(
        version: 4,
        year: 2026,
        month: 3,
        day: 15,
        hour: 14,
        activeSec: 1800,
        restSec: 1800,
        totalSec: 3600,
        activityIndex: 50,
      );

      final activity = ActivityHour.fromHourRecord(rec, 1);
      final dt = activity.dateTime;

      expect(dt.year, 2026);
      expect(dt.month, 3);
      expect(dt.day, 15);
      expect(dt.hour, 14);
    });

    test('rejects year before 2020 — avoids fake local midnight', () {
      const rec = HourRecordParsed(
        version: 4,
        year: 0,
        month: 1,
        day: 1,
        hour: 0,
        activeSec: 100,
        restSec: 0,
        totalSec: 100,
        activityIndex: 100,
      );
      expect(
        () => ActivityHour.fromHourRecord(rec, 1),
        throwsA(isA<ArgumentError>()),
      );
    });
  });
}
