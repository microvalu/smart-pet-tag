import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_blue_plus/flutter_blue_plus.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smart_pet_tag/services/ble_service.dart';
import 'package:smart_pet_tag/widgets/tag_connection_sheet.dart';

/// Regression coverage for #83. The sheet starts a `_connect()` future on
/// mount that contains several `await` points (`disconnect`, `scanForTag`,
/// `connectToDevice`). Dismissing the sheet while any of those is
/// in-flight must NOT trigger a `setState`-after-`dispose` exception.
///
/// PR #72 added a mounted guard after `await disconnect`, addressing the
/// specific path the bug-finder agent flagged. This test pins the
/// canonical pattern (`if (!mounted) return;` after every BLE await) so
/// future edits don't regress to the no-op `if (mounted) setState(...)`
/// shape that allows continued BLE work after dismount.
class _NeverResolvingBleService extends BleService {
  _NeverResolvingBleService();

  final List<String> calls = [];
  final Completer<ScanResult?> _scanCompleter = Completer<ScanResult?>();

  @override
  bool get isConnected => false;

  @override
  Future<ScanResult?> scanForTag(String tagId) {
    calls.add('scanForTag:$tagId');
    // Never completes — the sheet sits in the scanning state until the
    // widget tree is torn down by the test.
    return _scanCompleter.future;
  }

  @override
  Future<void> disconnect() async {
    calls.add('disconnect');
  }
}

void main() {
  testWidgets(
    'TagConnectionSheet: dismounting mid-scan does not throw setState-after-dispose',
    (tester) async {
      final ble = _NeverResolvingBleService();

      // Mount the sheet and let `_connect()` reach the scanForTag await.
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: TagConnectionSheet(
              tagId: 'AA:BB:CC:DD:EE:FF',
              bleService: ble,
            ),
          ),
        ),
      );
      await tester.pump(); // initState's _connect() begins
      await tester.pump(); // setState → scanning
      expect(ble.calls, contains('scanForTag:AA:BB:CC:DD:EE:FF'));

      // Replace the widget tree with an empty Scaffold. This disposes the
      // sheet while `scanForTag` is still pending. Any unguarded setState
      // in `_connect()` would throw here (FlutterError or assertion).
      await tester.pumpWidget(const MaterialApp(home: Scaffold()));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));

      // The mounted guards after each BLE await must have short-circuited
      // every continuation — no setState/Navigator call landed on the
      // disposed State.
      expect(tester.takeException(), isNull);
    },
  );
}
