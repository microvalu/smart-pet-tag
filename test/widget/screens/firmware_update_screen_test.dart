import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_blue_plus/flutter_blue_plus.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:smart_pet_tag/config/firmware_channel.dart';
import 'package:smart_pet_tag/models/firmware_release.dart';
import 'package:smart_pet_tag/screens/firmware_update_screen.dart';
import 'package:smart_pet_tag/services/ble_service.dart';
import 'package:smart_pet_tag/services/firmware_channel_service.dart';
import 'package:smart_pet_tag/services/firmware_release_service.dart';
import 'package:smart_pet_tag/services/firmware_release_source.dart';
import 'package:smart_pet_tag/widgets/tag_connection_sheet.dart';

/// Bare-minimum `BleService` stub. Only the three methods the screen
/// actually calls are overridden; everything else inherits no-op behaviour
/// from the base class (no characteristics discovered → reads return
/// `null`, etc.). We deliberately avoid mocking the whole BLE surface;
/// hardware-faithful coverage lives in PR 3/3's bench verification.
class _StubBleService extends BleService {
  _StubBleService({this.softwareRevision, this.alreadyConnected = true});

  final String? softwareRevision;

  /// When `true` (default), [isPetTagConnected] reports the tag is already
  /// connected so the screen skips its new `connecting` pre-stage. The
  /// connecting-path tests flip this to `false`.
  final bool alreadyConnected;

  final List<String> calls = [];

  @override
  bool isPetTagConnected(String tagId) {
    calls.add('isPetTagConnected:$tagId');
    return alreadyConnected;
  }

  @override
  Future<ScanResult?> scanForTag(String tagId) {
    calls.add('scanForTag:$tagId');
    // Never completes — keeps the screen sitting in the connecting stage
    // so tests can assert that body's UI without racing into a fake scan
    // result. The screen still aborts the future on dispose.
    return Completer<ScanResult?>().future;
  }

  @override
  Future<String?> readSoftwareRevision() async {
    calls.add('readSoftwareRevision');
    return softwareRevision;
  }

  @override
  Future<void> disconnect() async {
    calls.add('disconnect');
  }

  @override
  Stream<DfuProgress> startDfu({
    required String deviceAddress,
    required String zipPath,
  }) {
    calls.add('startDfu');
    // Empty stream — screen-level tests never reach the flashing path.
    return const Stream<DfuProgress>.empty();
  }
}

class _InMemoryReleaseSource implements FirmwareReleaseSource {
  final Map<FirmwareChannel, FirmwareRelease> manifests = {};

  @override
  Future<FirmwareRelease?> readManifest(FirmwareChannel channel) async =>
      manifests[channel];

  @override
  Future<Uint8List> readBytes(String storagePath) async =>
      throw UnimplementedError();
}

void main() {
  late _StubBleService ble;
  late _InMemoryReleaseSource source;
  late FirmwareChannelService channelService;
  late FirmwareReleaseService releaseService;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    ble = _StubBleService(softwareRevision: '3.0.0');
    source = _InMemoryReleaseSource();
    channelService = FirmwareChannelService(
      prefs: await SharedPreferences.getInstance(),
    );
    releaseService = FirmwareReleaseService(
      source: source,
      channelService: channelService,
      cacheDirOverride: null,
    );
  });

  Widget host() => MaterialApp(
    home: FirmwareUpdateScreen(
      bleService: ble,
      releaseService: releaseService,
      channelService: channelService,
      tagId: 'AA:BB:CC:DD:EE:FF',
    ),
  );

  testWidgets(
    'idle (no manifest published): shows "No update available", button disabled',
    (tester) async {
      await tester.pumpWidget(host());
      await tester.pumpAndSettle();

      // Prefetch settles with no manifest → state should surface that
      // explicitly and gray out the action button (nothing to do).
      expect(find.text('No update available'), findsOneWidget);
      final button = tester.widget<ElevatedButton>(
        find.byType(ElevatedButton),
      );
      expect(button.onPressed, isNull, reason: 'button should be disabled');
      // DIS is only read after the user explicitly taps the action button.
      expect(ble.calls, isNot(contains('readSoftwareRevision')));
    },
  );

  testWidgets(
    'idle (manifest available): shows latest version and "Update" CTA',
    (tester) async {
      source.manifests[FirmwareChannel.prod] = FirmwareRelease(
        channel: FirmwareChannel.prod,
        version: '3.1.0',
        storagePath: 'firmware/prod/v3.1.0/petrom.zip',
        sha256: 'a' * 64,
        publishedAt: DateTime.utc(2026, 5, 17),
      );

      await tester.pumpWidget(host());
      await tester.pumpAndSettle();

      expect(find.text('Update available'), findsOneWidget);
      expect(find.text('Latest version: 3.1.0'), findsOneWidget);
      expect(find.text('Update'), findsOneWidget);
      // No BLE work happens until the user taps Update.
      expect(ble.calls, isNot(contains('readSoftwareRevision')));
    },
  );

  testWidgets('update tap: surfaces "up to date" when no manifest differs', (
    tester,
  ) async {
    source.manifests[FirmwareChannel.prod] = FirmwareRelease(
      channel: FirmwareChannel.prod,
      version: '3.0.0',
      storagePath: 'firmware/prod/v3.0.0/petrom.zip',
      sha256: 'a' * 64,
      publishedAt: DateTime.utc(2026, 5, 17),
    );

    await tester.pumpWidget(host());
    await tester.pumpAndSettle();

    await tester.tap(find.text('Update'));
    await tester.pumpAndSettle();

    expect(find.text('Tag is up to date'), findsOneWidget);
    expect(find.text('Check again'), findsOneWidget);
    expect(ble.calls, contains('readSoftwareRevision'));
  });

  testWidgets('update tap: shows install when manifest version differs', (
    tester,
  ) async {
    source.manifests[FirmwareChannel.prod] = FirmwareRelease(
      channel: FirmwareChannel.prod,
      version: '3.1.0',
      storagePath: 'firmware/prod/v3.1.0/petrom.zip',
      sha256: 'a' * 64,
      publishedAt: DateTime.utc(2026, 5, 17),
      releaseNotes: 'critical battery fix',
    );

    await tester.pumpWidget(host());
    await tester.pumpAndSettle();

    await tester.tap(find.text('Update'));
    await tester.pumpAndSettle();

    expect(find.text('Software update available'), findsOneWidget);
    // In updateAvailable the top version label is hidden; the version is
    // surfaced inside the "Update information" bullet section instead.
    expect(find.text('Version: 3.1.0'), findsOneWidget);
    expect(find.text('Update information'), findsOneWidget);
    expect(find.text('critical battery fix'), findsOneWidget);
    expect(find.text('Caution'), findsOneWidget);
    expect(find.text('Install'), findsOneWidget);
  });

  testWidgets(
    'update tap: opens the TagConnectionSheet when not yet connected',
    (tester) async {
      // Publish a manifest so the idle CTA reads "Update" (not the
      // disabled "Update" stub shown when no manifest exists).
      source.manifests[FirmwareChannel.prod] = FirmwareRelease(
        channel: FirmwareChannel.prod,
        version: '3.1.0',
        storagePath: 'firmware/prod/v3.1.0/petrom.zip',
        sha256: 'a' * 64,
        publishedAt: DateTime.utc(2026, 5, 17),
      );
      ble = _StubBleService(softwareRevision: '3.0.0', alreadyConnected: false);
      // Bottom sheet wants ~600 logical height to render its illustration
      // + status text + action button without overflowing; the default
      // test surface is shorter. Bump it for this test only.
      tester.view.physicalSize = const Size(800, 1600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(host());
      await tester.pumpAndSettle();

      // Tapping Update now hands off to the shared TagConnectionSheet
      // bottom sheet — the same UX every other connect flow uses. We
      // can't pumpAndSettle (the stub's scanForTag never completes), so
      // pump a frame and assert the sheet was opened by type. Avoids
      // depending on the sheet's exact copy or its visual layout in the
      // test viewport.
      await tester.tap(find.text('Update'));
      await tester.pump();

      expect(find.byType(TagConnectionSheet), findsOneWidget);
    },
  );

  test('FirmwareUpdateScreen does not regress: required params survive', () {
    // Smoke test that the public constructor signature hasn't drifted.
    // If any of these named params disappear, this won't compile.
    FirmwareUpdateScreen(
      bleService: ble,
      releaseService: releaseService,
      channelService: channelService,
      tagId: 'AA:BB:CC:DD:EE:FF',
    );
  });
}
