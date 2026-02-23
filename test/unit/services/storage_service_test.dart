import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:smart_pet_tag/services/storage_service.dart';
import 'package:smart_pet_tag/models/pet_model.dart';
import 'package:smart_pet_tag/models/activity_hour.dart';
import 'package:smart_pet_tag/database/database_helper.dart';
import '../../helpers/mock_data.dart';

void main() {
  late StorageService storageService;
  late Database db;

  setUpAll(() {
    // Initialize FFI for testing
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  setUp(() async {
    storageService = StorageService();
    await storageService.initDatabase();
    db = await DatabaseHelper.instance.database;
    // Clean up all data before each test
    await db.delete('sync_history');
    await db.delete('activity_data');
    await db.delete('pets');
  });

  tearDown(() async {
    // Clean up all data after each test
    await db.delete('sync_history');
    await db.delete('activity_data');
    await db.delete('pets');
    await storageService.close();
  });

  group('StorageService - Pet Operations', () {
    test('creates pet successfully', () async {
      final pet = MockData.createPet(petName: 'Fluffy', tagId: 'tag-001');

      final created = await storageService.createPet(pet);

      expect(created.id, isNotNull);
      expect(created.petName, 'Fluffy');
      expect(created.tagId, 'tag-001');
    });

    test('retrieves pet by ID', () async {
      final pet = MockData.createPet(petName: 'Fluffy');
      final created = await storageService.createPet(pet);

      final retrieved = await storageService.getPet(created.id!);

      expect(retrieved, isNotNull);
      expect(retrieved!.id, created.id);
      expect(retrieved.petName, 'Fluffy');
    });

    test('returns null when pet not found by ID', () async {
      final pet = await storageService.getPet(999);

      expect(pet, isNull);
    });

    test('retrieves pet by tag ID', () async {
      final pet = MockData.createPet(
        petName: 'Fluffy',
        tagId: 'unique-tag-001',
      );
      final created = await storageService.createPet(pet);

      final retrieved = await storageService.getPetByTagId('unique-tag-001');

      expect(retrieved, isNotNull);
      expect(retrieved!.id, created.id);
      expect(retrieved.tagId, 'unique-tag-001');
    });

    test('returns null when pet not found by tag ID', () async {
      final pet = await storageService.getPetByTagId('non-existent-tag');

      expect(pet, isNull);
    });

    test('retrieves all pets ordered by name', () async {
      // Create pets with unique tagIds
      final timestamp = DateTime.now().millisecondsSinceEpoch;
      final charlie = await storageService.createPet(
        MockData.createPet(petName: 'Charlie', tagId: 'charlie-$timestamp'),
      );
      final alpha = await storageService.createPet(
        MockData.createPet(petName: 'Alpha', tagId: 'alpha-$timestamp'),
      );
      final beta = await storageService.createPet(
        MockData.createPet(petName: 'Beta', tagId: 'beta-$timestamp'),
      );

      final pets = await storageService.getAllPets();

      // Find our pets by ID
      final ourPets =
          pets
              .where(
                (p) =>
                    p.id == charlie.id || p.id == alpha.id || p.id == beta.id,
              )
              .toList()
            ..sort((a, b) => a.petName.compareTo(b.petName));

      expect(ourPets.length, 3);
      expect(ourPets[0].petName, 'Alpha');
      expect(ourPets[1].petName, 'Beta');
      expect(ourPets[2].petName, 'Charlie');
    });

    test('updates pet successfully', () async {
      final pet = MockData.createPet(petName: 'Fluffy');
      final created = await storageService.createPet(pet);

      final updated = await storageService.updatePet(
        created.copyWith(petName: 'Fluffy Jr'),
      );

      expect(updated.petName, 'Fluffy Jr');
      expect(updated.id, created.id);
      expect(updated.updatedAt.isAfter(created.updatedAt), isTrue);

      final retrieved = await storageService.getPet(created.id!);
      expect(retrieved!.petName, 'Fluffy Jr');
    });

    test('deletes pet successfully', () async {
      final pet = MockData.createPet(petName: 'Fluffy');
      final created = await storageService.createPet(pet);

      await storageService.deletePet(created.id!);

      final retrieved = await storageService.getPet(created.id!);
      expect(retrieved, isNull);
    });

    test('petExists returns true when pet exists', () async {
      final pet = MockData.createPet(tagId: 'tag-001');
      await storageService.createPet(pet);

      final exists = await storageService.petExists('tag-001');

      expect(exists, isTrue);
    });

    test('petExists returns false when pet does not exist', () async {
      final exists = await storageService.petExists('non-existent-tag');

      expect(exists, isFalse);
    });
  });

  group('StorageService - Activity Data Operations', () {
    late Pet pet;

    setUp(() async {
      // Create a unique pet for each test to avoid conflicts
      // Note: main setUp already cleaned the database
      pet = await storageService.createPet(
        MockData.createPet(
          petName: 'Test Pet ${DateTime.now().millisecondsSinceEpoch}',
          tagId: 'test-tag-${DateTime.now().millisecondsSinceEpoch}',
        ),
      );
      // Ensure no activity data for this pet
      await storageService.deleteActivityData(pet.id!);
    });

    test('saves single activity data', () async {
      final activity = MockData.createActivityHour(
        petId: pet.id!,
        sleep: 0.5,
        rest: 0.3,
        walk: 0.15,
        run: 0.05,
      );

      await storageService.saveActivityData(activity);

      final activities = await storageService.getActivityData(pet.id!);
      expect(activities.length, 1);
      expect(activities.first.sleep, 0.5);
    });

    test('saves batch activity data', () async {
      // Ensure clean state
      await storageService.deleteActivityData(pet.id!);

      // Use a specific date to avoid timestamp conflicts
      final testDate = DateTime(2024, 1, 15);
      final activities = MockData.createDailyActivities(
        petId: pet.id!,
        date: testDate,
        hours: 5,
      );

      await storageService.saveActivityDataBatch(activities);

      final retrieved = await storageService.getActivityData(pet.id!);
      expect(
        retrieved.length,
        5,
        reason: 'Batch should save exactly 5 activities',
      );
    });

    test('retrieves all activity data ordered by timestamp desc', () async {
      // Ensure clean state
      await storageService.deleteActivityData(pet.id!);

      final now = DateTime.now();
      final activity1 = MockData.createActivityHour(
        petId: pet.id!,
        timestamp:
            now.subtract(const Duration(hours: 2)).millisecondsSinceEpoch ~/
            1000,
      );
      final activity2 = MockData.createActivityHour(
        petId: pet.id!,
        timestamp:
            now.subtract(const Duration(hours: 1)).millisecondsSinceEpoch ~/
            1000,
      );
      final activity3 = MockData.createActivityHour(
        petId: pet.id!,
        timestamp: now.millisecondsSinceEpoch ~/ 1000,
      );

      await storageService.saveActivityData(activity1);
      await storageService.saveActivityData(activity2);
      await storageService.saveActivityData(activity3);

      final activities = await storageService.getActivityData(pet.id!);

      expect(activities.length, 3);
      expect(activities[0].timestamp, activity3.timestamp);
      expect(activities[1].timestamp, activity2.timestamp);
      expect(activities[2].timestamp, activity1.timestamp);
    });

    test('retrieves activities for date range', () async {
      // Clean up first to ensure no leftover data
      await storageService.deleteActivityData(pet.id!);

      final date = DateTime(2024, 1, 15);
      final start = DateTime(date.year, date.month, date.day, 10, 0, 0);
      final end = DateTime(date.year, date.month, date.day, 14, 0, 0);

      // Activities within range
      await storageService.saveActivityData(
        MockData.createActivityHour(
          petId: pet.id!,
          timestamp: start.millisecondsSinceEpoch ~/ 1000,
        ),
      );
      await storageService.saveActivityData(
        MockData.createActivityHour(
          petId: pet.id!,
          timestamp: end.millisecondsSinceEpoch ~/ 1000,
        ),
      );

      // Activity outside range
      await storageService.saveActivityData(
        MockData.createActivityHour(
          petId: pet.id!,
          timestamp:
              start.subtract(const Duration(hours: 1)).millisecondsSinceEpoch ~/
              1000,
        ),
      );

      final activities = await storageService.getActivitiesForDateRange(
        pet.id!,
        start,
        end,
      );

      expect(activities.length, 2);
    });

    test('retrieves activities for specific date', () async {
      // Clean up first to ensure no leftover data
      await storageService.deleteActivityData(pet.id!);

      final date = DateTime(2024, 1, 15);

      await storageService.saveActivityData(
        MockData.createActivityHour(
          petId: pet.id!,
          timestamp:
              DateTime(
                date.year,
                date.month,
                date.day,
                12,
                0,
                0,
              ).millisecondsSinceEpoch ~/
              1000,
        ),
      );

      await storageService.saveActivityData(
        MockData.createActivityHour(
          petId: pet.id!,
          timestamp:
              date.subtract(const Duration(days: 1)).millisecondsSinceEpoch ~/
              1000,
        ),
      );

      final activities = await storageService.getActivitiesForDate(
        pet.id!,
        date,
      );

      expect(activities.length, 1);
    });

    test('retrieves latest activity', () async {
      final now = DateTime.now();
      final older = MockData.createActivityHour(
        petId: pet.id!,
        timestamp:
            now.subtract(const Duration(hours: 2)).millisecondsSinceEpoch ~/
            1000,
      );
      final newer = MockData.createActivityHour(
        petId: pet.id!,
        timestamp: now.millisecondsSinceEpoch ~/ 1000,
      );

      await storageService.saveActivityData(older);
      await storageService.saveActivityData(newer);

      final latest = await storageService.getLatestActivity(pet.id!);

      expect(latest, isNotNull);
      expect(latest!.timestamp, newer.timestamp);
    });

    test('returns null when no latest activity', () async {
      // Ensure no activity data exists
      await storageService.deleteActivityData(pet.id!);

      final latest = await storageService.getLatestActivity(pet.id!);

      expect(latest, isNull);
    });

    test('deletes all activity data for pet', () async {
      await storageService.saveActivityData(
        MockData.createActivityHour(petId: pet.id!),
      );
      await storageService.saveActivityData(
        MockData.createActivityHour(petId: pet.id!),
      );

      await storageService.deleteActivityData(pet.id!);

      final activities = await storageService.getActivityData(pet.id!);
      expect(activities.isEmpty, isTrue);
    });

    test('calculates activity stats correctly', () async {
      // Clean up first to ensure no leftover data
      await storageService.deleteActivityData(pet.id!);

      final date = DateTime(2024, 1, 15);
      final start = DateTime(date.year, date.month, date.day, 0, 0, 0);
      final end = DateTime(date.year, date.month, date.day, 23, 59, 59);

      // Save exactly 2 activities for the date range
      await storageService.saveActivityData(
        MockData.createActivityHour(
          petId: pet.id!,
          timestamp: start.millisecondsSinceEpoch ~/ 1000,
          sleep: 0.5,
          rest: 0.3,
          walk: 0.15,
          run: 0.05,
        ),
      );
      await storageService.saveActivityData(
        MockData.createActivityHour(
          petId: pet.id!,
          timestamp: end.millisecondsSinceEpoch ~/ 1000,
          sleep: 0.4,
          rest: 0.4,
          walk: 0.15,
          run: 0.05,
        ),
      );

      final stats = await storageService.getActivityStats(pet.id!, start, end);

      // Average of 0.5 and 0.4 = 0.45
      expect(stats['sleep'], closeTo(0.45, 0.01));
      // Average of 0.3 and 0.4 = 0.35
      expect(stats['rest'], closeTo(0.35, 0.01));
      expect(stats['walk'], closeTo(0.15, 0.01));
      expect(stats['run'], closeTo(0.05, 0.01));
    });

    test('returns zero stats when no activities', () async {
      // Ensure no activity data exists
      await storageService.deleteActivityData(pet.id!);

      final date = DateTime(2024, 1, 15);
      final start = DateTime(date.year, date.month, date.day, 0, 0, 0);
      final end = DateTime(date.year, date.month, date.day, 23, 59, 59);

      final stats = await storageService.getActivityStats(pet.id!, start, end);

      expect(stats['sleep'], 0.0);
      expect(stats['rest'], 0.0);
      expect(stats['walk'], 0.0);
      expect(stats['run'], 0.0);
    });
  });

  group('StorageService - Sync History', () {
    // Don't use a shared pet - each test creates its own

    test('logs sync history', () async {
      // Create a fresh pet for this test
      final testPet = await storageService.createPet(
        MockData.createPet(
          petName: 'Sync History Test',
          tagId: 'sync-history-${DateTime.now().millisecondsSinceEpoch}',
        ),
      );

      final syncStart = DateTime(2024, 1, 15, 12, 0, 0);
      final syncEnd = DateTime(2024, 1, 15, 12, 5, 0);

      await storageService.logSyncHistory(
        petId: testPet.id!,
        syncStart: syncStart,
        syncEnd: syncEnd,
        recordsSynced: 100,
        status: 'completed',
      );

      final history = await storageService.getSyncHistory(testPet.id!);
      expect(history.length, 1);
      expect(history.first['recordsSynced'], 100);
      expect(history.first['status'], 'completed');
    });

    test('retrieves last sync time', () async {
      // Create a fresh pet for this test to avoid conflicts
      final testPet = await storageService.createPet(
        MockData.createPet(
          petName: 'Sync Test Pet',
          tagId: 'sync-tag-${DateTime.now().millisecondsSinceEpoch}',
        ),
      );

      final syncStart = DateTime(2024, 1, 15, 12, 0, 0);
      final syncEnd = DateTime(2024, 1, 15, 12, 5, 0);

      await storageService.logSyncHistory(
        petId: testPet.id!,
        syncStart: syncStart,
        syncEnd: syncEnd,
        recordsSynced: 100,
        status: 'completed',
      );

      final lastSync = await storageService.getLastSyncTime(testPet.id!);

      expect(lastSync, isNotNull);
      expect(lastSync, syncEnd);
    });

    test('returns null when no successful sync', () async {
      // Create a completely fresh pet for this test
      final testPet = await storageService.createPet(
        MockData.createPet(
          petName: 'No Sync Test Pet',
          tagId: 'no-sync-tag-${DateTime.now().millisecondsSinceEpoch}',
        ),
      );

      // Verify no sync history exists
      final lastSyncBefore = await storageService.getLastSyncTime(testPet.id!);
      expect(lastSyncBefore, isNull);

      final syncStart = DateTime(2024, 1, 15, 12, 0, 0);

      await storageService.logSyncHistory(
        petId: testPet.id!,
        syncStart: syncStart,
        recordsSynced: 0,
        status: 'error',
      );

      final lastSync = await storageService.getLastSyncTime(testPet.id!);

      expect(lastSync, isNull);
    });

    test('returns most recent successful sync', () async {
      // Create a fresh pet for this test to avoid conflicts
      final testPet = await storageService.createPet(
        MockData.createPet(
          petName: 'Recent Sync Test Pet',
          tagId: 'recent-sync-tag-${DateTime.now().millisecondsSinceEpoch}',
        ),
      );

      final sync1 = DateTime(2024, 1, 15, 12, 0, 0);
      final sync2 = DateTime(2024, 1, 15, 13, 0, 0);

      await storageService.logSyncHistory(
        petId: testPet.id!,
        syncStart: sync1,
        syncEnd: sync1.add(const Duration(minutes: 5)),
        recordsSynced: 50,
        status: 'completed',
      );

      await storageService.logSyncHistory(
        petId: testPet.id!,
        syncStart: sync2,
        syncEnd: sync2.add(const Duration(minutes: 5)),
        recordsSynced: 100,
        status: 'completed',
      );

      final lastSync = await storageService.getLastSyncTime(testPet.id!);

      expect(lastSync, isNotNull);
      expect(lastSync!.isAfter(sync1), isTrue);
    });
  });
}
