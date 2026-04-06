import 'package:smart_pet_tag/models/pet_model.dart';
import 'package:smart_pet_tag/models/activity_hour.dart';

/// Factory class for creating mock data in tests.
class MockData {
  MockData._();

  /// Creates a mock [Pet] with optional overrides.
  static Pet createPet({
    int? id,
    String? tagId,
    String? petName,
    String? tagName,
    String? imagePath,
    String? breed,
    DateTime? birthDate,
    int? ageInYearsStored,
  }) {
    return Pet(
      id: id,
      tagId: tagId ?? 'test-tag-001',
      petName: petName ?? 'Test Pet',
      tagName: tagName ?? 'Tag-001',
      imagePath: imagePath,
      breed: breed,
      birthDate: birthDate,
      ageInYearsStored: ageInYearsStored,
    );
  }

  /// Creates a mock [ActivityHour] with optional overrides.
  ///
  /// Prefer [sleepSec]/[restSec]/[walkSec]/[runSec] (0–3600). If any of
  /// [sleep]/[rest]/[walk]/[run] (0.0–1.0 fractions) is non-null, those are
  /// used instead (with defaults for omitted fraction fields).
  static ActivityHour createActivityHour({
    int? id,
    int? petId,
    int? timestamp,
    int? sleepSec,
    int? restSec,
    int? walkSec,
    int? runSec,
    double? sleep,
    double? rest,
    double? walk,
    double? run,
  }) {
    final now = DateTime.now();
    final hourStart = DateTime(now.year, now.month, now.day, now.hour);
    final timestampValue =
        timestamp ?? (hourStart.millisecondsSinceEpoch ~/ 1000);

    if (sleep != null || rest != null || walk != null || run != null) {
      return ActivityHour(
        id: id,
        petId: petId ?? 1,
        timestamp: timestampValue,
        sleepSec: ((sleep ?? 0.5) * 3600).round(),
        restSec: ((rest ?? 0.3) * 3600).round(),
        walkSec: ((walk ?? 0.15) * 3600).round(),
        runSec: ((run ?? 0.05) * 3600).round(),
      );
    }

    return ActivityHour(
      id: id,
      petId: petId ?? 1,
      timestamp: timestampValue,
      sleepSec: sleepSec ?? 1800,
      restSec: restSec ?? 1080,
      walkSec: walkSec ?? 540,
      runSec: runSec ?? 180,
    );
  }

  /// Creates a list of mock [ActivityHour] for a day.
  static List<ActivityHour> createDailyActivities({
    required int petId,
    required DateTime date,
    int hours = 24,
  }) {
    final activities = <ActivityHour>[];
    for (int hour = 0; hour < hours; hour++) {
      final hourStart = DateTime(date.year, date.month, date.day, hour);
      final timestamp = hourStart.millisecondsSinceEpoch ~/ 1000;

      activities.add(
        createActivityHour(
          petId: petId,
          timestamp: timestamp,
          sleepSec: hour >= 22 || hour < 6 ? 2880 : 720,
          restSec: hour >= 6 && hour < 22 ? 1800 : 360,
          walkSec: hour >= 8 && hour < 20 ? 720 : 180,
          runSec: hour >= 10 && hour < 18 ? 360 : 180,
        ),
      );
    }
    return activities;
  }
}
