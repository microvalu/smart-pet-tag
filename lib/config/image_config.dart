/// Image handling configuration.
abstract final class ImageConfig {
  /// Maximum width for resized pet images in pixels.
  static const int maxWidth = 800;

  /// Maximum height for resized pet images in pixels.
  static const int maxHeight = 800;

  /// JPEG compression quality (0-100).
  static const int quality = 85;

  /// Directory name for storing pet images.
  static const String storageDirectory = 'pet_images';
}
