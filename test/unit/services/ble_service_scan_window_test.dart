import 'dart:async';

import 'package:flutter_blue_plus/flutter_blue_plus.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smart_pet_tag/services/ble_service.dart';

ScanResult _result(String id) => ScanResult(
  device: BluetoothDevice.fromId(id),
  advertisementData: AdvertisementData(
    advName: '',
    txPowerLevel: null,
    appearance: null,
    connectable: true,
    manufacturerData: const {},
    serviceData: const {},
    serviceUuids: const [],
  ),
  rssi: -60,
  timeStamp: DateTime.now(),
);

void main() {
  group('BleService.awaitFirstMatch', () {
    test(
      'ignores empty emissions while scan spins up — #95 fast-fail repro',
      () async {
        final controller = StreamController<List<ScanResult>>();
        final fut = BleService.awaitFirstMatch(
          controller.stream,
          'AA:BB:CC:DD:EE:FF',
          const Duration(milliseconds: 300),
        );

        controller.add(const []);
        controller.add(const []);
        await Future<void>.delayed(const Duration(milliseconds: 50));
        controller.add([_result('AA:BB:CC:DD:EE:FF')]);

        final result = await fut;
        expect(result, isNotNull);
        expect(result!.device.remoteId.str, 'AA:BB:CC:DD:EE:FF');
        await controller.close();
      },
    );

    test('returns null when timeout expires with no match', () async {
      final controller = StreamController<List<ScanResult>>();
      final fut = BleService.awaitFirstMatch(
        controller.stream,
        'AA:BB:CC:DD:EE:FF',
        const Duration(milliseconds: 100),
      );

      controller.add(const []);
      controller.add([_result('11:22:33:44:55:66')]);

      expect(await fut, isNull);
      await controller.close();
    });

    test('ignores non-matching tag and resolves on the matching one',
        () async {
      final controller = StreamController<List<ScanResult>>();
      final fut = BleService.awaitFirstMatch(
        controller.stream,
        'AA:BB:CC:DD:EE:FF',
        const Duration(milliseconds: 500),
      );

      controller.add([_result('11:22:33:44:55:66')]);
      await Future<void>.delayed(const Duration(milliseconds: 30));
      controller.add([
        _result('11:22:33:44:55:66'),
        _result('AA:BB:CC:DD:EE:FF'),
      ]);

      final result = await fut;
      expect(result, isNotNull);
      expect(result!.device.remoteId.str, 'AA:BB:CC:DD:EE:FF');
      await controller.close();
    });

    test('short-circuits on first batch when match is present', () async {
      final controller = StreamController<List<ScanResult>>();
      final fut = BleService.awaitFirstMatch(
        controller.stream,
        'AA:BB:CC:DD:EE:FF',
        const Duration(seconds: 30),
      );

      final sw = Stopwatch()..start();
      controller.add([_result('AA:BB:CC:DD:EE:FF')]);
      final result = await fut;
      sw.stop();

      expect(result, isNotNull);
      expect(
        sw.elapsed,
        lessThan(const Duration(seconds: 1)),
        reason: 'must short-circuit, not wait for timeout',
      );
      await controller.close();
    });
  });
}
