import 'dart:io';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:image_picker/image_picker.dart';

/// Saves a pet profile image to the app documents directory.
///
/// Returns the permanent file path, or null on failure.
/// Uses [petId] in the filename for uniqueness.
Future<String?> savePetImagePermanently(XFile image, int petId) async {
  final appDir = await getApplicationDocumentsDirectory();
  final imagesDir = Directory(p.join(appDir.path, 'pet_images'));
  if (!await imagesDir.exists()) {
    await imagesDir.create(recursive: true);
  }
  final ext = p.extension(image.name);
  final extension = ext.isNotEmpty ? ext : p.extension(image.path);
  final fileName =
      'pet_${petId}_${DateTime.now().millisecondsSinceEpoch}${extension.isEmpty ? '.jpg' : extension}';
  final permanentPath = p.join(imagesDir.path, fileName);
  final bytes = await image.readAsBytes();
  await File(permanentPath).writeAsBytes(bytes);
  return permanentPath;
}
