import 'dart:io';
import 'package:flutter/material.dart';
import 'package:smart_pet_tag/config/app_config.dart';
import 'package:smart_pet_tag/theme/app_theme.dart';
import 'package:image_picker/image_picker.dart';

/// Shows a bottom sheet with options to pick an image from gallery or camera.
/// Calls [onImagePicked] with the selected [XFile] when user chooses.
void showPetImageOptions(
  BuildContext context, {
  required void Function(XFile) onImagePicked,
}) {
  showModalBottomSheet<void>(
    context: context,
    builder: (context) => SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ListTile(
            leading: const Icon(Icons.photo_library, color: AppColors.primary),
            title: const Text('Choose from Gallery'),
            onTap: () async {
              Navigator.pop(context);
              final picker = ImagePicker();
              final image = await picker.pickImage(
                source: ImageSource.gallery,
                maxWidth: 800,
                maxHeight: 800,
                imageQuality: 85,
              );
              if (image != null) onImagePicked(image);
            },
          ),
          ListTile(
            leading: const Icon(Icons.camera_alt, color: AppColors.primary),
            title: const Text('Take Photo'),
            onTap: () async {
              Navigator.pop(context);
              final picker = ImagePicker();
              final image = await picker.pickImage(
                source: ImageSource.camera,
                maxWidth: 800,
                maxHeight: 800,
                imageQuality: 85,
              );
              if (image != null) onImagePicked(image);
            },
          ),
        ],
      ),
    ),
  );
}

/// Displays a circular avatar for pet profile with optional image.
/// Tapping shows image picker options.
class PetImagePicker extends StatelessWidget {
  final String? initialImagePath;
  final XFile? selectedImage;
  final String fallbackLetter;
  final void Function(XFile) onImagePicked;

  const PetImagePicker({
    required this.onImagePicked,
    this.initialImagePath,
    this.selectedImage,
    this.fallbackLetter = '?',
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    final hasSelectedImage = selectedImage != null;
    final hasExistingImage =
        initialImagePath != null &&
        initialImagePath!.isNotEmpty &&
        File(initialImagePath!).existsSync();

    return GestureDetector(
      onTap: () => showPetImageOptions(context, onImagePicked: onImagePicked),
      child: Stack(
        children: [
          CircleAvatar(
            radius: 50,
            backgroundColor: AppColors.primaryLight,
            backgroundImage: hasSelectedImage
                ? FileImage(File(selectedImage!.path))
                : (hasExistingImage
                      ? FileImage(File(initialImagePath!))
                      : null),
            child: !hasSelectedImage && !hasExistingImage
                ? (fallbackLetter.isNotEmpty && fallbackLetter != '?'
                      ? Text(
                          fallbackLetter,
                          style: AppTextStyles.metric.copyWith(
                            color: AppColors.primary,
                          ),
                        )
                      : const Icon(
                          Icons.add_a_photo,
                          size: UiConfig.iconXLarge,
                          color: AppColors.primary,
                        ))
                : null,
          ),
          Positioned(
            right: 0,
            bottom: 0,
            child: Container(
              padding: const EdgeInsets.all(UiConfig.paddingSlim),
              decoration: const BoxDecoration(
                color: AppColors.primary,
                shape: BoxShape.circle,
              ),
              child: const Icon(
                Icons.camera_alt,
                size: UiConfig.iconSmall,
                color: Colors.white,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
