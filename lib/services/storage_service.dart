import 'package:sqflite/sqflite.dart';
import 'package:smart_pet_tag/config/app_config.dart';
import 'package:smart_pet_tag/database/database_helper.dart';
import 'package:smart_pet_tag/models/pet_model.dart';
import 'package:smart_pet_tag/models/activity_hour.dart';

/// Manages persistent storage for pets and activity data.
///
/// Provides CRUD operations for pet records, activity data management,
/// and sync history tracking using SQLite.
class StorageService {
  final DatabaseHelper _dbHelper = DatabaseHelper.instance;

  /// Initializes the database connection.
  Future<void> initDatabase() async {
    await _dbHelper.database;
  }

  /// Creates a new pet record.
  ///
  /// Returns the pet with its generated database ID.
  Future<Pet> createPet(Pet pet) async {
    final db = await _dbHelper.database;
    final id = await db.insert(
      'pets',
      pet.toMap(),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
    return pet.copyWith(id: id);
  }

  /// Retrieves a pet by database ID.
  ///
  /// Returns null if not found.
  Future<Pet?> getPet(int id) async {
    final db = await _dbHelper.database;
    final results = await db.query('pets', where: 'id = ?', whereArgs: [id]);
    return results.isEmpty ? null : Pet.fromMap(results.first);
  }

  /// Retrieves a pet by BLE tag ID.
  ///
  /// Returns null if not found.
  Future<Pet?> getPetByTagId(String tagId) async {
    final db = await _dbHelper.database;
    final results = await db.query(
      'pets',
      where: 'tagId = ?',
      whereArgs: [tagId],
    );
    return results.isEmpty ? null : Pet.fromMap(results.first);
  }

  /// Retrieves all pets ordered by name.
  Future<List<Pet>> getAllPets() async {
    final db = await _dbHelper.database;
    final results = await db.query('pets', orderBy: 'petName ASC');
    return results.map(Pet.fromMap).toList();
  }

  /// Updates an existing pet record.
  ///
  /// Returns the updated pet with new timestamp.
  Future<Pet> updatePet(Pet pet) async {
    final db = await _dbHelper.database;
    final updated = pet.copyWith(updatedAt: DateTime.now());
    await db.update(
      'pets',
      updated.toMap(),
      where: 'id = ?',
      whereArgs: [pet.id],
    );
    return updated;
  }

  /// Deletes a pet and all associated data.
  Future<void> deletePet(int id) async {
    final db = await _dbHelper.database;
    await db.delete('pets', where: 'id = ?', whereArgs: [id]);
  }

  /// Saves a single activity record.
  ///
  /// Replaces existing record with same pet ID and timestamp.
  Future<void> saveActivityData(ActivityHour activity) async {
    final db = await _dbHelper.database;
    await db.insert(
      'activity_data',
      activity.toMap(),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  /// Saves multiple activity records in a batch.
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

  /// Retrieves all activity data for a pet.
  ///
  /// Results are ordered by timestamp descending (newest first).
  Future<List<ActivityHour>> getActivityData(int petId) async {
    final db = await _dbHelper.database;
    final results = await db.query(
      'activity_data',
      where: 'petId = ?',
      whereArgs: [petId],
      orderBy: 'timestamp DESC',
    );
    return results.map(ActivityHour.fromMap).toList();
  }

  /// Retrieves activity data within a date range.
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

    final results = await db.query(
      'activity_data',
      where: 'petId = ? AND timestamp >= ? AND timestamp <= ?',
      whereArgs: [petId, startTimestamp, endTimestamp],
      orderBy: 'timestamp ASC',
    );
    return results.map(ActivityHour.fromMap).toList();
  }

  /// Retrieves activity data for a specific date.
  Future<List<ActivityHour>> getActivitiesForDate(
    int petId,
    DateTime date,
  ) async {
    final startOfDay = DateTime(date.year, date.month, date.day);
    final endOfDay = DateTime(date.year, date.month, date.day, 23, 59, 59);
    return getActivitiesForDateRange(petId, startOfDay, endOfDay);
  }

  /// Retrieves the most recent activity record.
  ///
  /// Returns null if no records exist.
  Future<ActivityHour?> getLatestActivity(int petId) async {
    final db = await _dbHelper.database;
    final results = await db.query(
      'activity_data',
      where: 'petId = ?',
      whereArgs: [petId],
      orderBy: 'timestamp DESC',
      limit: 1,
    );
    return results.isEmpty ? null : ActivityHour.fromMap(results.first);
  }

  /// Newest non-null battery sample for [petId] (by activity timestamp).
  Future<int?> getLatestBatteryMv(int petId) async {
    final db = await _dbHelper.database;
    final results = await db.query(
      'activity_data',
      columns: ['batteryMv'],
      where: 'petId = ? AND batteryMv IS NOT NULL',
      whereArgs: [petId],
      orderBy: 'timestamp DESC',
      limit: 1,
    );
    if (results.isEmpty) return null;
    return results.first['batteryMv'] as int?;
  }

  /// Deletes all activity data for a pet.
  Future<void> deleteActivityData(int petId) async {
    final db = await _dbHelper.database;
    await db.delete('activity_data', where: 'petId = ?', whereArgs: [petId]);
  }

  /// Logs a sync operation to history.
  ///
  /// Status should be 'completed', 'error', or 'cancelled'.
  ///
  /// [batteryMv] is the cell voltage at the moment of the sync, used by the
  /// battery detail screen to plot one point per sync. Derive it from the
  /// freshest available source on the call site (typically `BleService
  /// .latestBatteryPercent()` → `BatteryCurve.millivoltsFromPercent`).
  /// Pass `null` when battery isn't known (e.g. failed connect).
  Future<void> logSyncHistory({
    required int petId,
    required DateTime syncStart,
    required int recordsSynced,
    required String status,
    DateTime? syncEnd,
    int? batteryMv,
  }) async {
    final db = await _dbHelper.database;
    await db.insert('sync_history', {
      'petId': petId,
      'syncStart': syncStart.toIso8601String(),
      'syncEnd': syncEnd?.toIso8601String(),
      'recordsSynced': recordsSynced,
      'status': status,
      'batteryMv': batteryMv,
    });
  }

  /// Returns one `{time, mv}` record per **completed** sync that captured a
  /// battery value, ordered chronologically (oldest first). Drives the
  /// battery decay chart on [BatteryDetailScreen] — one point per sync,
  /// not per hour record.
  Future<List<Map<String, dynamic>>> getSyncBatterySamples(int petId) async {
    final db = await _dbHelper.database;
    final rows = await db.query(
      'sync_history',
      columns: ['syncEnd', 'syncStart', 'batteryMv'],
      where: 'petId = ? AND status = ? AND batteryMv IS NOT NULL',
      whereArgs: [petId, 'completed'],
      orderBy: 'syncStart ASC',
    );
    return rows;
  }

  /// Retrieves sync history for a pet.
  ///
  /// Limited to [DatabaseConfig.maxSyncHistoryRecords] most recent entries.
  Future<List<Map<String, dynamic>>> getSyncHistory(int petId) async {
    final db = await _dbHelper.database;
    return db.query(
      'sync_history',
      where: 'petId = ?',
      whereArgs: [petId],
      orderBy: 'syncStart DESC',
      limit: DatabaseConfig.maxSyncHistoryRecords,
    );
  }

  /// Returns timestamp of last successful sync.
  ///
  /// Returns null if no successful sync exists.
  Future<DateTime?> getLastSyncTime(int petId) async {
    final db = await _dbHelper.database;
    final results = await db.query(
      'sync_history',
      where: 'petId = ? AND status = ?',
      whereArgs: [petId, 'completed'],
      orderBy: 'syncStart DESC',
      limit: 1,
    );

    if (results.isEmpty) return null;
    return DateTime.parse(results.first['syncEnd'] as String);
  }

  /// MLP activity stats over a date range.
  ///
  /// Returns map with `activeFraction` / `restFraction` (mean over hours),
  /// `activeSec` / `restSec` (totals), `activityIndex` (mean), and
  /// `avgTemperature` / `latestBatteryMv`.
  Future<Map<String, dynamic>> getActivityStats(
    int petId,
    DateTime startDate,
    DateTime endDate,
  ) async {
    final activities = await getActivitiesForDateRange(
      petId,
      startDate,
      endDate,
    );

    if (activities.isEmpty) {
      return {
        'activeFraction': 0.0,
        'restFraction': 0.0,
        'activeSec': 0,
        'restSec': 0,
        'totalSec': 0,
        'activityIndex': 0,
        'avgTemperature': null,
        'latestBatteryMv': null,
      };
    }

    double sumActiveFrac = 0;
    double sumRestFrac = 0;
    int totalActive = 0;
    int totalRest = 0;
    int totalSec = 0;
    int sumIndex = 0;
    double tempSum = 0;
    int tempCount = 0;
    int? latestBatteryMv;

    for (final a in activities) {
      sumActiveFrac += a.activeFraction;
      sumRestFrac += a.restFraction;
      totalActive += a.activeSec;
      totalRest += a.restSec;
      totalSec += a.totalSec;
      sumIndex += a.activityIndex;
      if (a.temperature != null) {
        tempSum += a.temperature!.toDouble();
        tempCount++;
      }
      if (a.batteryMv != null) {
        latestBatteryMv = a.batteryMv;
      }
    }

    final n = activities.length;
    return {
      'activeFraction': sumActiveFrac / n,
      'restFraction': sumRestFrac / n,
      'activeSec': totalActive,
      'restSec': totalRest,
      'totalSec': totalSec,
      'activityIndex': (sumIndex / n).round(),
      'avgTemperature': tempCount > 0 ? tempSum / tempCount : null,
      'latestBatteryMv': latestBatteryMv,
    };
  }

  /// Checks if a pet exists with the given tag ID.
  Future<bool> petExists(String tagId) async {
    final pet = await getPetByTagId(tagId);
    return pet != null;
  }

  /// Closes the database connection.
  Future<void> close() async {
    await _dbHelper.close();
  }
}
