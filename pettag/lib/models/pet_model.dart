/// Model representing a pet and its associated tag.
///
/// Contains information about the pet (name, image) and the BLE tag
/// (tagId, tagName) that tracks its activity.
class Pet {
  /// Primary key from database. Null if not yet saved.
  final int? id;

  /// Unique identifier for the BLE tag (MAC address or device ID).
  final String tagId;

  /// Display name of the pet.
  final String petName;

  /// Display name of the tag device.
  final String tagName;

  /// Local file path to pet's image. Null if no image set.
  final String? imagePath;

  /// Timestamp when pet record was created.
  final DateTime createdAt;

  /// Timestamp when pet record was last updated.
  final DateTime updatedAt;

  /// Creates a [Pet] instance.
  ///
  /// [tagId] and [petName] are required. [createdAt] and [updatedAt]
  /// default to current time if not provided.
  Pet({
    this.id,
    required this.tagId,
    required this.petName,
    required this.tagName,
    this.imagePath,
    DateTime? createdAt,
    DateTime? updatedAt,
  })  : createdAt = createdAt ?? DateTime.now(),
        updatedAt = updatedAt ?? DateTime.now();

  /// Converts pet to Map for database storage.
  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'tagId': tagId,
      'petName': petName,
      'tagName': tagName,
      'imagePath': imagePath,
      'createdAt': createdAt.toIso8601String(),
      'updatedAt': updatedAt.toIso8601String(),
    };
  }

  /// Creates [Pet] from database Map.
  factory Pet.fromMap(Map<String, dynamic> map) {
    return Pet(
      id: map['id'] as int?,
      tagId: map['tagId'] as String,
      petName: map['petName'] as String,
      tagName: map['tagName'] as String,
      imagePath: map['imagePath'] as String?,
      createdAt: DateTime.parse(map['createdAt'] as String),
      updatedAt: DateTime.parse(map['updatedAt'] as String),
    );
  }

  /// Creates a copy of this pet with optionally updated fields.
  Pet copyWith({
    int? id,
    String? tagId,
    String? petName,
    String? tagName,
    String? imagePath,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) {
    return Pet(
      id: id ?? this.id,
      tagId: tagId ?? this.tagId,
      petName: petName ?? this.petName,
      tagName: tagName ?? this.tagName,
      imagePath: imagePath ?? this.imagePath,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  /// Converts pet to JSON for API/export.
  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'tagId': tagId,
      'petName': petName,
      'tagName': tagName,
      'imagePath': imagePath,
      'createdAt': createdAt.toIso8601String(),
      'updatedAt': updatedAt.toIso8601String(),
    };
  }

  /// Creates [Pet] from JSON.
  factory Pet.fromJson(Map<String, dynamic> json) {
    return Pet(
      id: json['id'] as int?,
      tagId: json['tagId'] as String,
      petName: json['petName'] as String,
      tagName: json['tagName'] as String,
      imagePath: json['imagePath'] as String?,
      createdAt: json['createdAt'] != null
          ? DateTime.parse(json['createdAt'] as String)
          : null,
      updatedAt: json['updatedAt'] != null
          ? DateTime.parse(json['updatedAt'] as String)
          : null,
    );
  }

  @override
  String toString() {
    return 'Pet(id: $id, tagId: $tagId, petName: $petName, tagName: $tagName)';
  }
}
