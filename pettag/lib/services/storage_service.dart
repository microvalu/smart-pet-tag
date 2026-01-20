import 'package:sqflite/sqflite.dart';
import '../database/database_helper.dart';
import '../models/pet_model.dart';
import '../models/activity_hour.dart';

/// Service managing all database operations for pets and activity data.
///
/// Provides CRUD operations for pets, activity data storage/retrieval,
/// and sync history tracking.
class StorageService {
  final DatabaseHelper _dbHelper = DatabaseHelper.instance;

  /// Initializes database connection.
  Future<void> initDatabase() async {
    await _dbHelper.database;
  }

  /// Creates a new pet record.
  ///
  /// Returns the pet with the generated [id] from the database.
  Future<Pet> createPet(Pet pet) async {
    final db = await _dbHelper.database;
    final id = await db.insert(
      'pets',
      pet.toMap(),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
    return pet.copyWith(id: id);
  }

  /// Retrieves pet by [id]. Returns null if not found.
  Future<Pet?> getPet(int id) async {
    final db = await _dbHelper.database;
    final maps = await db.query(
      'pets',
      where: 'id = ?',
      whereArgs: [id],
    );

    if (maps.isEmpty) return null;
    return Pet.fromMap(maps.first);
  }

  /// Retrieves pet by [tagId] (device MAC address). Returns null if not found.
  Future<Pet?> getPetByTagId(String tagId) async {
    final db = await _dbHelper.database;
    final maps = await db.query(
      'pets',
      where: 'tagId = ?',
      whereArgs: [tagId],
    );

    if (maps.isEmpty) return null;
    return Pet.fromMap(maps.first);
  }

  /// Retrieves all pets, ordered by name ascending.
  Future<List<Pet>> getAllPets() async {
    final db = await _dbHelper.database;
    final maps = await db.query(
      'pets',
      orderBy: 'petName ASC',
    );

    return maps.map((map) => Pet.fromMap(map)).toList();
  }

  /// Updates existing pet record. Updates [updatedAt] timestamp.
  Future<Pet> updatePet(Pet pet) async {
    final db = await _dbHelper.database;
    final updatedPet = pet.copyWith(updatedAt: DateTime.now());
    await db.update(
      'pets',
      updatedPet.toMap(),
      where: 'id = ?',
      whereArgs: [pet.id],
    );
    return updatedPet;
  }

  /// Deletes pet and cascades deletion to related activity_data and sync_history.
  Future<void> deletePet(int id) async {
    final db = await _dbHelper.database;
    await db.delete(
      'pets',
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  /// Saves a single activity hour record.
  ///
  /// Replaces existing record if one exists with same [petId] and [timestamp].
  Future<void> saveActivityData(ActivityHour activity) async {
    final db = await _dbHelper.database;
    await db.insert(
      'activity_data',
      activity.toMap(),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  /// Saves multiple activity hours in a single batch transaction.
  Future<void> saveActivityDataBatch(List<ActivityHour> activities) async {
    final db = await _dbHelper.database;
    final batch = db.batch();

    for (final activity in activities) {
      batch.insert(
        'activity_data',
        activity.toMap(),
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    }

    await batch.commit(noResult: true);
  }

  /// Retrieves all activity data for a pet, ordered by timestamp descending.
  Future<List<ActivityHour>> getActivityData(int petId) async {
    final db = await _dbHelper.database;
    final maps = await db.query(
      'activity_data',
      where: 'petId = ?',
      whereArgs: [petId],
      orderBy: 'timestamp DESC',
    );

    return maps.map((map) => ActivityHour.fromMap(map)).toList();
  }

  /// Retrieves activity data within [startDate] and [endDate] range.
  ///
  /// Results are ordered by timestamp ascending.
  Future<List<ActivityHour>> getActivitiesForDateRange(
    int petId,
    DateTime startDate,
    DateTime endDate,
  ) async {
    final db = await _dbHelper.database;
    final startTimestamp = startDate.millisecondsSinceEpoch ~/ 1000;
    final endTimestamp = endDate.millisecondsSinceEpoch ~/ 1000;

    final maps = await db.query(
      'activity_data',
      where: 'petId = ? AND timestamp >= ? AND timestamp <= ?',
      whereArgs: [petId, startTimestamp, endTimestamp],
      orderBy: 'timestamp ASC',
    );

    return maps.map((map) => ActivityHour.fromMap(map)).toList();
  }

  /// Retrieves activity data for a specific [date] (entire day).
  Future<List<ActivityHour>> getActivitiesForDate(int petId, DateTime date) async {
    final startOfDay = DateTime(date.year, date.month, date.day);
    final endOfDay = DateTime(date.year, date.month, date.day, 23, 59, 59);
    return getActivitiesForDateRange(petId, startOfDay, endOfDay);
  }

  /// Retrieves the most recent activity record for a pet. Returns null if none.
  Future<ActivityHour?> getLatestActivity(int petId) async {
    final db = await _dbHelper.database;
    final maps = await db.query(
      'activity_data',
      where: 'petId = ?',
      whereArgs: [petId],
      orderBy: 'timestamp DESC',
      limit: 1,
    );

    if (maps.isEmpty) return null;
    return ActivityHour.fromMap(maps.first);
  }

  /// Deletes all activity data for a pet.
  Future<void> deleteActivityData(int petId) async {
    final db = await _dbHelper.database;
    await db.delete(
      'activity_data',
      where: 'petId = ?',
      whereArgs: [petId],
    );
  }

  /// Logs a sync operation to history.
  ///
  /// [status] should be one of: 'completed', 'error', 'cancelled'.
  Future<void> logSyncHistory({
    required int petId,
    required DateTime syncStart,
    DateTime? syncEnd,
    required int recordsSynced,
    required String status,
  }) async {
    final db = await _dbHelper.database;
    await db.insert(
      'sync_history',
      {
        'petId': petId,
        'syncStart': syncStart.toIso8601String(),
        'syncEnd': syncEnd?.toIso8601String(),
        'recordsSynced': recordsSynced,
        'status': status,
      },
    );
  }

  /// Retrieves sync history for a pet, limited to last 50 records.
  Future<List<Map<String, dynamic>>> getSyncHistory(int petId) async {
    final db = await _dbHelper.database;
    return await db.query(
      'sync_history',
      where: 'petId = ?',
      whereArgs: [petId],
      orderBy: 'syncStart DESC',
      limit: 50,
    );
  }

  /// Retrieves the timestamp of the last successful sync for a pet.
  ///
  /// Returns null if no completed sync exists.
  Future<DateTime?> getLastSyncTime(int petId) async {
    final db = await _dbHelper.database;
    final maps = await db.query(
      'sync_history',
      where: 'petId = ? AND status = ?',
      whereArgs: [petId, 'completed'],
      orderBy: 'syncStart DESC',
      limit: 1,
    );

    if (maps.isEmpty) return null;
    return DateTime.parse(maps.first['syncEnd'] as String);
  }

  /// Calculates average activity statistics for a date range.
  ///
  /// Returns a map with keys 'sleep', 'rest', 'walk', 'run' containing
  /// average percentages (0.0-1.0). Returns zeros if no data exists.
  Future<Map<String, double>> getActivityStats(
    int petId,
    DateTime startDate,
    DateTime endDate,
  ) async {
    final activities = await getActivitiesForDateRange(petId, startDate, endDate);

    if (activities.isEmpty) {
      return {'sleep': 0.0, 'rest': 0.0, 'walk': 0.0, 'run': 0.0};
    }

    double totalSleep = 0.0;
    double totalRest = 0.0;
    double totalWalk = 0.0;
    double totalRun = 0.0;

    for (final activity in activities) {
      totalSleep += activity.sleep;
      totalRest += activity.rest;
      totalWalk += activity.walk;
      totalRun += activity.run;
    }

    final count = activities.length;
    return {
      'sleep': totalSleep / count,
      'rest': totalRest / count,
      'walk': totalWalk / count,
      'run': totalRun / count,
    };
  }

  /// Checks if a pet exists with the given [tagId].
  Future<bool> petExists(String tagId) async {
    final pet = await getPetByTagId(tagId);
    return pet != null;
  }

  /// Closes database connection.
  Future<void> close() async {
    await _dbHelper.close();
  }
}
