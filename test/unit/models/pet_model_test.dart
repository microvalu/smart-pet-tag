import 'package:flutter_test/flutter_test.dart';
import 'package:smart_pet_tag/models/pet_model.dart';
import '../../helpers/mock_data.dart';

void main() {
  group('Pet Model', () {
    test('creates pet with required fields', () {
      final pet = Pet(
        tagId: 'tag-001',
        petName: 'Fluffy',
        tagName: 'Tag-001',
      );

      expect(pet.tagId, 'tag-001');
      expect(pet.petName, 'Fluffy');
      expect(pet.tagName, 'Tag-001');
      expect(pet.id, isNull);
      expect(pet.imagePath, isNull);
      expect(pet.createdAt, isNotNull);
      expect(pet.updatedAt, isNotNull);
    });

    test('creates pet with all fields', () {
      final createdAt = DateTime(2024, 1, 1);
      final updatedAt = DateTime(2024, 1, 2);

      final pet = Pet(
        id: 1,
        tagId: 'tag-001',
        petName: 'Fluffy',
        tagName: 'Tag-001',
        imagePath: '/path/to/image.jpg',
        createdAt: createdAt,
        updatedAt: updatedAt,
      );

      expect(pet.id, 1);
      expect(pet.tagId, 'tag-001');
      expect(pet.petName, 'Fluffy');
      expect(pet.tagName, 'Tag-001');
      expect(pet.imagePath, '/path/to/image.jpg');
      expect(pet.createdAt, createdAt);
      expect(pet.updatedAt, updatedAt);
    });

    test('defaults timestamps to current time', () {
      final before = DateTime.now();
      final pet = Pet(
        tagId: 'tag-001',
        petName: 'Fluffy',
        tagName: 'Tag-001',
      );
      final after = DateTime.now();

      expect(pet.createdAt.isAfter(before.subtract(const Duration(seconds: 1))),
          isTrue);
      expect(pet.createdAt.isBefore(after.add(const Duration(seconds: 1))),
          isTrue);
      expect(pet.updatedAt.isAfter(before.subtract(const Duration(seconds: 1))),
          isTrue);
      expect(pet.updatedAt.isBefore(after.add(const Duration(seconds: 1))),
          isTrue);
    });

    test('serializes to map correctly', () {
      final createdAt = DateTime(2024, 1, 1, 12, 0, 0);
      final updatedAt = DateTime(2024, 1, 2, 12, 0, 0);

      final pet = Pet(
        id: 1,
        tagId: 'tag-001',
        petName: 'Fluffy',
        tagName: 'Tag-001',
        imagePath: '/path/to/image.jpg',
        createdAt: createdAt,
        updatedAt: updatedAt,
      );

      final map = pet.toMap();

      expect(map['id'], 1);
      expect(map['tagId'], 'tag-001');
      expect(map['petName'], 'Fluffy');
      expect(map['tagName'], 'Tag-001');
      expect(map['imagePath'], '/path/to/image.jpg');
      expect(map['createdAt'], createdAt.toIso8601String());
      expect(map['updatedAt'], updatedAt.toIso8601String());
    });

    test('deserializes from map correctly', () {
      final createdAt = DateTime(2024, 1, 1, 12, 0, 0);
      final updatedAt = DateTime(2024, 1, 2, 12, 0, 0);

      final map = {
        'id': 1,
        'tagId': 'tag-001',
        'petName': 'Fluffy',
        'tagName': 'Tag-001',
        'imagePath': '/path/to/image.jpg',
        'createdAt': createdAt.toIso8601String(),
        'updatedAt': updatedAt.toIso8601String(),
      };

      final pet = Pet.fromMap(map);

      expect(pet.id, 1);
      expect(pet.tagId, 'tag-001');
      expect(pet.petName, 'Fluffy');
      expect(pet.tagName, 'Tag-001');
      expect(pet.imagePath, '/path/to/image.jpg');
      expect(pet.createdAt, createdAt);
      expect(pet.updatedAt, updatedAt);
    });

    test('deserializes from map with null imagePath', () {
      final createdAt = DateTime(2024, 1, 1, 12, 0, 0);
      final updatedAt = DateTime(2024, 1, 2, 12, 0, 0);

      final map = {
        'id': 1,
        'tagId': 'tag-001',
        'petName': 'Fluffy',
        'tagName': 'Tag-001',
        'imagePath': null,
        'createdAt': createdAt.toIso8601String(),
        'updatedAt': updatedAt.toIso8601String(),
      };

      final pet = Pet.fromMap(map);

      expect(pet.id, 1);
      expect(pet.imagePath, isNull);
    });

    test('serializes to JSON correctly', () {
      final pet = MockData.createPet();
      final json = pet.toJson();

      expect(json, isA<Map<String, dynamic>>());
      expect(json['tagId'], pet.tagId);
      expect(json['petName'], pet.petName);
    });

    test('deserializes from JSON correctly', () {
      final createdAt = DateTime(2024, 1, 1, 12, 0, 0);
      final updatedAt = DateTime(2024, 1, 2, 12, 0, 0);

      final json = {
        'id': 1,
        'tagId': 'tag-001',
        'petName': 'Fluffy',
        'tagName': 'Tag-001',
        'imagePath': '/path/to/image.jpg',
        'createdAt': createdAt.toIso8601String(),
        'updatedAt': updatedAt.toIso8601String(),
      };

      final pet = Pet.fromJson(json);

      expect(pet.id, 1);
      expect(pet.tagId, 'tag-001');
      expect(pet.petName, 'Fluffy');
    });

    test('deserializes from JSON with null timestamps', () {
      final json = {
        'id': 1,
        'tagId': 'tag-001',
        'petName': 'Fluffy',
        'tagName': 'Tag-001',
        'imagePath': null,
        'createdAt': null,
        'updatedAt': null,
      };

      final pet = Pet.fromJson(json);

      expect(pet.id, 1);
      expect(pet.createdAt, isNotNull);
      expect(pet.updatedAt, isNotNull);
    });

    test('copyWith creates new instance with updated fields', () {
      final original = MockData.createPet(
        id: 1,
        petName: 'Fluffy',
        tagId: 'tag-001',
      );

      final updated = original.copyWith(
        petName: 'Fluffy Jr',
        imagePath: '/new/path.jpg',
      );

      expect(updated.id, original.id);
      expect(updated.tagId, original.tagId);
      expect(updated.petName, 'Fluffy Jr');
      expect(updated.tagName, original.tagName);
      expect(updated.imagePath, '/new/path.jpg');
      expect(updated.createdAt, original.createdAt);
      expect(updated.updatedAt, original.updatedAt);
    });

    test('copyWith preserves original values when null provided', () {
      final original = MockData.createPet(
        id: 1,
        petName: 'Fluffy',
        imagePath: '/path.jpg',
      );

      final updated = original.copyWith(
        petName: null,
        imagePath: null,
      );

      expect(updated.petName, original.petName);
      expect(updated.imagePath, original.imagePath);
    });

    test('toString returns formatted string', () {
      final pet = MockData.createPet(
        id: 1,
        petName: 'Fluffy',
        tagId: 'tag-001',
      );

      final str = pet.toString();

      expect(str, contains('Pet'));
      expect(str, contains('id: 1'));
      expect(str, contains('tagId: tag-001'));
      expect(str, contains('petName: Fluffy'));
    });
  });
}
