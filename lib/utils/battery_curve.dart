/// Maps a measured cell voltage (millivolts) to a 0-100 percentage using a
/// piecewise approximation of the CR2477 discharge curve.
///
/// Background — issue #45: the original mapping was linear from 1600 mV
/// (BOR threshold) to 2000 mV (100%), which clamped any voltage above
/// 2.0 V to full. A fresh CR2477 sits at ~3.0 V and stays above ~2.7 V
/// for the bulk of its usable life, so the displayed percentage was
/// stuck at 100% until the cell was almost dead.
///
/// The piecewise knees below match the datasheet's flat-then-knee
/// discharge profile better than a single linear fit:
///
/// ```
/// 100% ┤────╮
///      │    │
///   80%┤    ╰──╮
///      │       │
///   50%┤        ╰────╮
///      │              │
///   20%┤              ╰────╮
///      │                    │
///    0%┤                     ╰─────
///      └─────┬─────┬─────┬─────┬─────
///         3.0V  2.7V  2.5V  2.2V  2.0V
/// ```
///
/// **Must stay in sync with the firmware mapping** at
/// `hardware/firmware/ble_handler.cpp` (the `on_connect` battery
/// percentage write to `blebas`). Any change here requires the same
/// change there, and vice versa.
abstract final class BatteryCurve {
  /// Cell voltage at or above which the cell reports 100%.
  static const int fullMv = 3000;

  /// Cell voltage at or below which the cell reports 0%.
  static const int emptyMv = 2000;

  /// Nominal usable capacity of a fresh CR2477 down to the 2.0 V cutoff
  /// modeled by [emptyMv]. The datasheet typical is ~1000 mAh into
  /// light loads; field-relevant figure is ~900 mAh after derating for
  /// moderate pulse loads, which is what the µA-budget work in #59 uses.
  static const int fullMah = 900;

  /// Knee points: `(voltage_mV, percent)` pairs in **decreasing voltage**
  /// order. Linear interpolation runs between consecutive knees. The
  /// first entry's percent is the ceiling; the last entry's percent is
  /// the floor at exactly that voltage. Below the last entry, the result
  /// is 0%.
  static const List<(int mv, int pct)> _knees = [
    (3000, 100),
    (2700, 80),
    (2500, 50),
    (2200, 20),
    (2000, 0),
  ];

  /// Returns the percentage for the given millivolts, or `null` if input
  /// is `null`. Result is always 0..100.
  static int? percentFromMillivolts(int? mv) {
    if (mv == null) return null;
    if (mv >= _knees.first.$1) return _knees.first.$2;
    if (mv <= _knees.last.$1) return 0;

    for (var i = 0; i < _knees.length - 1; i++) {
      final (highMv, highPct) = _knees[i];
      final (lowMv, lowPct) = _knees[i + 1];
      if (mv <= highMv && mv > lowMv) {
        // Linear interpolate between this knee and the next.
        final pct =
            lowPct + ((mv - lowMv) * (highPct - lowPct)) ~/ (highMv - lowMv);
        return pct.clamp(0, 100);
      }
    }
    return 0; // unreachable for finite mv values; satisfies Dart's flow.
  }

  /// Returns the cell's remaining capacity in **mAh** for [mv], using the
  /// same piecewise knees as [percentFromMillivolts] anchored to
  /// [fullMah]. Returns `null` for `null` input.
  ///
  /// Two-point dQ/dt across this function is what the battery-decay
  /// telemetry uses to back out average current — see
  /// `lib/services/battery_telemetry.dart`.
  static double? mahRemainingFromMillivolts(int? mv) {
    final pct = percentFromMillivolts(mv);
    if (pct == null) return null;
    return fullMah * (pct / 100.0);
  }

  /// Inverse of [percentFromMillivolts]: returns the mV at the [pct]
  /// point on the same piecewise curve, or `null` for `null` input.
  ///
  /// **Lossy.** The forward map is mV → integer pct, so this inverse
  /// resolves to ~5–15 mV depending on which segment [pct] lands in
  /// (steeper segments lose less). Use this when the only available
  /// fresh reading is the BLE Battery Level percent byte and the UI
  /// needs an mV figure — never as a substitute for a real mV read.
  static int? millivoltsFromPercent(int? pct) {
    if (pct == null) return null;
    if (pct >= _knees.first.$2) return _knees.first.$1;
    if (pct <= _knees.last.$2) return _knees.last.$1;

    for (var i = 0; i < _knees.length - 1; i++) {
      final (highMv, highPct) = _knees[i];
      final (lowMv, lowPct) = _knees[i + 1];
      if (pct <= highPct && pct > lowPct) {
        final mv =
            lowMv + ((pct - lowPct) * (highMv - lowMv)) ~/ (highPct - lowPct);
        return mv;
      }
    }
    return _knees.last.$1; // unreachable for finite pct; satisfies Dart flow.
  }
}
