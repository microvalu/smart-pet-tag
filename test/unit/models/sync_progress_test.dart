import 'package:flutter_test/flutter_test.dart';
import 'package:smart_pet_tag/models/sync_progress.dart';

void main() {
  group('SyncProgress Model', () {
    test('creates idle state', () {
      final progress = SyncProgress.idle();

      expect(progress.status, SyncStatus.idle);
      expect(progress.recordsSynced, 0);
      expect(progress.totalRecords, 0);
      expect(progress.errorMessage, isNull);
      expect(progress.startTime, isNull);
      expect(progress.endTime, isNull);
    });

    test('creates connecting state', () {
      final before = DateTime.now();
      final progress = SyncProgress.connecting();
      final after = DateTime.now();

      expect(progress.status, SyncStatus.connecting);
      expect(progress.startTime, isNotNull);
      expect(
        progress.startTime!.isAfter(
          before.subtract(const Duration(seconds: 1)),
        ),
        isTrue,
      );
      expect(
        progress.startTime!.isBefore(after.add(const Duration(seconds: 1))),
        isTrue,
      );
    });

    test('creates syncing state', () {
      final startTime = DateTime(2024, 1, 1, 12, 0, 0);
      final progress = SyncProgress.syncing(
        recordsSynced: 10,
        totalRecords: 100,
        startTime: startTime,
      );

      expect(progress.status, SyncStatus.syncing);
      expect(progress.recordsSynced, 10);
      expect(progress.totalRecords, 100);
      expect(progress.startTime, startTime);
    });

    test('creates syncing state with default startTime', () {
      final before = DateTime.now();
      final progress = SyncProgress.syncing(
        recordsSynced: 10,
        totalRecords: 100,
      );
      final after = DateTime.now();

      expect(progress.status, SyncStatus.syncing);
      expect(progress.startTime, isNotNull);
      expect(
        progress.startTime!.isAfter(
          before.subtract(const Duration(seconds: 1)),
        ),
        isTrue,
      );
      expect(
        progress.startTime!.isBefore(after.add(const Duration(seconds: 1))),
        isTrue,
      );
    });

    test('creates completed state', () {
      final startTime = DateTime(2024, 1, 1, 12, 0, 0);
      final before = DateTime.now();
      final progress = SyncProgress.completed(
        recordsSynced: 100,
        totalRecords: 100,
        startTime: startTime,
      );
      final after = DateTime.now();

      expect(progress.status, SyncStatus.completed);
      expect(progress.recordsSynced, 100);
      expect(progress.totalRecords, 100);
      expect(progress.startTime, startTime);
      expect(progress.endTime, isNotNull);
      expect(
        progress.endTime!.isAfter(before.subtract(const Duration(seconds: 1))),
        isTrue,
      );
      expect(
        progress.endTime!.isBefore(after.add(const Duration(seconds: 1))),
        isTrue,
      );
    });

    test('creates error state', () {
      final startTime = DateTime(2024, 1, 1, 12, 0, 0);
      final before = DateTime.now();
      final progress = SyncProgress.error(
        errorMessage: 'Connection failed',
        startTime: startTime,
      );
      final after = DateTime.now();

      expect(progress.status, SyncStatus.error);
      expect(progress.errorMessage, 'Connection failed');
      expect(progress.startTime, startTime);
      expect(progress.endTime, isNotNull);
      expect(
        progress.endTime!.isAfter(before.subtract(const Duration(seconds: 1))),
        isTrue,
      );
      expect(
        progress.endTime!.isBefore(after.add(const Duration(seconds: 1))),
        isTrue,
      );
    });

    test('creates cancelled state', () {
      final startTime = DateTime(2024, 1, 1, 12, 0, 0);
      final before = DateTime.now();
      final progress = SyncProgress.cancelled(startTime: startTime);
      final after = DateTime.now();

      expect(progress.status, SyncStatus.cancelled);
      expect(progress.startTime, startTime);
      expect(progress.endTime, isNotNull);
      expect(
        progress.endTime!.isAfter(before.subtract(const Duration(seconds: 1))),
        isTrue,
      );
      expect(
        progress.endTime!.isBefore(after.add(const Duration(seconds: 1))),
        isTrue,
      );
    });

    test('progress calculates correctly', () {
      final progress = SyncProgress.syncing(
        recordsSynced: 50,
        totalRecords: 100,
      );

      expect(progress.progress, 0.5);
    });

    test('progress returns 0.0 when totalRecords is 0', () {
      final progress = SyncProgress.syncing(recordsSynced: 10, totalRecords: 0);

      expect(progress.progress, 0.0);
    });

    test('progressPercent calculates correctly', () {
      final progress = SyncProgress.syncing(
        recordsSynced: 75,
        totalRecords: 100,
      );

      expect(progress.progressPercent, 75);
    });

    test('progressPercent clamps to 100', () {
      final progress = SyncProgress.syncing(
        recordsSynced: 150,
        totalRecords: 100,
      );

      expect(progress.progressPercent, 100);
    });

    test('progressPercent clamps to 0', () {
      final progress = SyncProgress.syncing(
        recordsSynced: -10,
        totalRecords: 100,
      );

      expect(progress.progressPercent, 0);
    });

    test('isInProgress returns true for connecting', () {
      final progress = SyncProgress.connecting();

      expect(progress.isInProgress, isTrue);
    });

    test('isInProgress returns true for syncing', () {
      final progress = SyncProgress.syncing(
        recordsSynced: 10,
        totalRecords: 100,
      );

      expect(progress.isInProgress, isTrue);
    });

    test('isInProgress returns false for completed', () {
      final progress = SyncProgress.completed(
        recordsSynced: 100,
        totalRecords: 100,
      );

      expect(progress.isInProgress, isFalse);
    });

    test('isComplete returns true for completed status', () {
      final progress = SyncProgress.completed(
        recordsSynced: 100,
        totalRecords: 100,
      );

      expect(progress.isComplete, isTrue);
    });

    test('isComplete returns false for other statuses', () {
      final idle = SyncProgress.idle();
      final syncing = SyncProgress.syncing(
        recordsSynced: 10,
        totalRecords: 100,
      );

      expect(idle.isComplete, isFalse);
      expect(syncing.isComplete, isFalse);
    });

    test('hasError returns true for error status', () {
      final progress = SyncProgress.error(errorMessage: 'Error');

      expect(progress.hasError, isTrue);
    });

    test('hasError returns false for other statuses', () {
      final idle = SyncProgress.idle();
      final completed = SyncProgress.completed(
        recordsSynced: 100,
        totalRecords: 100,
      );

      expect(idle.hasError, isFalse);
      expect(completed.hasError, isFalse);
    });

    test('duration calculates correctly', () {
      final startTime = DateTime(2024, 1, 1, 12, 0, 0);
      final endTime = DateTime(2024, 1, 1, 12, 5, 0);

      final progress = SyncProgress(
        status: SyncStatus.completed,
        startTime: startTime,
        endTime: endTime,
      );

      expect(progress.duration, const Duration(minutes: 5));
    });

    test('duration returns null when startTime is missing', () {
      final progress = SyncProgress(
        status: SyncStatus.completed,
        endTime: DateTime.now(),
      );

      expect(progress.duration, isNull);
    });

    test('duration returns null when endTime is missing', () {
      final progress = SyncProgress(
        status: SyncStatus.syncing,
        startTime: DateTime.now(),
      );

      expect(progress.duration, isNull);
    });

    test('copyWith creates new instance with updated fields', () {
      final original = SyncProgress.syncing(
        recordsSynced: 10,
        totalRecords: 100,
      );

      final updated = original.copyWith(recordsSynced: 50, totalRecords: 100);

      expect(updated.status, original.status);
      expect(updated.recordsSynced, 50);
      expect(updated.totalRecords, 100);
      expect(updated.startTime, original.startTime);
    });

    test('copyWith preserves original values when null provided', () {
      final original = SyncProgress.syncing(
        recordsSynced: 10,
        totalRecords: 100,
      );

      final updated = original.copyWith(
        recordsSynced: null,
        totalRecords: null,
      );

      expect(updated.recordsSynced, original.recordsSynced);
      expect(updated.totalRecords, original.totalRecords);
    });

    test('toString returns formatted string', () {
      final progress = SyncProgress.syncing(
        recordsSynced: 50,
        totalRecords: 100,
      );

      final str = progress.toString();

      expect(str, contains('SyncProgress'));
      expect(str, contains('status:'));
      expect(str, contains('progress:'));
      expect(str, contains('records:'));
    });
  });
}
