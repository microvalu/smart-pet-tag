/// Data model representing a pet and its associated tracking tag.
///
/// Contains pet information (name, image) and BLE tag identifiers
/// used for activity tracking synchronization.
class Pet {
  /// Database primary key. Null for unsaved instances.
  final int? id;

  /// Unique BLE tag identifier (typically MAC address).
  final String tagId;

  /// User-defined pet name.
  final String petName;

  /// Display name of the BLE tag device.
  final String tagName;

  /// Local file path to pet profile image.
  final String? imagePath;

  /// Pet type: 'dog' or 'cat'.
  final String? petType;

  /// Sex: 'male' or 'female'.
  final String? sex;

  /// Record creation timestamp.
  final DateTime createdAt;

  /// Last modification timestamp.
  final DateTime updatedAt;

  /// Creates a [Pet] instance.
  ///
  /// Parameters [tagId], [petName], and [tagName] are required.
  /// Timestamps default to current time if not provided.
  Pet({
    required this.tagId,
    required this.petName,
    required this.tagName,
    this.id,
    this.imagePath,
    this.petType,
    this.sex,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) : createdAt = createdAt ?? DateTime.now(),
       updatedAt = updatedAt ?? DateTime.now();

  /// Serializes to database-compatible map.
  Map<String, dynamic> toMap() => {
    'id': id,
    'tagId': tagId,
    'petName': petName,
    'tagName': tagName,
    'imagePath': imagePath,
    'petType': petType,
    'sex': sex,
    'createdAt': createdAt.toIso8601String(),
    'updatedAt': updatedAt.toIso8601String(),
  };

  /// Deserializes from database map.
  factory Pet.fromMap(Map<String, dynamic> map) => Pet(
    id: map['id'] as int?,
    tagId: map['tagId'] as String,
    petName: map['petName'] as String,
    tagName: map['tagName'] as String,
    imagePath: map['imagePath'] as String?,
    petType: map['petType'] as String?,
    sex: map['sex'] as String?,
    createdAt: DateTime.parse(map['createdAt'] as String),
    updatedAt: DateTime.parse(map['updatedAt'] as String),
  );

  /// Creates a modified copy with specified field overrides.
  Pet copyWith({
    int? id,
    String? tagId,
    String? petName,
    String? tagName,
    String? imagePath,
    String? petType,
    String? sex,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) => Pet(
    id: id ?? this.id,
    tagId: tagId ?? this.tagId,
    petName: petName ?? this.petName,
    tagName: tagName ?? this.tagName,
    imagePath: imagePath ?? this.imagePath,
    petType: petType ?? this.petType,
    sex: sex ?? this.sex,
    createdAt: createdAt ?? this.createdAt,
    updatedAt: updatedAt ?? this.updatedAt,
  );

  /// Serializes to JSON for API communication.
  Map<String, dynamic> toJson() => toMap();

  /// Deserializes from JSON response.
  factory Pet.fromJson(Map<String, dynamic> json) => Pet(
    id: json['id'] as int?,
    tagId: json['tagId'] as String,
    petName: json['petName'] as String,
    tagName: json['tagName'] as String,
    imagePath: json['imagePath'] as String?,
    petType: json['petType'] as String?,
    sex: json['sex'] as String?,
    createdAt: json['createdAt'] != null
        ? DateTime.parse(json['createdAt'] as String)
        : null,
    updatedAt: json['updatedAt'] != null
        ? DateTime.parse(json['updatedAt'] as String)
        : null,
  );

  @override
  String toString() =>
      'Pet(id: $id, tagId: $tagId, petName: $petName, tagName: $tagName)';
}
