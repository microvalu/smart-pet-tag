/// Age validation for pet age input (0–25 years).
abstract final class AgeValidator {
  static const int minAge = 0;
  static const int maxAge = 25;

  /// Parses and validates age string. Returns age (0–25) or null if invalid.
  static int? parse(String text) {
    final trimmed = text.trim();
    if (trimmed.isEmpty) return null;
    final age = int.tryParse(trimmed);
    if (age == null || age < minAge || age > maxAge) return null;
    return age;
  }

  /// Returns true if the string represents a valid age.
  static bool isValid(String text) => parse(text) != null;
}
