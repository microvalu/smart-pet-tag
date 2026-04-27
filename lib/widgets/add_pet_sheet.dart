import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:smart_pet_tag/config/app_config.dart';
import 'package:smart_pet_tag/models/pet_model.dart';
import 'package:smart_pet_tag/services/storage_service.dart';
import 'package:smart_pet_tag/theme/app_theme.dart';
import 'package:smart_pet_tag/utils/age_validator.dart';
import 'package:smart_pet_tag/utils/pet_image_utils.dart';
import 'package:smart_pet_tag/widgets/app_snackbars.dart';
import 'package:smart_pet_tag/widgets/pet_image_picker.dart';
import 'package:smart_pet_tag/widgets/pet_type_chip.dart';

/// Bottom sheet for setting up a new pet when adding a tag.
class AddPetSheet extends StatefulWidget {
  final String tagId;
  final String tagName;
  final StorageService storageService;

  const AddPetSheet({
    required this.tagId,
    required this.tagName,
    required this.storageService,
    super.key,
  });

  @override
  State<AddPetSheet> createState() => _AddPetSheetState();
}

class _AddPetSheetState extends State<AddPetSheet> {
  late TextEditingController _nameController;
  late TextEditingController _ageController;
  late FocusNode _nameFocusNode;
  late FocusNode _ageFocusNode;
  final _nameFieldKey = GlobalKey();
  final _ageFieldKey = GlobalKey();
  String _petType = 'dog';
  String _sex = 'male';
  XFile? _selectedImage;
  bool _isSaving = false;
  bool _nameError = false;
  bool _ageError = false;

  @override
  void initState() {
    super.initState();
    _nameController = TextEditingController();
    _ageController = TextEditingController();
    _nameFocusNode = FocusNode();
    _ageFocusNode = FocusNode();
    _nameFocusNode.addListener(_scrollToFieldWhenFocused);
    _ageFocusNode.addListener(_scrollToFieldWhenFocused);
  }

  void _scrollToFieldWhenFocused() {
    final key = _nameFocusNode.hasFocus ? _nameFieldKey : _ageFieldKey;
    if ((_nameFocusNode.hasFocus || _ageFocusNode.hasFocus) &&
        key.currentContext != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        Scrollable.ensureVisible(
          key.currentContext!,
          alignment: 0.5,
          duration: const Duration(milliseconds: 200),
        );
      });
    }
  }

  @override
  void dispose() {
    _nameFocusNode.removeListener(_scrollToFieldWhenFocused);
    _ageFocusNode.removeListener(_scrollToFieldWhenFocused);
    _nameFocusNode.dispose();
    _ageFocusNode.dispose();
    _nameController.dispose();
    _ageController.dispose();
    super.dispose();
  }

  void _scrollToField(GlobalKey key) {
    if (key.currentContext == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      Scrollable.ensureVisible(
        key.currentContext!,
        alignment: 0.3,
        duration: const Duration(milliseconds: 300),
      );
    });
  }

  Future<void> _save() async {
    final name = _nameController.text.trim();
    final age = AgeValidator.parse(_ageController.text);
    bool hasError = false;

    if (name.isEmpty) {
      setState(() => _nameError = true);
      _scrollToField(_nameFieldKey);
      hasError = true;
    } else {
      setState(() => _nameError = false);
    }

    if (age == null) {
      setState(() => _ageError = true);
      if (!hasError) _scrollToField(_ageFieldKey);
      hasError = true;
    } else {
      setState(() => _ageError = false);
    }

    if (hasError) return;

    setState(() => _isSaving = true);
    try {
      final newPet = Pet(
        tagId: widget.tagId,
        petName: name,
        tagName: widget.tagName,
        petType: _petType,
        sex: _sex,
        ageInYearsStored: age,
      );
      var savedPet = await widget.storageService.createPet(newPet);

      if (_selectedImage != null && savedPet.id != null) {
        final imagePath = await savePetImagePermanently(
          _selectedImage!,
          savedPet.id!,
        );
        savedPet = savedPet.copyWith(imagePath: imagePath);
        await widget.storageService.updatePet(savedPet);
      }

      if (mounted) {
        final messenger = ScaffoldMessenger.of(context);
        final mediaQuery = MediaQuery.of(context);
        Navigator.pop(context, savedPet);
        AppSnackBars.showSuccessWithMessenger(
          messenger,
          mediaQuery,
          '${savedPet.petName} added!',
        );
      }
    } catch (e) {
      if (mounted) {
        AppSnackBars.showError(context, 'Error: $e');
      }
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(top: UiConfig.paddingLarge * 2),
      decoration: const BoxDecoration(
        color: AppColors.card,
        borderRadius: BorderRadius.vertical(
          top: Radius.circular(UiConfig.radiusXLarge),
        ),
      ),
      child: SingleChildScrollView(
        padding: EdgeInsets.only(
          left: UiConfig.paddingLarge,
          right: UiConfig.paddingLarge,
          top: UiConfig.paddingMedium,
          bottom:
              MediaQuery.of(context).viewInsets.bottom + UiConfig.paddingLarge,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Center(
              child: Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: AppColors.divider,
                  borderRadius: BorderRadius.circular(UiConfig.radiusHandle),
                ),
              ),
            ),
            const SizedBox(height: UiConfig.paddingLarge),
            Text(
              'Set up your pet',
              style: AppTextStyles.heading3.copyWith(
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: UiConfig.paddingSmall),
            Text(
              'Tag: ${widget.tagName}',
              style: AppTextStyles.bodyMedium.copyWith(
                color: AppColors.textMuted,
              ),
            ),
            const SizedBox(height: UiConfig.paddingLarge),
            Center(
              child: PetImagePicker(
                onImagePicked: (x) => setState(() => _selectedImage = x),
                selectedImage: _selectedImage,
              ),
            ),
            const SizedBox(height: UiConfig.paddingLarge),
            KeyedSubtree(
              key: _nameFieldKey,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('Name', style: AppTextStyles.fieldLabel),
                  const SizedBox(height: UiConfig.paddingSmall),
                  TextField(
                    controller: _nameController,
                    focusNode: _nameFocusNode,
                    decoration: InputDecoration(
                      hintText: 'Enter pet name',
                      filled: true,
                      fillColor: AppColors.surface,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(
                          UiConfig.radiusMedium,
                        ),
                        borderSide: BorderSide.none,
                      ),
                      enabledBorder: _nameError
                          ? OutlineInputBorder(
                              borderRadius: BorderRadius.circular(
                                UiConfig.radiusMedium,
                              ),
                              borderSide: const BorderSide(
                                color: AppColors.error,
                              ),
                            )
                          : OutlineInputBorder(
                              borderRadius: BorderRadius.circular(
                                UiConfig.radiusMedium,
                              ),
                              borderSide: BorderSide.none,
                            ),
                    ),
                  ),
                  if (_nameError)
                    Padding(
                      padding: const EdgeInsets.only(
                        top: UiConfig.paddingXSmall,
                      ),
                      child: Text(
                        'Please enter a pet name',
                        style: AppTextStyles.bodySmall.copyWith(
                          color: AppColors.error,
                        ),
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(height: UiConfig.paddingMedium),
            const Text('Pet type', style: AppTextStyles.fieldLabel),
            const SizedBox(height: UiConfig.paddingSmall),
            Row(
              children: [
                Expanded(
                  child: PetTypeChip(
                    label: 'Dog',
                    icon: Icons.pets,
                    isSelected: _petType == 'dog',
                    onTap: () => setState(() => _petType = 'dog'),
                  ),
                ),
                const SizedBox(width: UiConfig.paddingCompact),
                Expanded(
                  child: PetTypeChip(
                    label: 'Cat',
                    icon: Icons.pets,
                    isSelected: _petType == 'cat',
                    onTap: () => setState(() => _petType = 'cat'),
                  ),
                ),
              ],
            ),
            const SizedBox(height: UiConfig.paddingMedium),
            const Text('Sex', style: AppTextStyles.fieldLabel),
            const SizedBox(height: UiConfig.paddingSmall),
            Row(
              children: [
                Expanded(
                  child: PetTypeChip(
                    label: 'Male',
                    icon: Icons.male,
                    isSelected: _sex == 'male',
                    onTap: () => setState(() => _sex = 'male'),
                  ),
                ),
                const SizedBox(width: UiConfig.paddingCompact),
                Expanded(
                  child: PetTypeChip(
                    label: 'Female',
                    icon: Icons.female,
                    isSelected: _sex == 'female',
                    onTap: () => setState(() => _sex = 'female'),
                  ),
                ),
              ],
            ),
            const SizedBox(height: UiConfig.paddingMedium),
            KeyedSubtree(
              key: _ageFieldKey,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('Age (years)', style: AppTextStyles.fieldLabel),
                  const SizedBox(height: UiConfig.paddingXSmall),
                  const Text(
                    'How old is your pet?',
                    style: AppTextStyles.bodySmall,
                  ),
                  const SizedBox(height: UiConfig.paddingSmall),
                  TextField(
                    controller: _ageController,
                    focusNode: _ageFocusNode,
                    keyboardType: TextInputType.number,
                    inputFormatters: [
                      FilteringTextInputFormatter.digitsOnly,
                      LengthLimitingTextInputFormatter(2),
                    ],
                    decoration: InputDecoration(
                      hintText: 'e.g. 3',
                      filled: true,
                      fillColor: AppColors.surface,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(
                          UiConfig.radiusMedium,
                        ),
                        borderSide: BorderSide.none,
                      ),
                      enabledBorder: _ageError
                          ? OutlineInputBorder(
                              borderRadius: BorderRadius.circular(
                                UiConfig.radiusMedium,
                              ),
                              borderSide: const BorderSide(
                                color: AppColors.error,
                              ),
                            )
                          : OutlineInputBorder(
                              borderRadius: BorderRadius.circular(
                                UiConfig.radiusMedium,
                              ),
                              borderSide: BorderSide.none,
                            ),
                    ),
                  ),
                  if (_ageError)
                    Padding(
                      padding: const EdgeInsets.only(
                        top: UiConfig.paddingXSmall,
                      ),
                      child: Text(
                        'Please enter a valid age',
                        style: AppTextStyles.bodySmall.copyWith(
                          color: AppColors.error,
                        ),
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(height: UiConfig.paddingLarge),
            SizedBox(
              width: double.infinity,
              child: ElevatedButton(
                onPressed: _isSaving ? null : _save,
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.primary,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(
                    vertical: UiConfig.paddingButtonVertical,
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(UiConfig.radiusMedium),
                  ),
                ),
                child: _isSaving
                    ? const SizedBox(
                        height: 20,
                        width: 20,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.white,
                        ),
                      )
                    : const Text('Add Pet'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
