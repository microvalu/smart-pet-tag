import 'package:smart_pet_tag/models/activity_hour.dart';
import 'package:smart_pet_tag/utils/battery_curve.dart';

/// Per-sample point used by the battery decay chart and projections.
class BatterySample {
  final DateTime time;
  final int mv;
  const BatterySample(this.time, this.mv);
}

/// Telemetry derived from a window of hourly battery samples.
///
/// The math is grounded in [BatteryCurve]: each hour's `batteryMv` is mapped to
/// remaining capacity via the same CR2477 piecewise curve, then a least-squares
/// fit over the window gives the decay rate in mAh/hour. That number IS the
/// average current draw across the window, in mA.
///
/// Caveats are deliberate, not bugs:
///
///  - The wire encoding for `batteryMv` is 10 mV/step (8-bit field above 2.0 V).
///    A draw small enough to move less than 10 mV in a window will round to a
///    zero slope here. That bounds the floor of what this can resolve.
///  - The CR2477 curve is piecewise-linear and rough; expect ±20–30 % accuracy
///    on the current estimate, which is fine for "is the elephant here?" but
///    not for validating a healthy 6-month projection.
///  - The fit ignores the rare ascending segments that show up when the cell
///    relaxes after a heavy pulse — they're filtered out before regression.
class BatteryTelemetry {
  /// Samples in chronological order (oldest first).
  final List<BatterySample> samples;

  /// Slope of millivolts vs hour-since-window-start. Negative = discharging.
  /// `null` when there are fewer than two usable samples.
  final double? slopeMvPerHour;

  /// Average current across the window in mA, derived from mAh-curve deltas.
  /// `null` when the window doesn't carry enough signal to resolve a rate.
  final double? averageCurrentMa;

  /// Estimated hours until the cell reaches [BatteryCurve.emptyMv] given
  /// the most recent measured voltage and [averageCurrentMa]. `null` when
  /// the current is unknown, non-positive, or the cell is already empty.
  final double? projectedHoursRemaining;

  /// Most recent sample's voltage. Used by the UI for the "right now" line.
  final int? latestMv;

  const BatteryTelemetry._({
    required this.samples,
    required this.slopeMvPerHour,
    required this.averageCurrentMa,
    required this.projectedHoursRemaining,
    required this.latestMv,
  });

  /// Builds telemetry from a list of [ActivityHour] rows (any order). Only
  /// rows with non-null `batteryMv` participate. Returns an empty telemetry
  /// with `null` derived fields when there's no usable signal.
  ///
  /// [liveSample], when provided, is appended to the sample list before
  /// sorting. Pass this when the BLE Battery Level read gives a fresher
  /// value than the most recent stored hour record — the chart and
  /// headline will reflect it. The discharging-only filter still drops
  /// ascending samples, so a relaxation blip won't pull the regression
  /// toward a false-zero slope.
  factory BatteryTelemetry.fromActivities(
    List<ActivityHour> activities, {
    BatterySample? liveSample,
  }) {
    final samples = <BatterySample>[];
    for (final a in activities) {
      final mv = a.batteryMv;
      if (mv == null || mv <= 0) continue;
      samples.add(BatterySample(a.dateTime, mv));
    }
    if (liveSample != null && liveSample.mv > 0) {
      samples.add(liveSample);
    }
    samples.sort((a, b) => a.time.compareTo(b.time));

    if (samples.isEmpty) {
      return const BatteryTelemetry._(
        samples: [],
        slopeMvPerHour: null,
        averageCurrentMa: null,
        projectedHoursRemaining: null,
        latestMv: null,
      );
    }

    final latestMv = samples.last.mv;

    if (samples.length < 2) {
      return BatteryTelemetry._(
        samples: samples,
        slopeMvPerHour: null,
        averageCurrentMa: null,
        projectedHoursRemaining: null,
        latestMv: latestMv,
      );
    }

    final discharging = _dischargingOnly(samples);
    final slopeMv = _linearRegressionSlope(discharging);
    final currentMa = _averageCurrentMa(discharging);
    final projected = _projectedHoursRemaining(
      latestMv: latestMv,
      currentMa: currentMa,
    );

    return BatteryTelemetry._(
      samples: samples,
      slopeMvPerHour: slopeMv,
      averageCurrentMa: currentMa,
      projectedHoursRemaining: projected,
      latestMv: latestMv,
    );
  }

  /// Drops ascending segments — when the cell relaxes after a pulse it can
  /// read a few mV higher than the previous sample. The decay-rate question
  /// is about discharge; those points dilute the slope and confuse the
  /// projection.
  static List<BatterySample> _dischargingOnly(List<BatterySample> sorted) {
    if (sorted.length < 2) return sorted;
    final out = <BatterySample>[sorted.first];
    var runningMin = sorted.first.mv;
    for (var i = 1; i < sorted.length; i++) {
      final s = sorted[i];
      if (s.mv <= runningMin) {
        out.add(s);
        runningMin = s.mv;
      }
    }
    return out;
  }

  static double? _linearRegressionSlope(List<BatterySample> sorted) {
    if (sorted.length < 2) return null;
    final t0 = sorted.first.time.millisecondsSinceEpoch / 3600000.0;
    var sumX = 0.0;
    var sumY = 0.0;
    var sumXY = 0.0;
    var sumXX = 0.0;
    final n = sorted.length;
    for (final s in sorted) {
      final x = s.time.millisecondsSinceEpoch / 3600000.0 - t0;
      final y = s.mv.toDouble();
      sumX += x;
      sumY += y;
      sumXY += x * y;
      sumXX += x * x;
    }
    final denom = (n * sumXX) - (sumX * sumX);
    if (denom == 0) return null;
    return ((n * sumXY) - (sumX * sumY)) / denom;
  }

  static double? _averageCurrentMa(List<BatterySample> sorted) {
    if (sorted.length < 2) return null;
    final first = sorted.first;
    final last = sorted.last;
    final mahStart = BatteryCurve.mahRemainingFromMillivolts(first.mv);
    final mahEnd = BatteryCurve.mahRemainingFromMillivolts(last.mv);
    if (mahStart == null || mahEnd == null) return null;
    final hours = last.time.difference(first.time).inMilliseconds / 3600000.0;
    if (hours <= 0) return null;
    final consumedMah = mahStart - mahEnd;
    if (consumedMah <= 0) return null;
    return consumedMah / hours;
  }

  static double? _projectedHoursRemaining({
    required int? latestMv,
    required double? currentMa,
  }) {
    if (latestMv == null || currentMa == null || currentMa <= 0) return null;
    final mahLeft = BatteryCurve.mahRemainingFromMillivolts(latestMv);
    if (mahLeft == null || mahLeft <= 0) return null;
    return mahLeft / currentMa;
  }

  /// Quick budget context for the UI: 3-month target as a comparable
  /// current draw. Anything below this is on-budget.
  static const double targetCurrentMa =
      BatteryCurve.fullMah / (24.0 * 30.0 * 3.0) / 1.0; // ≈ 0.42 mA
}
