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

  /// Breed (e.g. Golden Retriever). Optional.
  final String? breed;

  /// Sex: 'male' or 'female'.
  final String? sex;

  /// Birth date for precise age calculation. Optional.
  final DateTime? birthDate;

  /// Age in years (user-provided, approximate). Used when birth date is unknown.
  final int? ageInYearsStored;

  /// Timestamp when the tag's accelerometer was last calibrated.
  final DateTime? calibratedAt;

  /// Whether the tag has been calibrated.
  bool get isCalibrated => calibratedAt != null;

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
    this.breed,
    this.sex,
    this.birthDate,
    this.ageInYearsStored,
    this.calibratedAt,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) : createdAt = createdAt ?? DateTime.now(),
       updatedAt = updatedAt ?? DateTime.now();

  /// Age in years. Uses [birthDate] when available (precise), else [ageInYearsStored].
  int? get ageInYears {
    if (birthDate != null) {
      final now = DateTime.now();
      var age = now.year - birthDate!.year;
      if (now.month < birthDate!.month ||
          (now.month == birthDate!.month && now.day < birthDate!.day)) {
        age--;
      }
      return age < 0 ? 0 : age;
    }
    return ageInYearsStored;
  }

  /// Serializes to database-compatible map.
  Map<String, dynamic> toMap() => {
    'id': id,
    'tagId': tagId,
    'petName': petName,
    'tagName': tagName,
    'imagePath': imagePath,
    'petType': petType,
    'breed': breed,
    'sex': sex,
    'birthDate': birthDate?.toIso8601String(),
    'ageInYearsStored': ageInYearsStored,
    'calibratedAt': calibratedAt?.toIso8601String(),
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
    breed: map['breed'] as String?,
    sex: map['sex'] as String?,
    birthDate: map['birthDate'] != null
        ? DateTime.parse(map['birthDate'] as String)
        : null,
    ageInYearsStored: map['ageInYearsStored'] as int?,
    calibratedAt: map['calibratedAt'] != null
        ? DateTime.parse(map['calibratedAt'] as String)
        : null,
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
    String? breed,
    String? sex,
    DateTime? birthDate,
    int? ageInYearsStored,
    DateTime? calibratedAt,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) => Pet(
    id: id ?? this.id,
    tagId: tagId ?? this.tagId,
    petName: petName ?? this.petName,
    tagName: tagName ?? this.tagName,
    imagePath: imagePath ?? this.imagePath,
    petType: petType ?? this.petType,
    breed: breed ?? this.breed,
    sex: sex ?? this.sex,
    birthDate: birthDate ?? this.birthDate,
    ageInYearsStored: ageInYearsStored ?? this.ageInYearsStored,
    calibratedAt: calibratedAt ?? this.calibratedAt,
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
    breed: json['breed'] as String?,
    sex: json['sex'] as String?,
    birthDate: json['birthDate'] != null
        ? DateTime.parse(json['birthDate'] as String)
        : null,
    ageInYearsStored: json['ageInYearsStored'] as int?,
    calibratedAt: json['calibratedAt'] != null
        ? DateTime.parse(json['calibratedAt'] as String)
        : null,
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
