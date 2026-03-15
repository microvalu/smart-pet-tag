import 'package:flutter_test/flutter_test.dart';
import 'package:smart_pet_tag/config/app_config.dart';
import 'package:smart_pet_tag/models/activity_hour.dart';
import 'package:smart_pet_tag/services/auto_sync_service.dart';
import 'package:smart_pet_tag/services/hour_record_parser.dart';

void main() {
  group('AutoSyncEvent', () {
    test('idle event is not active', () {
      const event = AutoSyncEvent(status: AutoSyncStatus.idle);
      expect(event.isActive, isFalse);
      expect(event.petName, isNull);
      expect(event.recordsSynced, 0);
    });

    test('scanning event is active', () {
      const event = AutoSyncEvent(status: AutoSyncStatus.scanning);
      expect(event.isActive, isTrue);
    });

    test('connecting event is active', () {
      const event = AutoSyncEvent(
        status: AutoSyncStatus.connecting,
        petName: 'Buddy',
      );
      expect(event.isActive, isTrue);
      expect(event.petName, 'Buddy');
    });

    test('syncing event is active', () {
      const event = AutoSyncEvent(
        status: AutoSyncStatus.syncing,
        petName: 'Buddy',
      );
      expect(event.isActive, isTrue);
    });

    test('done event is not active and carries record count', () {
      const event = AutoSyncEvent(
        status: AutoSyncStatus.done,
        petName: 'Buddy',
        recordsSynced: 12,
      );
      expect(event.isActive, isFalse);
      expect(event.recordsSynced, 12);
    });

    test('failed event is not active and carries error', () {
      const event = AutoSyncEvent(
        status: AutoSyncStatus.failed,
        petName: 'Buddy',
        error: 'timeout',
      );
      expect(event.isActive, isFalse);
      expect(event.error, 'timeout');
    });
  });

  group('BleConfig auto-sync constants', () {
    test('scan interval is reasonable', () {
      expect(BleConfig.autoSyncScanInterval.inMinutes, greaterThanOrEqualTo(1));
      expect(BleConfig.autoSyncScanInterval.inMinutes, lessThanOrEqualTo(10));
    });

    test('cooldown is longer than scan interval', () {
      expect(
        BleConfig.autoSyncCooldown.inSeconds,
        greaterThan(BleConfig.autoSyncScanInterval.inSeconds),
      );
    });

    test('auto-sync RSSI threshold is stricter than general', () {
      expect(BleConfig.autoSyncMinRssi, greaterThan(BleConfig.minRssi));
    });

    test('ROM sync command is 0x01', () {
      expect(BleConfig.romSyncCommand, [0x01]);
    });

    test('scan duration is shorter than scan interval', () {
      expect(
        BleConfig.autoSyncScanDuration.inSeconds,
        lessThan(BleConfig.autoSyncScanInterval.inSeconds),
      );
    });
  });

  group('ActivityHour.fromHourRecord', () {
    test('maps firmware percentages to 0-1 doubles and derives rest', () {
      final rec = _makeRecord(sleepPct: 40, walkPct: 30, runPct: 20);
      final activity = ActivityHour.fromHourRecord(rec, 1);

      expect(activity.sleep, closeTo(0.4, 0.001));
      expect(activity.walk, closeTo(0.3, 0.001));
      expect(activity.run, closeTo(0.2, 0.001));
      expect(activity.rest, closeTo(0.1, 0.001));
    });

    test('clamps rest to 0 when percentages exceed 100', () {
      final rec = _makeRecord(sleepPct: 50, walkPct: 30, runPct: 25);
      final activity = ActivityHour.fromHourRecord(rec, 1);

      expect(activity.rest, 0.0);
    });

    test('populates v1 fields from HourRecordParsed', () {
      final rec = _makeRecord(
        steps: 1234,
        posChanges: 42,
        temperature: 27,
        batteryEncoded: 80,
      );
      final activity = ActivityHour.fromHourRecord(rec, 5);

      expect(activity.petId, 5);
      expect(activity.steps, 1234);
      expect(activity.posChanges, 42);
      expect(activity.temperature, 27);
      expect(activity.batteryMv, 2800);
    });

    test('computes timestamp from record date fields', () {
      final rec = _makeRecord(year: 2026, month: 3, day: 9, hour: 14);
      final activity = ActivityHour.fromHourRecord(rec, 1);

      final dt = activity.dateTime;
      expect(dt.year, 2026);
      expect(dt.month, 3);
      expect(dt.day, 9);
      expect(dt.hour, 14);
    });
  });
}

HourRecordParsed _makeRecord({
  int year = 2026,
  int month = 1,
  int day = 1,
  int hour = 12,
  int sleepPct = 50,
  int walkPct = 30,
  int runPct = 10,
  int steps = 0,
  int posChanges = 0,
  int? temperature,
  int? batteryEncoded,
}) {
  return HourRecordParsed(
    version: 1,
    year: year,
    month: month,
    day: day,
    hour: hour,
    sleepPct: sleepPct,
    walkPct: walkPct,
    runPct: runPct,
    steps: steps,
    posChanges: posChanges,
    temperature: temperature,
    batteryEncoded: batteryEncoded,
  );
}
