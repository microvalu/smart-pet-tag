import 'package:flutter_test/flutter_test.dart';
import 'package:smart_pet_tag/models/activity_hour.dart';
import 'package:smart_pet_tag/services/ble_service.dart';

/// Pins the shape of [RomSyncException] introduced for #85 / #86.
///
/// Previously `performRomSync` returned `[]` on the time-ACK-failed path
/// and the SyncScreen logged that as a successful zero-record sync,
/// silently dropping every received hour. The fix throws this exception
/// instead, carrying the partial records so the caller can persist them
/// and log the sync as failed.
void main() {
  group('RomSyncException', () {
    test('time_ack_failed carries every received record', () {
      final records = List<ActivityHour>.generate(
        3,
        (i) => ActivityHour(
          petId: 1,
          timestamp: DateTime.utc(2026, 5, 22, i).millisecondsSinceEpoch ~/
              1000,
          activeSec: 300 * i,
          restSec: 3300 - 300 * i,
          activityIndex: i * 10,
        ),
      );
      final e = RomSyncException(
        'time_ack_failed',
        "Tag didn't acknowledge.",
        List<ActivityHour>.unmodifiable(records),
      );

      expect(e.code, 'time_ack_failed');
      expect(e.partialRecords, hasLength(3));
      expect(e.partialRecords[0].activeSec, 0);
      expect(e.partialRecords[2].activeSec, 600);
      expect(
        () => e.partialRecords.add(records.first),
        throwsUnsupportedError,
        reason: 'partial records list should be unmodifiable for callers',
      );
    });

    test('pre-protocol failures carry an empty partial list', () {
      const e = RomSyncException(
        'write_failed',
        'Sync command write failed.',
      );
      expect(e.partialRecords, isEmpty);
      expect(e.code, 'write_failed');
    });

    test('toString includes code and partial count', () {
      final e = RomSyncException(
        'time_ack_failed',
        'msg',
        List<ActivityHour>.unmodifiable([
          ActivityHour(
            petId: 1,
            timestamp:
                DateTime.utc(2026, 5, 22).millisecondsSinceEpoch ~/ 1000,
            activeSec: 0,
            restSec: 3600,
            activityIndex: 0,
          ),
        ]),
      );
      expect(e.toString(), contains('time_ack_failed'));
      expect(e.toString(), contains('1 partial'));
    });

    test('implements Exception so generic catches still match', () {
      const e = RomSyncException('write_failed', 'x');
      expect(e, isA<Exception>());
    });
  });
}
