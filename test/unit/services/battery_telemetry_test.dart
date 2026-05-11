import 'package:flutter_test/flutter_test.dart';
import 'package:smart_pet_tag/models/activity_hour.dart';
import 'package:smart_pet_tag/services/battery_telemetry.dart';

/// Math pin-down for the battery decay telemetry.
///
/// These tests deliberately don't reach for the BatteryCurve numbers
/// directly — they assert relationships (monotonic decay → mAh consumed
/// > 0, projected life shrinks as draw grows) so a curve recalibration
/// doesn't invalidate the suite.
void main() {
  group('BatteryTelemetry.fromActivities — empty / sparse inputs', () {
    test('no samples → all null', () {
      final t = BatteryTelemetry.fromActivities(const []);
      expect(t.samples, isEmpty);
      expect(t.slopeMvPerHour, isNull);
      expect(t.averageCurrentMa, isNull);
      expect(t.projectedHoursRemaining, isNull);
      expect(t.latestMv, isNull);
    });

    test('one sample → latestMv set, derived fields null', () {
      final t = BatteryTelemetry.fromActivities([
        _activity('2026-05-10 12:00', mv: 2950),
      ]);
      expect(t.latestMv, 2950);
      expect(t.slopeMvPerHour, isNull);
      expect(t.averageCurrentMa, isNull);
      expect(t.projectedHoursRemaining, isNull);
    });

    test('rows without batteryMv are dropped', () {
      final t = BatteryTelemetry.fromActivities([
        _activity('2026-05-10 12:00', mv: null),
        _activity('2026-05-10 13:00', mv: null),
      ]);
      expect(t.samples, isEmpty);
    });
  });

  group('BatteryTelemetry.fromActivities — decay math', () {
    test('monotonic discharge → negative slope, positive current', () {
      final t = BatteryTelemetry.fromActivities([
        _activity('2026-05-10 00:00', mv: 3000),
        _activity('2026-05-10 06:00', mv: 2900),
        _activity('2026-05-10 12:00', mv: 2800),
        _activity('2026-05-10 18:00', mv: 2700),
      ]);
      expect(t.slopeMvPerHour, isNotNull);
      expect(t.slopeMvPerHour, lessThan(0));
      expect(t.averageCurrentMa, isNotNull);
      expect(t.averageCurrentMa, greaterThan(0));
      expect(t.projectedHoursRemaining, isNotNull);
      expect(t.projectedHoursRemaining, greaterThan(0));
    });

    test('input order does not matter — sort is internal', () {
      final asc = BatteryTelemetry.fromActivities([
        _activity('2026-05-10 00:00', mv: 3000),
        _activity('2026-05-10 12:00', mv: 2800),
      ]);
      final desc = BatteryTelemetry.fromActivities([
        _activity('2026-05-10 12:00', mv: 2800),
        _activity('2026-05-10 00:00', mv: 3000),
      ]);
      expect(asc.latestMv, desc.latestMv);
      expect(asc.averageCurrentMa, desc.averageCurrentMa);
    });

    test('faster discharge → larger avg current, shorter projection', () {
      final slow = BatteryTelemetry.fromActivities([
        _activity('2026-05-10 00:00', mv: 3000),
        _activity('2026-05-15 00:00', mv: 2950), // -50 mV / 120 h
      ]);
      final fast = BatteryTelemetry.fromActivities([
        _activity('2026-05-10 00:00', mv: 3000),
        _activity('2026-05-11 00:00', mv: 2900), // -100 mV / 24 h
      ]);
      expect(fast.averageCurrentMa!, greaterThan(slow.averageCurrentMa!));
      expect(
        fast.projectedHoursRemaining!,
        lessThan(slow.projectedHoursRemaining!),
      );
    });

    test('ascending samples (cell recovery pulse) ignored for slope', () {
      // First sample is the high point. The synthetic recovery point
      // at hour 6 must not lift the slope toward zero — discharge
      // continues at the same rate after it.
      final withRecovery = BatteryTelemetry.fromActivities([
        _activity('2026-05-10 00:00', mv: 3000),
        _activity('2026-05-10 03:00', mv: 2950),
        _activity('2026-05-10 06:00', mv: 2970), // pulse-recovery blip
        _activity('2026-05-10 09:00', mv: 2900),
        _activity('2026-05-10 12:00', mv: 2850),
      ]);
      final clean = BatteryTelemetry.fromActivities([
        _activity('2026-05-10 00:00', mv: 3000),
        _activity('2026-05-10 03:00', mv: 2950),
        _activity('2026-05-10 09:00', mv: 2900),
        _activity('2026-05-10 12:00', mv: 2850),
      ]);
      expect(withRecovery.slopeMvPerHour, closeTo(clean.slopeMvPerHour!, 0.5));
    });

    test('flat voltage → no inferred current', () {
      final t = BatteryTelemetry.fromActivities([
        _activity('2026-05-10 00:00', mv: 2800),
        _activity('2026-05-10 12:00', mv: 2800),
      ]);
      // Slope is exactly zero; no current that we can resolve.
      expect(t.slopeMvPerHour, 0);
      expect(t.averageCurrentMa, isNull);
      expect(t.projectedHoursRemaining, isNull);
    });

    test('empty cell projects no remaining life', () {
      final t = BatteryTelemetry.fromActivities([
        _activity('2026-05-10 00:00', mv: 2100),
        _activity('2026-05-11 00:00', mv: 2000),
      ]);
      expect(t.averageCurrentMa, isNotNull);
      expect(t.projectedHoursRemaining, isNull);
    });
  });

  group('BatteryTelemetry.targetCurrentMa', () {
    test('matches the 3-month / 900 mAh budget within rounding', () {
      // 900 mAh / (24 h × 30 d × 3 mo) = 0.4167 mA → ~417 µA.
      expect(BatteryTelemetry.targetCurrentMa, closeTo(0.4167, 0.005));
    });
  });

  group('BatteryTelemetry.fromActivities — liveSample', () {
    test('live sample becomes the latest sample when newer', () {
      final hourly = [_activity('2026-05-10 00:00', mv: 3000)];
      final live = BatterySample(DateTime.parse('2026-05-10 12:00'), 2895);
      final t = BatteryTelemetry.fromActivities(hourly, liveSample: live);

      expect(t.samples.length, 2);
      expect(t.latestMv, 2895);
    });

    test('live sample below stored value yields a measurable discharge', () {
      final hourly = [_activity('2026-05-10 00:00', mv: 3000)];
      final live = BatterySample(DateTime.parse('2026-05-10 12:00'), 2895);
      final t = BatteryTelemetry.fromActivities(hourly, liveSample: live);

      expect(t.averageCurrentMa, isNotNull);
      expect(t.averageCurrentMa, greaterThan(0));
    });

    test('null liveSample is a no-op', () {
      final hourly = [
        _activity('2026-05-10 00:00', mv: 3000),
        _activity('2026-05-10 06:00', mv: 2900),
      ];
      final withNull = BatteryTelemetry.fromActivities(hourly);
      final withExplicit = BatteryTelemetry.fromActivities(
        hourly,
        liveSample: null,
      );
      expect(withExplicit.samples.length, withNull.samples.length);
      expect(withExplicit.latestMv, withNull.latestMv);
    });
  });
}

ActivityHour _activity(String isoLocal, {required int? mv}) {
  final dt = DateTime.parse(isoLocal);
  return ActivityHour(
    petId: 1,
    timestamp: dt.millisecondsSinceEpoch ~/ 1000,
    activeSec: 0,
    restSec: 0,
    activityIndex: 0,
    batteryMv: mv,
  );
}
