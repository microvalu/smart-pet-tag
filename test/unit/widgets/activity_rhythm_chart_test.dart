import 'package:flutter_test/flutter_test.dart';
import 'package:smart_pet_tag/widgets/activity_rhythm_chart.dart';

/// Pure-logic tests for the chart's hour-slicing helper (#46). The widget
/// itself uses `fl_chart` which doesn't render meaningfully under
/// `flutter_test` without a Skia binding, so we test the data-shaping
/// function directly. The visual segmented switch is exercised via
/// manual / integration testing once `flutter run` is available.
void main() {
  group('activityRhythmHoursForView', () {
    test('day returns 6..17 (06:00–17:59 inclusive)', () {
      expect(activityRhythmHoursForView(ActivityRhythmView.day), [
        6,
        7,
        8,
        9,
        10,
        11,
        12,
        13,
        14,
        15,
        16,
        17,
      ]);
    });

    test('night returns 18..23 then 0..5 (wraps midnight)', () {
      expect(activityRhythmHoursForView(ActivityRhythmView.night), [
        18,
        19,
        20,
        21,
        22,
        23,
        0,
        1,
        2,
        3,
        4,
        5,
      ]);
    });

    test('day + night together cover all 24 hours exactly once', () {
      final day = activityRhythmHoursForView(ActivityRhythmView.day);
      final night = activityRhythmHoursForView(ActivityRhythmView.night);
      final union = {...day, ...night};
      expect(union.length, 24);
      expect(union, {for (var i = 0; i < 24; i++) i});
      expect(day.toSet().intersection(night.toSet()), isEmpty);
    });

    test('day and night each have length 12', () {
      expect(activityRhythmHoursForView(ActivityRhythmView.day).length, 12);
      expect(activityRhythmHoursForView(ActivityRhythmView.night).length, 12);
    });

    test('night starts at 18 (chart reads evening → morning, not 0 → 23)', () {
      // Reads as: bar 0 is 6 PM, bar 11 is 5 AM. Without the wrap, the
      // chart would put 0..5 first which doesn't match what the user
      // experiences as "the night that just happened."
      final night = activityRhythmHoursForView(ActivityRhythmView.night);
      expect(night.first, 18);
      expect(night.last, 5);
    });

    test('day starts at 6 AM and ends before 6 PM', () {
      final day = activityRhythmHoursForView(ActivityRhythmView.day);
      expect(day.first, 6);
      expect(day.last, 17);
      expect(day.contains(18), isFalse);
      expect(day.contains(5), isFalse);
    });

    test('every hour appears in exactly one of day/night', () {
      final day = activityRhythmHoursForView(ActivityRhythmView.day).toSet();
      final night = activityRhythmHoursForView(
        ActivityRhythmView.night,
      ).toSet();
      for (var h = 0; h < 24; h++) {
        final inDay = day.contains(h);
        final inNight = night.contains(h);
        expect(
          inDay ^ inNight,
          isTrue,
          reason:
              'hour $h: inDay=$inDay inNight=$inNight (must be exactly one)',
        );
      }
    });

    test('enum has only day and night (binary toggle)', () {
      // Pin-down test: the segmented switch UI assumes exactly two
      // values. If someone adds a third mode, this test breaks and the
      // toggle widget needs a redesign.
      expect(ActivityRhythmView.values, [
        ActivityRhythmView.day,
        ActivityRhythmView.night,
      ]);
    });
  });
}
