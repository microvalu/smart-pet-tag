import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smart_pet_tag/models/activity_hour.dart';
import 'package:smart_pet_tag/models/pet_model.dart';
import 'package:smart_pet_tag/screens/battery_detail_screen.dart';
import 'package:smart_pet_tag/services/storage_service.dart';

/// Smoke tests for [BatteryDetailScreen].
///
/// The screen renders fl_chart, which doesn't paint meaningfully under
/// `flutter_test` without a Skia binding, so these tests only assert
/// structural pieces (headline card text, presence/absence of the
/// developer-only diagnostics card). The math is exercised separately
/// in `test/unit/services/battery_telemetry_test.dart`.
///
/// `BuildConfig.isDeveloper` is `bool.fromEnvironment('DEVELOPER')` and
/// `flutter test` invokes the suite **without** `--dart-define=DEVELOPER=true`,
/// so it reads `false` here. That lets us assert the production-shaped
/// screen directly; the developer view is verified manually per the
/// PR test plan.
void main() {
  testWidgets('headline card renders after storage resolves with samples', (
    tester,
  ) async {
    final samples = _decaySamples();
    final storage = _FakeStorageService(samples);
    await tester.pumpWidget(_host(storage));
    await tester.pump(); // resolve the Future
    await tester.pump();

    // The pill shows percent + mV from the latest sample (2700 mV → 80%).
    expect(find.textContaining('80%'), findsOneWidget);
    expect(find.textContaining('2700 mV'), findsOneWidget);
  });

  testWidgets('production-shape: no diagnostics card without DEVELOPER flag', (
    tester,
  ) async {
    final storage = _FakeStorageService(_decaySamples());
    await tester.pumpWidget(_host(storage));
    await tester.pump();
    await tester.pump();

    // The diagnostics card's "Decay rate" header is the most stable
    // visual anchor; it must NOT render in default `flutter test` runs.
    expect(find.text('Decay rate'), findsNothing);
    expect(find.text('How to read this'), findsNothing);
  });

  testWidgets('empty cell history shows the "not enough decay" message', (
    tester,
  ) async {
    final storage = _FakeStorageService(const []);
    await tester.pumpWidget(_host(storage));
    await tester.pump();
    await tester.pump();

    expect(find.textContaining('Not enough decay signal yet'), findsOneWidget);
  });
}

Widget _host(StorageService storage) {
  return MaterialApp(
    home: BatteryDetailScreen(pet: _pet(), storageService: storage),
  );
}

Pet _pet() {
  return Pet(tagId: 'AA:BB', petName: 'Test', tagName: 'Tag', id: 1);
}

List<ActivityHour> _decaySamples() {
  return [
    _activity('2026-05-10 00:00', mv: 3000),
    _activity('2026-05-10 06:00', mv: 2900),
    _activity('2026-05-10 12:00', mv: 2800),
    _activity('2026-05-10 18:00', mv: 2700),
  ];
}

ActivityHour _activity(String isoLocal, {required int mv}) {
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

/// Lightweight stand-in for [StorageService] that returns canned rows
/// without touching SQLite. Only [getActivityData] is overridden — the
/// screen never calls anything else on its `StorageService`.
class _FakeStorageService extends StorageService {
  final List<ActivityHour> rows;

  _FakeStorageService(this.rows);

  @override
  Future<List<ActivityHour>> getActivityData(int petId) async => rows;
}
