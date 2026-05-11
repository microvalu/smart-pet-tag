import 'package:flutter_test/flutter_test.dart';
import 'package:smart_pet_tag/utils/battery_curve.dart';

/// Pin-down tests for the CR2477 mV → % piecewise curve (issue #45).
/// The firmware mapping in `hardware/firmware/ble_handler.cpp` (the
/// `on_connect` battery percentage write to `blebas`) MUST agree with
/// these knee points; bumping any value here is a coordinated change.
void main() {
  group('BatteryCurve.percentFromMillivolts — knee points', () {
    test('null in → null out', () {
      expect(BatteryCurve.percentFromMillivolts(null), isNull);
    });

    test('3000 mV (full) → 100%', () {
      expect(BatteryCurve.percentFromMillivolts(3000), 100);
    });

    test('above 3000 mV clamps to 100%', () {
      expect(BatteryCurve.percentFromMillivolts(3300), 100);
      expect(BatteryCurve.percentFromMillivolts(5000), 100);
    });

    test('2700 mV → 80%', () {
      expect(BatteryCurve.percentFromMillivolts(2700), 80);
    });

    test('2500 mV → 50%', () {
      expect(BatteryCurve.percentFromMillivolts(2500), 50);
    });

    test('2200 mV → 20%', () {
      expect(BatteryCurve.percentFromMillivolts(2200), 20);
    });

    test('2000 mV (empty) → 0%', () {
      expect(BatteryCurve.percentFromMillivolts(2000), 0);
    });

    test('below 2000 mV clamps to 0%', () {
      expect(BatteryCurve.percentFromMillivolts(1900), 0);
      expect(BatteryCurve.percentFromMillivolts(0), 0);
    });
  });

  group('BatteryCurve.percentFromMillivolts — interpolation between knees', () {
    test('2850 mV is midway between 80% and 100% knees → 90%', () {
      // (2850-2700)/(3000-2700) = 150/300 = 0.5
      // 80 + 0.5 * (100-80) = 90
      expect(BatteryCurve.percentFromMillivolts(2850), 90);
    });

    test('2600 mV is midway between 50% and 80% knees → 65%', () {
      // (2600-2500)/(2700-2500) = 100/200 = 0.5
      // 50 + 0.5 * (80-50) = 65
      expect(BatteryCurve.percentFromMillivolts(2600), 65);
    });

    test('2350 mV is midway between 20% and 50% knees → 35%', () {
      // (2350-2200)/(2500-2200) = 150/300 = 0.5
      // 20 + 0.5 * (50-20) = 35
      expect(BatteryCurve.percentFromMillivolts(2350), 35);
    });

    test('2100 mV is midway between 0% and 20% knees → 10%', () {
      // (2100-2000)/(2200-2000) = 100/200 = 0.5
      // 0 + 0.5 * (20-0) = 10
      expect(BatteryCurve.percentFromMillivolts(2100), 10);
    });
  });

  group('BatteryCurve.percentFromMillivolts — monotonicity', () {
    test('result never decreases as voltage increases (full sweep)', () {
      int? lastPct;
      for (var mv = 1800; mv <= 3200; mv += 50) {
        final pct = BatteryCurve.percentFromMillivolts(mv)!;
        expect(pct, greaterThanOrEqualTo(0));
        expect(pct, lessThanOrEqualTo(100));
        if (lastPct != null) {
          expect(
            pct,
            greaterThanOrEqualTo(lastPct),
            reason: 'curve regressed at mv=$mv (was $lastPct%, now $pct%)',
          );
        }
        lastPct = pct;
      }
    });
  });

  group('BatteryCurve constants — wire-format contract', () {
    // These are referenced from the firmware mapping; bumping either is
    // a coordinated change with hardware/firmware/ble_handler.cpp.
    test('fullMv is 3000', () {
      expect(BatteryCurve.fullMv, 3000);
    });

    test('emptyMv is 2000', () {
      expect(BatteryCurve.emptyMv, 2000);
    });
  });

  group('BatteryCurve.mahRemainingFromMillivolts', () {
    test('null in → null out', () {
      expect(BatteryCurve.mahRemainingFromMillivolts(null), isNull);
    });

    test('full → fullMah', () {
      expect(
        BatteryCurve.mahRemainingFromMillivolts(BatteryCurve.fullMv),
        BatteryCurve.fullMah.toDouble(),
      );
    });

    test('empty → 0 mAh', () {
      expect(BatteryCurve.mahRemainingFromMillivolts(BatteryCurve.emptyMv), 0);
    });

    test('matches percent curve scaled by fullMah at every knee', () {
      for (final mv in [3000, 2700, 2500, 2200, 2000]) {
        final pct = BatteryCurve.percentFromMillivolts(mv)!;
        final mah = BatteryCurve.mahRemainingFromMillivolts(mv)!;
        expect(mah, BatteryCurve.fullMah * (pct / 100.0));
      }
    });

    test('monotonic across the usable range', () {
      double? last;
      for (var mv = 2000; mv <= 3000; mv += 50) {
        final mah = BatteryCurve.mahRemainingFromMillivolts(mv)!;
        if (last != null) {
          expect(mah, greaterThanOrEqualTo(last));
        }
        last = mah;
      }
    });
  });

  group('BatteryCurve.millivoltsFromPercent (inverse)', () {
    test('null in → null out', () {
      expect(BatteryCurve.millivoltsFromPercent(null), isNull);
    });

    test('exact knee percents return the exact knee millivolts', () {
      expect(BatteryCurve.millivoltsFromPercent(100), 3000);
      expect(BatteryCurve.millivoltsFromPercent(80), 2700);
      expect(BatteryCurve.millivoltsFromPercent(50), 2500);
      expect(BatteryCurve.millivoltsFromPercent(20), 2200);
      expect(BatteryCurve.millivoltsFromPercent(0), 2000);
    });

    test('above 100% clamps to fullMv', () {
      expect(BatteryCurve.millivoltsFromPercent(150), 3000);
    });

    test('between 80% and 100% knees: linear interp', () {
      // 90% is midway → midpoint mV between 2700 and 3000 = 2850.
      expect(BatteryCurve.millivoltsFromPercent(90), 2850);
      // 93% is 13/20 of the way → 2700 + 0.65*300 = 2895.
      expect(BatteryCurve.millivoltsFromPercent(93), 2895);
    });

    test('between 50% and 80% knees', () {
      // 65% → midpoint between 2500 and 2700 = 2600.
      expect(BatteryCurve.millivoltsFromPercent(65), 2600);
    });

    test('round-trip via the forward curve agrees at every knee', () {
      for (final knee in [
        (3000, 100),
        (2700, 80),
        (2500, 50),
        (2200, 20),
        (2000, 0),
      ]) {
        final mv = BatteryCurve.millivoltsFromPercent(knee.$2)!;
        expect(BatteryCurve.percentFromMillivolts(mv), knee.$2);
      }
    });

    test('monotonic across the usable range', () {
      int? last;
      for (var pct = 0; pct <= 100; pct += 5) {
        final mv = BatteryCurve.millivoltsFromPercent(pct)!;
        if (last != null) {
          expect(mv, greaterThanOrEqualTo(last));
        }
        last = mv;
      }
    });
  });
}
