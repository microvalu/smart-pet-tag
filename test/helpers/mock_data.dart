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
  static ActivityHour createActivityHour({
    int? id,
    int? petId,
    int? timestamp,
    double? sleep,
    double? rest,
    double? walk,
    double? run,
  }) {
    final now = DateTime.now();
    final hourStart = DateTime(now.year, now.month, now.day, now.hour);
    final timestampValue =
        timestamp ?? (hourStart.millisecondsSinceEpoch ~/ 1000);

    return ActivityHour(
      id: id,
      petId: petId ?? 1,
      timestamp: timestampValue,
      sleep: sleep ?? 0.5,
      rest: rest ?? 0.3,
      walk: walk ?? 0.15,
      run: run ?? 0.05,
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
          sleep: hour >= 22 || hour < 6 ? 0.8 : 0.2,
          rest: hour >= 6 && hour < 22 ? 0.5 : 0.1,
          walk: hour >= 8 && hour < 20 ? 0.2 : 0.05,
          run: hour >= 10 && hour < 18 ? 0.1 : 0.05,
        ),
      );
    }
    return activities;
  }
}
