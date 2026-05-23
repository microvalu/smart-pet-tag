import 'package:flutter_test/flutter_test.dart';
import 'package:smart_pet_tag/services/ble_service.dart';

/// Pins the shape of [RomSyncException] introduced for #85 / #86.
///
/// Previously `performRomSync` returned `[]` from its three failure paths
/// and the SyncScreen logged that as a successful zero-record sync,
/// silently dropping every received hour on the `time_ack_failed` path.
/// The fix throws this exception instead so the caller can log the sync
/// as failed and prompt the user to retry — no partial records are
/// persisted, keeping the local DB and the tag's buffer in lock-step.
void main() {
  group('RomSyncException', () {
    test('exposes code and message verbatim', () {
      const e = RomSyncException(
        'time_ack_failed',
        'The tag did not acknowledge the post-sync time write.',
      );
      expect(e.code, 'time_ack_failed');
      expect(
        e.message,
        'The tag did not acknowledge the post-sync time write.',
      );
    });

    test('toString includes code and message', () {
      const e = RomSyncException('write_failed', 'Sync command write failed.');
      final s = e.toString();
      expect(s, contains('write_failed'));
      expect(s, contains('Sync command write failed.'));
    });

    test('implements Exception so generic catches still match', () {
      const e = RomSyncException('presync_time_failed', 'x');
      expect(e, isA<Exception>());
    });
  });
}
