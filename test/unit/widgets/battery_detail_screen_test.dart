import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smart_pet_tag/models/pet_model.dart';
import 'package:smart_pet_tag/screens/battery_detail_screen.dart';
import 'package:smart_pet_tag/services/ble_service.dart';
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
///
/// Per #60: data source is `sync_history` (one point per sync), not
/// `activity_data` (per-hour). The fake `_FakeStorageService` overrides
/// [StorageService.getSyncBatterySamples].
void main() {
  testWidgets('headline card renders after storage resolves with samples', (
    tester,
  ) async {
    final storage = _FakeStorageService(_decaySamples());
    await tester.pumpWidget(_host(storage));
    await tester.pump();
    await tester.pump();

    // Latest sync sample is 2700 mV → 80% on the CR2477 curve.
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

  testWidgets('empty sync history shows the "not enough decay" message', (
    tester,
  ) async {
    final storage = _FakeStorageService(const []);
    await tester.pumpWidget(_host(storage));
    await tester.pump();
    await tester.pump();

    expect(find.textContaining('Not enough decay signal yet'), findsOneWidget);
  });

  testWidgets('live BLE percent overrides the latest sync sample', (
    tester,
  ) async {
    // Latest sync sample is 2700 mV → 80%. Live BLE read says 93%.
    // Headline shows 93% and the mV derived from 93% via the inverse
    // curve (2895 mV in this segment) — NOT the stored 2700 mV.
    final storage = _FakeStorageService(_decaySamples());
    final ble = _FakeBleService(livePercent: 93);
    await tester.pumpWidget(_host(storage, bleService: ble));
    await tester.pump();
    await tester.pump();

    expect(find.textContaining('93%'), findsOneWidget);
    expect(find.textContaining('80%'), findsNothing);
    expect(find.textContaining('2895 mV'), findsOneWidget);
    expect(find.textContaining('2700 mV'), findsNothing);
  });

  testWidgets('no live percent → headline falls back to latest sync sample', (
    tester,
  ) async {
    final storage = _FakeStorageService(_decaySamples());
    final ble = _FakeBleService(livePercent: null);
    await tester.pumpWidget(_host(storage, bleService: ble));
    await tester.pump();
    await tester.pump();

    expect(find.textContaining('80%'), findsOneWidget);
    expect(find.textContaining('(2700 mV)'), findsOneWidget);
  });
}

Widget _host(StorageService storage, {BleService? bleService}) {
  return MaterialApp(
    home: BatteryDetailScreen(
      pet: _pet(),
      storageService: storage,
      bleService: bleService,
    ),
  );
}

Pet _pet() {
  return Pet(tagId: 'AA:BB', petName: 'Test', tagName: 'Tag', id: 1);
}

/// Sync-history rows shaped like what [StorageService.getSyncBatterySamples]
/// returns. Time is taken from `syncEnd` (or `syncStart` as fallback) — see
/// the screen's mapping.
List<Map<String, dynamic>> _decaySamples() {
  return [
    _row('2026-05-10 00:00', mv: 3000),
    _row('2026-05-10 06:00', mv: 2900),
    _row('2026-05-10 12:00', mv: 2800),
    _row('2026-05-10 18:00', mv: 2700),
  ];
}

Map<String, dynamic> _row(String isoLocal, {required int mv}) {
  return {'syncStart': isoLocal, 'syncEnd': isoLocal, 'batteryMv': mv};
}

/// Lightweight stand-in for [StorageService] that returns canned sync
/// rows without touching SQLite. Only [getSyncBatterySamples] is
/// overridden — the screen never calls anything else on its
/// `StorageService`.
class _FakeStorageService extends StorageService {
  final List<Map<String, dynamic>> rows;

  _FakeStorageService(this.rows);

  @override
  Future<List<Map<String, dynamic>>> getSyncBatterySamples(int petId) async {
    return rows;
  }
}

/// Stand-in for [BleService] that returns a fixed cached battery percent.
/// Only [latestBatteryPercent] is overridden.
class _FakeBleService extends BleService {
  final int? livePercent;

  _FakeBleService({required this.livePercent});

  @override
  int? latestBatteryPercent({Duration maxAge = const Duration(minutes: 10)}) {
    return livePercent;
  }
}
