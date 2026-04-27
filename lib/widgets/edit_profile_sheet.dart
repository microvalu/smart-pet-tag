import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:intl/intl.dart';
import 'package:smart_pet_tag/config/app_config.dart';
import 'package:smart_pet_tag/models/pet_model.dart';
import 'package:smart_pet_tag/services/storage_service.dart';
import 'package:smart_pet_tag/theme/app_theme.dart';
import 'package:smart_pet_tag/utils/age_validator.dart';
import 'package:smart_pet_tag/utils/pet_image_utils.dart';
import 'package:smart_pet_tag/services/ble_service.dart';
import 'package:smart_pet_tag/widgets/app_snackbars.dart';
import 'package:smart_pet_tag/widgets/pet_image_picker.dart';
import 'package:smart_pet_tag/widgets/pet_type_chip.dart';
import 'package:smart_pet_tag/widgets/tag_connection_sheet.dart';

/// Bottom sheet for editing pet profile.
class EditProfileSheet extends StatefulWidget {
  final Pet pet;
  final StorageService storageService;
  final BleService bleService;
  final void Function(Pet) onSaved;

  const EditProfileSheet({
    required this.pet,
    required this.storageService,
    required this.bleService,
    required this.onSaved,
    super.key,
  });

  @override
  State<EditProfileSheet> createState() => _EditProfileSheetState();
}

class _EditProfileSheetState extends State<EditProfileSheet> {
  late TextEditingController _nameController;
  late TextEditingController _breedController;
  late TextEditingController _ageController;
  late FocusNode _nameFocusNode;
  late FocusNode _breedFocusNode;
  late FocusNode _ageFocusNode;
  final _nameFieldKey = GlobalKey();
  final _breedFieldKey = GlobalKey();
  final _ageFieldKey = GlobalKey();
  String _petType = 'dog';
  String _sex = 'male';
  DateTime? _birthDate;
  XFile? _selectedImage;

  @override
  void initState() {
    super.initState();
    _nameController = TextEditingController(text: widget.pet.petName);
    _breedController = TextEditingController(text: widget.pet.breed ?? '');
    _ageController = TextEditingController(
      text: widget.pet.ageInYearsStored != null || widget.pet.ageInYears != null
          ? '${widget.pet.ageInYearsStored ?? widget.pet.ageInYears}'
          : '',
    );
    _nameFocusNode = FocusNode();
    _breedFocusNode = FocusNode();
    _ageFocusNode = FocusNode();
    _nameFocusNode.addListener(_scrollToFieldWhenFocused);
    _breedFocusNode.addListener(_scrollToFieldWhenFocused);
    _ageFocusNode.addListener(_scrollToFieldWhenFocused);
    _petType = widget.pet.petType ?? 'dog';
    _sex = widget.pet.sex ?? 'male';
    _birthDate = widget.pet.birthDate;
  }

  void _scrollToFieldWhenFocused() {
    GlobalKey? key;
    if (_nameFocusNode.hasFocus) key = _nameFieldKey;
    if (_breedFocusNode.hasFocus) key = _breedFieldKey;
    if (_ageFocusNode.hasFocus) key = _ageFieldKey;
    if (key != null && key.currentContext != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        Scrollable.ensureVisible(
          key!.currentContext!,
          alignment: 0.5,
          duration: const Duration(milliseconds: 200),
        );
      });
    }
  }

  @override
  void dispose() {
    _nameFocusNode.removeListener(_scrollToFieldWhenFocused);
    _breedFocusNode.removeListener(_scrollToFieldWhenFocused);
    _ageFocusNode.removeListener(_scrollToFieldWhenFocused);
    _nameFocusNode.dispose();
    _breedFocusNode.dispose();
    _ageFocusNode.dispose();
    _nameController.dispose();
    _breedController.dispose();
    _ageController.dispose();
    super.dispose();
  }

  int? _parseAge() => AgeValidator.parse(_ageController.text);

  Future<void> _selectBirthDate() async {
    final date = await showDatePicker(
      context: context,
      initialDate:
          _birthDate ?? DateTime.now().subtract(const Duration(days: 365)),
      firstDate: DateTime.now().subtract(const Duration(days: 365 * 30)),
      lastDate: DateTime.now(),
      builder: (context, child) {
        return Theme(
          data: Theme.of(context).copyWith(
            colorScheme: const ColorScheme.light(primary: AppColors.primary),
          ),
          child: child!,
        );
      },
    );

    if (date != null) {
      setState(() => _birthDate = date);
    }
  }

  bool get _isLocked => widget.pet.id != null;

  Widget _buildLockedLabel(String text) {
    return Row(
      children: [
        Text(
          text,
          style: AppTextStyles.fieldLabel,
        ),
        if (_isLocked) ...[
          const SizedBox(width: 6),
          GestureDetector(
            onTap: _showLockedInfo,
            child: const Icon(
              Icons.lock_outline,
              size: UiConfig.iconSmall,
              color: AppColors.textMuted,
            ),
          ),
        ],
      ],
    );
  }

  Future<void> _save() async {
    if (_nameController.text.trim().isEmpty) {
      AppSnackBars.showError(context, 'Pet name cannot be empty');
      return;
    }

    try {
      String? newImagePath = widget.pet.imagePath;

      if (_selectedImage != null && widget.pet.id != null) {
        newImagePath = await savePetImagePermanently(
          _selectedImage!,
          widget.pet.id!,
        );

        if (widget.pet.imagePath != null &&
            widget.pet.imagePath != newImagePath &&
            widget.pet.imagePath!.contains('pet_images')) {
          try {
            final oldFile = File(widget.pet.imagePath!);
            if (await oldFile.exists()) {
              await oldFile.delete();
            }
          } catch (_) {}
        }
      }

      final breedTrimmed = _breedController.text.trim();
      final updatedPet = widget.pet.copyWith(
        petName: _nameController.text.trim(),
        breed: breedTrimmed.isEmpty ? null : breedTrimmed,
        imagePath: newImagePath,
        petType: _petType,
        sex: _sex,
        birthDate: _birthDate,
        ageInYearsStored: _parseAge(),
      );

      await widget.storageService.updatePet(updatedPet);
      widget.onSaved(updatedPet);

      if (mounted) {
        final messenger = ScaffoldMessenger.of(context);
        final mediaQuery = MediaQuery.of(context);
        Navigator.pop(context, true);
        AppSnackBars.showSuccessWithMessenger(
          messenger,
          mediaQuery,
          'Profile updated',
        );
      }
    } catch (e) {
      if (mounted) {
        AppSnackBars.showError(context, 'Error: $e');
      }
    }
  }

  bool _hasChanges() {
    return _nameController.text.trim() != widget.pet.petName ||
        _breedController.text.trim() != (widget.pet.breed ?? '') ||
        _petType != (widget.pet.petType ?? 'dog') ||
        _sex != (widget.pet.sex ?? 'male') ||
        _selectedImage != null ||
        _ageController.text.trim() !=
            (widget.pet.ageInYearsStored?.toString() ??
                widget.pet.ageInYears?.toString() ??
                '');
  }

  void _showLockedInfo() {
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Locked'),
        content: const Text(
          'Pet type and sex cannot be changed after registration. '
          'If this is a different pet, please remove and re-register.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('OK'),
          ),
        ],
      ),
    );
  }

  Future<void> _deletePet() async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Row(
          children: [
            Icon(Icons.warning_amber_rounded, color: AppColors.error, size: 24),
            SizedBox(width: 8),
            Text('Delete Pet'),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Are you sure you want to delete ${widget.pet.petName}?',
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 12),
            const Text(
              'This will:',
              style: TextStyle(color: AppColors.textSecondary),
            ),
            const SizedBox(height: 6),
            const Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('  •  ', style: TextStyle(color: AppColors.error)),
                Expanded(
                  child: Text(
                    'Reset and erase all data stored on the tag',
                    style: TextStyle(color: AppColors.textSecondary),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            const Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('  •  ', style: TextStyle(color: AppColors.error)),
                Expanded(
                  child: Text(
                    'Delete all activity history from this app',
                    style: TextStyle(color: AppColors.textSecondary),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Text(
              'This action cannot be undone.',
              style: AppTextStyles.bodyMedium.copyWith(
                color: AppColors.error,
                fontWeight: FontWeight.w500,
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            style: TextButton.styleFrom(foregroundColor: AppColors.error),
            child: const Text('Delete & Reset Tag'),
          ),
        ],
      ),
    );

    if (confirm != true || !mounted) return;

    try {
      final connected = await TagConnectionSheet.show(
        context: context,
        tagId: widget.pet.tagId,
        bleService: widget.bleService,
      );
      if (connected != true) {
        if (mounted) {
          AppSnackBars.showError(
            context,
            'Could not connect to tag. Deletion requires a connection to reset the tag.',
          );
        }
        return;
      }

      await widget.bleService.sendResetCommand();
      await Future<void>.delayed(const Duration(milliseconds: 500));

      await widget.storageService.deletePet(widget.pet.id!);
      if (mounted) {
        Navigator.pop(context, true);
      }
    } catch (e) {
      if (mounted) {
        AppSnackBars.showError(context, 'Error deleting pet: $e');
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        if (_hasChanges()) {
          final action = await showDialog<String>(
            context: context,
            builder: (ctx) => AlertDialog(
              title: const Text('Unsaved Changes'),
              content: const Text('Would you like to save your changes?'),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(ctx, 'discard'),
                  child: const Text('Discard'),
                ),
                TextButton(
                  onPressed: () => Navigator.pop(ctx, 'save'),
                  child: const Text('Save'),
                ),
              ],
            ),
          );
          if (action == 'save') {
            await _save();
          } else if (action == 'discard') {
            if (context.mounted) Navigator.pop(context);
          }
        } else {
          if (context.mounted) Navigator.pop(context);
        }
      },
      child: Container(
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
            bottom: MediaQuery.of(context).viewInsets.bottom + UiConfig.paddingLarge,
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
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    'Edit Profile',
                    style: AppTextStyles.heading3.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  TextButton(onPressed: _save, child: const Text('Save')),
                ],
              ),
              const SizedBox(height: UiConfig.paddingLarge),
              Center(
                child: PetImagePicker(
                  onImagePicked: (x) => setState(() => _selectedImage = x),
                  initialImagePath: widget.pet.imagePath,
                  selectedImage: _selectedImage,
                  fallbackLetter: widget.pet.petName.isNotEmpty
                      ? widget.pet.petName[0].toUpperCase()
                      : '?',
                ),
              ),
              const SizedBox(height: UiConfig.paddingLarge),
              KeyedSubtree(
                key: _nameFieldKey,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Name',
                      style: AppTextStyles.fieldLabel,
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      controller: _nameController,
                      focusNode: _nameFocusNode,
                      decoration: InputDecoration(
                        hintText: 'Enter pet name',
                        filled: true,
                        fillColor: AppColors.surface,
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(UiConfig.radiusMedium),
                          borderSide: BorderSide.none,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: UiConfig.paddingMedium),
              _buildLockedLabel('Pet Type'),
              const SizedBox(height: UiConfig.paddingSmall),
              GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: _isLocked ? _showLockedInfo : null,
                child: Opacity(
                  opacity: _isLocked ? 0.5 : 1.0,
                  child: IgnorePointer(
                    ignoring: _isLocked,
                    child: Row(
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
                  ),
                ),
              ),
              const SizedBox(height: UiConfig.paddingMedium),
              _buildLockedLabel('Sex'),
              const SizedBox(height: UiConfig.paddingSmall),
              GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: _isLocked ? _showLockedInfo : null,
                child: Opacity(
                  opacity: _isLocked ? 0.5 : 1.0,
                  child: IgnorePointer(
                    ignoring: _isLocked,
                    child: Row(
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
                  ),
                ),
              ),
              const SizedBox(height: UiConfig.paddingMedium),
              KeyedSubtree(
                key: _breedFieldKey,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Breed (Optional)',
                      style: AppTextStyles.fieldLabel,
                    ),
                    const SizedBox(height: UiConfig.paddingSmall),
                    TextField(
                      controller: _breedController,
                      focusNode: _breedFocusNode,
                      decoration: InputDecoration(
                        hintText: 'e.g. Golden Retriever',
                        filled: true,
                        fillColor: AppColors.surface,
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(UiConfig.radiusMedium),
                          borderSide: BorderSide.none,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              KeyedSubtree(
                key: _ageFieldKey,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Age (years)',
                      style: AppTextStyles.fieldLabel,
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
                          borderRadius: BorderRadius.circular(UiConfig.radiusMedium),
                          borderSide: BorderSide.none,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: UiConfig.paddingMedium),
              const Text(
                'Birth Date (optional)',
                style: AppTextStyles.fieldLabel,
              ),
              const SizedBox(height: UiConfig.paddingSmall),
              GestureDetector(
                onTap: _selectBirthDate,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: UiConfig.paddingMedium,
                    vertical: UiConfig.paddingButtonVertical,
                  ),
                  decoration: BoxDecoration(
                    color: AppColors.surface,
                    borderRadius: BorderRadius.circular(UiConfig.radiusMedium),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          _birthDate != null
                              ? DateFormat('MMMM d, yyyy').format(_birthDate!)
                              : 'Select birth date',
                          style: TextStyle(
                            color: _birthDate != null
                                ? AppColors.textPrimary
                                : AppColors.textMuted,
                          ),
                        ),
                      ),
                      const Icon(
                        Icons.calendar_today,
                        color: AppColors.textMuted,
                        size: UiConfig.iconMedium,
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 16),
              const Text(
                'Tag Name',
                style: AppTextStyles.fieldLabel,
              ),
              const SizedBox(height: UiConfig.paddingSmall),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: UiConfig.paddingMedium,
                  vertical: UiConfig.paddingButtonVertical,
                ),
                decoration: BoxDecoration(
                  color: AppColors.surface.withValues(alpha: 0.5),
                  borderRadius: BorderRadius.circular(UiConfig.radiusMedium),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        widget.pet.tagName,
                        style: const TextStyle(color: AppColors.textMuted),
                      ),
                    ),
                    const Icon(
                      Icons.lock,
                      color: AppColors.textMuted,
                      size: UiConfig.iconSmall,
                    ),
                  ],
                ),
              ),
              const SizedBox(height: UiConfig.paddingLarge),
              SizedBox(
                width: double.infinity,
                child: OutlinedButton(
                  onPressed: _deletePet,
                  style: OutlinedButton.styleFrom(
                    foregroundColor: AppColors.error,
                    side: const BorderSide(color: AppColors.error),
                  ),
                  child: const Text('Delete Pet'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
