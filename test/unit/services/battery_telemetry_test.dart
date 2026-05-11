import 'package:flutter_test/flutter_test.dart';
import 'package:smart_pet_tag/services/battery_telemetry.dart';

/// Math pin-down for the battery decay telemetry.
///
/// These tests deliberately don't reach for the BatteryCurve numbers
/// directly — they assert relationships (monotonic decay → mAh consumed
/// > 0, projected life shrinks as draw grows) so a curve recalibration
/// doesn't invalidate the suite.
///
/// Per #60: the input is one [BatterySample] per **sync event** (from
/// `sync_history.batteryMv`), not per hour record.
void main() {
  group('BatteryTelemetry.fromSamples — empty / sparse inputs', () {
    test('no samples → all null', () {
      final t = BatteryTelemetry.fromSamples(const []);
      expect(t.samples, isEmpty);
      expect(t.slopeMvPerHour, isNull);
      expect(t.averageCurrentMa, isNull);
      expect(t.projectedHoursRemaining, isNull);
      expect(t.latestMv, isNull);
    });

    test('one sample → latestMv set, derived fields null', () {
      final t = BatteryTelemetry.fromSamples([
        _sample('2026-05-10 12:00', 2950),
      ]);
      expect(t.latestMv, 2950);
      expect(t.slopeMvPerHour, isNull);
      expect(t.averageCurrentMa, isNull);
      expect(t.projectedHoursRemaining, isNull);
    });

    test('non-positive mV is dropped', () {
      final t = BatteryTelemetry.fromSamples([
        _sample('2026-05-10 12:00', 0),
        _sample('2026-05-10 13:00', -10),
      ]);
      expect(t.samples, isEmpty);
    });
  });

  group('BatteryTelemetry.fromSamples — decay math', () {
    test('monotonic discharge → negative slope, positive current', () {
      final t = BatteryTelemetry.fromSamples([
        _sample('2026-05-10 00:00', 3000),
        _sample('2026-05-10 06:00', 2900),
        _sample('2026-05-10 12:00', 2800),
        _sample('2026-05-10 18:00', 2700),
      ]);
      expect(t.slopeMvPerHour, isNotNull);
      expect(t.slopeMvPerHour, lessThan(0));
      expect(t.averageCurrentMa, isNotNull);
      expect(t.averageCurrentMa, greaterThan(0));
      expect(t.projectedHoursRemaining, isNotNull);
      expect(t.projectedHoursRemaining, greaterThan(0));
    });

    test('input order does not matter — sort is internal', () {
      final asc = BatteryTelemetry.fromSamples([
        _sample('2026-05-10 00:00', 3000),
        _sample('2026-05-10 12:00', 2800),
      ]);
      final desc = BatteryTelemetry.fromSamples([
        _sample('2026-05-10 12:00', 2800),
        _sample('2026-05-10 00:00', 3000),
      ]);
      expect(asc.latestMv, desc.latestMv);
      expect(asc.averageCurrentMa, desc.averageCurrentMa);
    });

    test('faster discharge → larger avg current, shorter projection', () {
      final slow = BatteryTelemetry.fromSamples([
        _sample('2026-05-10 00:00', 3000),
        _sample('2026-05-15 00:00', 2950), // -50 mV / 120 h
      ]);
      final fast = BatteryTelemetry.fromSamples([
        _sample('2026-05-10 00:00', 3000),
        _sample('2026-05-11 00:00', 2900), // -100 mV / 24 h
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
      final withRecovery = BatteryTelemetry.fromSamples([
        _sample('2026-05-10 00:00', 3000),
        _sample('2026-05-10 03:00', 2950),
        _sample('2026-05-10 06:00', 2970), // pulse-recovery blip
        _sample('2026-05-10 09:00', 2900),
        _sample('2026-05-10 12:00', 2850),
      ]);
      final clean = BatteryTelemetry.fromSamples([
        _sample('2026-05-10 00:00', 3000),
        _sample('2026-05-10 03:00', 2950),
        _sample('2026-05-10 09:00', 2900),
        _sample('2026-05-10 12:00', 2850),
      ]);
      expect(withRecovery.slopeMvPerHour, closeTo(clean.slopeMvPerHour!, 0.5));
    });

    test('flat voltage → no inferred current', () {
      final t = BatteryTelemetry.fromSamples([
        _sample('2026-05-10 00:00', 2800),
        _sample('2026-05-10 12:00', 2800),
      ]);
      // Slope is exactly zero; no current that we can resolve.
      expect(t.slopeMvPerHour, 0);
      expect(t.averageCurrentMa, isNull);
      expect(t.projectedHoursRemaining, isNull);
    });

    test('empty cell projects no remaining life', () {
      final t = BatteryTelemetry.fromSamples([
        _sample('2026-05-10 00:00', 2100),
        _sample('2026-05-11 00:00', 2000),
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
}

BatterySample _sample(String isoLocal, int mv) {
  return BatterySample(DateTime.parse(isoLocal), mv);
}
