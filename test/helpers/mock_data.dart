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

  /// Creates a mock [ActivityHour] using the MLP (active/rest) model.
  ///
  /// Prefer integer seconds. If [active]/[rest] (0.0–1.0 fractions) is
  /// non-null, those are used instead.
  static ActivityHour createActivityHour({
    int? id,
    int? petId,
    int? timestamp,
    int? activeSec,
    int? restSec,
    int? totalSec,
    int? activityIndex,
    double? active,
    double? rest,
  }) {
    final now = DateTime.now();
    final hourStart = DateTime(now.year, now.month, now.day, now.hour);
    final timestampValue =
        timestamp ?? (hourStart.millisecondsSinceEpoch ~/ 1000);

    int aSec;
    int rSec;
    if (active != null || rest != null) {
      aSec = ((active ?? 0.2) * 3600).round();
      rSec = ((rest ?? 0.8) * 3600).round();
    } else {
      aSec = activeSec ?? 720;
      rSec = restSec ?? 2880;
    }

    final tSec = totalSec ?? (aSec + rSec);
    final idx =
        activityIndex ??
        (tSec > 0 ? ((aSec * 100 + tSec ~/ 2) ~/ tSec).clamp(0, 100) : 0);

    return ActivityHour(
      id: id,
      petId: petId ?? 1,
      timestamp: timestampValue,
      activeSec: aSec,
      restSec: rSec,
      totalSec: tSec,
      activityIndex: idx,
    );
  }

  /// Creates a list of mock [ActivityHour] for a day.
  ///
  /// Daytime hours (6..22) lean active; nighttime hours lean rest.
  static List<ActivityHour> createDailyActivities({
    required int petId,
    required DateTime date,
    int hours = 24,
  }) {
    final activities = <ActivityHour>[];
    for (int hour = 0; hour < hours; hour++) {
      final hourStart = DateTime(date.year, date.month, date.day, hour);
      final timestamp = hourStart.millisecondsSinceEpoch ~/ 1000;

      final isDay = hour >= 6 && hour < 22;
      final activeSec = isDay ? 1080 : 360; // 18m busy day, 6m at night
      final restSec = isDay ? 2520 : 3240;

      activities.add(
        createActivityHour(
          petId: petId,
          timestamp: timestamp,
          activeSec: activeSec,
          restSec: restSec,
        ),
      );
    }
    return activities;
  }
}
