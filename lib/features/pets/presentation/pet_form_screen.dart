import 'dart:io';
import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:image_cropper/image_cropper.dart';
import 'package:image_picker/image_picker.dart';

import '../../../core/router/app_router.dart';
import '../../../core/services/storage_service.dart';
import '../../../l10n/app_localizations.dart';
import '../../auth/data/auth_repository.dart';
import '../data/pet_repository.dart';
import '../domain/pet_model.dart';
import '../domain/pet_sex.dart';
import '../domain/pet_species.dart';
import 'package:flutter_svg/flutter_svg.dart';

import '../../../shared/widgets/gradient_app_bar.dart';
import '../../../shared/widgets/gradient_button.dart';

final _petForEditProvider =
    StreamProvider.autoDispose.family<Pet?, String?>((ref, petId) {
  if (petId == null) return Stream.value(null);
  return ref.watch(petRepositoryProvider).watchPet(petId);
});

class PetFormScreen extends ConsumerStatefulWidget {
  const PetFormScreen({super.key, this.petId});

  final String? petId;

  @override
  ConsumerState<PetFormScreen> createState() => _PetFormScreenState();
}

class _PetFormScreenState extends ConsumerState<PetFormScreen> {
  final _formKey = GlobalKey<FormState>();
  final _nameCtrl = TextEditingController();
  final _breedCtrl = TextEditingController();
  final _colorCtrl = TextEditingController();
  final _coatTypeCtrl = TextEditingController();
  final _marksCtrl = TextEditingController();
  final _chipCtrl = TextEditingController();

  PetSpecies _species = PetSpecies.cat;
  PetSex? _sex;
  DateTime? _birthDate;
  String? _existingPhotoUrl;
  File? _newPhotoFile;
  bool _loading = false;
  bool _showValidationError = false;
  bool _populated = false;

  bool get _isEditing => widget.petId != null;

  @override
  void dispose() {
    _nameCtrl.dispose();
    _breedCtrl.dispose();
    _colorCtrl.dispose();
    _coatTypeCtrl.dispose();
    _marksCtrl.dispose();
    _chipCtrl.dispose();
    super.dispose();
  }

  void _populateFromPet(Pet pet) {
    _nameCtrl.text = pet.name;
    _breedCtrl.text = pet.breed ?? '';
    _colorCtrl.text = pet.color ?? '';
    _coatTypeCtrl.text = pet.coatType ?? '';
    _marksCtrl.text = pet.distinguishingMarks ?? '';
    _chipCtrl.text = pet.chipNumber ?? '';
    _species = pet.species;
    _sex = pet.sex;
    _birthDate = pet.birthDate;
    _existingPhotoUrl = pet.photoUrl;
  }

  Future<void> _pickPhoto() async {
    final isPl = AppLocalizations.of(context).localeName == 'pl';

    final source = await showModalBottomSheet<ImageSource>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.camera_alt_outlined),
              title: Text(isPl ? 'Aparat' : 'Camera'),
              onTap: () => Navigator.pop(ctx, ImageSource.camera),
            ),
            ListTile(
              leading: const Icon(Icons.photo_library_outlined),
              title: Text(isPl ? 'Galeria' : 'Gallery'),
              onTap: () => Navigator.pop(ctx, ImageSource.gallery),
            ),
          ],
        ),
      ),
    );
    if (source == null) return;

    final picked = await ImagePicker().pickImage(
      source: source,
      imageQuality: 90,
    );
    if (picked == null) return;

    final cropped = await ImageCropper().cropImage(
      sourcePath: picked.path,
      aspectRatio: const CropAspectRatio(ratioX: 1, ratioY: 1),
      uiSettings: [
        AndroidUiSettings(
          toolbarTitle: isPl ? 'Kadruj zdjęcie' : 'Crop photo',
          toolbarColor: Theme.of(context).colorScheme.primary,
          toolbarWidgetColor: Colors.white,
          lockAspectRatio: true,
          hideBottomControls: false,
        ),
        IOSUiSettings(
          title: isPl ? 'Kadruj zdjęcie' : 'Crop photo',
          aspectRatioLockEnabled: true,
          resetAspectRatioEnabled: false,
        ),
      ],
    );
    if (cropped != null) setState(() => _newPhotoFile = File(cropped.path));
  }

  String? _nullIfEmpty(String value) =>
      value.trim().isEmpty ? null : value.trim();



  Future<void> _submit(AppLocalizations l10n) async {
    if (!_formKey.currentState!.validate()) {
      setState(() => _showValidationError = true);
      return;
    }
    setState(() {
      _showValidationError = false;
      _loading = true;
    });

    try {
      final repo = ref.read(petRepositoryProvider);
      final userId = ref.read(authRepositoryProvider).currentUser?.uid;
      if (userId == null) throw StateError('User not authenticated');

      String? photoUrl = _existingPhotoUrl;
      if (_newPhotoFile != null) {
        photoUrl = await StorageService.instance.uploadPetPhoto(
          userId: userId!,
          imageFile: _newPhotoFile!,
        );
      }

      if (_isEditing) {
        final current = await ref
            .read(petRepositoryProvider)
            .watchPet(widget.petId!)
            .first;
        if (current != null) {
          await repo.updatePet(current.copyWith(
            name: _nameCtrl.text.trim(),
            species: _species,
            photoUrl: photoUrl,
            birthDate: _birthDate,
            sex: _sex,
            breed: _nullIfEmpty(_breedCtrl.text),
            color: _nullIfEmpty(_colorCtrl.text),
            coatType: _nullIfEmpty(_coatTypeCtrl.text),
            distinguishingMarks: _nullIfEmpty(_marksCtrl.text),
            chipNumber: _nullIfEmpty(_chipCtrl.text),
          ));
        }
      } else {
        await repo.addPet(
          name: _nameCtrl.text.trim(),
          species: _species,
          photoUrl: photoUrl,
          birthDate: _birthDate,
          sex: _sex,
          breed: _nullIfEmpty(_breedCtrl.text),
          color: _nullIfEmpty(_colorCtrl.text),
          coatType: _nullIfEmpty(_coatTypeCtrl.text),
          distinguishingMarks: _nullIfEmpty(_marksCtrl.text),
          chipNumber: _nullIfEmpty(_chipCtrl.text),
        );
      }

      if (mounted) context.pop();
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);

    if (_isEditing) {
      ref.listen(_petForEditProvider(widget.petId), (_, next) {
        next.whenData((pet) {
          if (pet != null && !_populated) {
            setState(() {
              _populateFromPet(pet);
              _populated = true;
            });
          }
        });
      });
    }

    return Scaffold(
      appBar: GradientAppBar(
        title: Text(
            _isEditing ? l10n.petFormEditTitle : l10n.petFormAddTitle),
      ),
      body: SafeArea(
        top: false,
        child: Form(
          key: _formKey,
          child: ListView(
            padding: const EdgeInsets.all(16),
          children: [
            // Zdjęcie
            Center(
              child: GestureDetector(
                onTap: _pickPhoto,
                child: CircleAvatar(
                  radius: 56,
                  backgroundImage: _newPhotoFile != null
                      ? FileImage(_newPhotoFile!) as ImageProvider
                      : (_existingPhotoUrl != null
                          ? NetworkImage(_existingPhotoUrl!)
                          : null),
                  child: (_newPhotoFile == null && _existingPhotoUrl == null)
                      ? const Icon(Icons.add_a_photo, size: 32)
                      : null,
                ),
              ),
            ),
            const SizedBox(height: 24),

            // Imię
            TextFormField(
              controller: _nameCtrl,
              textCapitalization: TextCapitalization.sentences,
              maxLength: 50,
              decoration: InputDecoration(labelText: l10n.petFieldName),
              validator: (v) =>
                  (v == null || v.trim().isEmpty) ? l10n.formFieldRequired : null,
            ),
            const SizedBox(height: 16),

            // Gatunek
            _SpeciesPicker(
              selected: _species,
              onChanged: (s) => setState(() => _species = s),
              l10n: l10n,
            ),
            const SizedBox(height: 16),

            // Data urodzenia
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(l10n.petFieldBirthDate),
              subtitle: _birthDate != null
                  ? Text(_birthDate!.toLocal().toString().split(' ')[0])
                  : null,
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (_birthDate != null)
                    IconButton(
                      icon: const Icon(Icons.clear, size: 18),
                      onPressed: () => setState(() => _birthDate = null),
                    ),
                  const Icon(Icons.calendar_today_outlined),
                ],
              ),
              onTap: () async {
                final picked = await showDatePicker(
                  context: context,
                  initialDate: _birthDate ?? DateTime.now(),
                  firstDate: DateTime(2000),
                  lastDate: DateTime.now(),
                );
                if (picked != null) setState(() => _birthDate = picked);
              },
            ),
            const Divider(height: 1),
            const SizedBox(height: 16),

            // Płeć
            DropdownButtonFormField<PetSex?>(
              value: _sex,
              decoration: InputDecoration(labelText: l10n.petFieldSex),
              items: [
                const DropdownMenuItem(value: null, child: Text('—')),
                ...PetSex.values.map((s) => DropdownMenuItem(
                      value: s,
                      child: Text(s.label(l10n)),
                    )),
              ],
              onChanged: (v) => setState(() => _sex = v),
            ),
            const SizedBox(height: 16),

            // Rasa
            TextFormField(
              controller: _breedCtrl,
              maxLength: 50,
              decoration: InputDecoration(labelText: l10n.petFieldBreed),
            ),
            const SizedBox(height: 16),

            // Maść
            TextFormField(
              controller: _colorCtrl,
              maxLength: 50,
              decoration: InputDecoration(labelText: l10n.petFieldColor),
            ),
            const SizedBox(height: 16),

            // Rodzaj włosa
            TextFormField(
              controller: _coatTypeCtrl,
              maxLength: 50,
              decoration:
                  InputDecoration(labelText: l10n.petFieldCoatType),
            ),
            const SizedBox(height: 16),

            // Znaki szczególne
            TextFormField(
              controller: _marksCtrl,
              maxLines: 3,
              maxLength: 500,
              decoration: InputDecoration(
                  labelText: l10n.petFieldDistinguishingMarks),
            ),
            const SizedBox(height: 16),

            // Numer mikroczipa
            Row(
              children: [
                Expanded(
                  child: TextFormField(
                    controller: _chipCtrl,
                    decoration: InputDecoration(
                        labelText: l10n.petFieldChipNumber),
                    keyboardType: TextInputType.number,
                  ),
                ),
                const SizedBox(width: 8),
                IconButton.outlined(
                  icon: const Icon(Icons.qr_code_scanner),
                  tooltip: l10n.petScanChip,
                  onPressed: () async {
                    final result =
                        await context.push<String>(AppRoutes.chipScanner);
                    if (result != null) {
                      setState(() => _chipCtrl.text = result);
                    }
                  },
                ),
              ],
            ),
            const SizedBox(height: 32),

            if (_showValidationError)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: Text(
                  l10n.formValidationRequired,
                  style: TextStyle(
                    color: Theme.of(context).colorScheme.error,
                    fontSize: 13,
                  ),
                  textAlign: TextAlign.center,
                ),
              ),

            GradientButton(
              onPressed: _loading ? null : () => _submit(l10n),
              child: _loading
                  ? const SizedBox(
                      height: 20,
                      width: 20,
                      child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                    )
                  : Text(l10n.commonSave),
            ),
          ],
        ),
      ),
      ),
    );
  }
}

class _SpeciesPicker extends StatelessWidget {
  const _SpeciesPicker({
    required this.selected,
    required this.onChanged,
    required this.l10n,
  });

  final PetSpecies selected;
  final ValueChanged<PetSpecies> onChanged;
  final AppLocalizations l10n;

  static const _species = [
    PetSpecies.cat,
    PetSpecies.dog,
    PetSpecies.rabbit,
    PetSpecies.hamster,
  ];

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return GridView.count(
      crossAxisCount: 2,
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      crossAxisSpacing: 10,
      mainAxisSpacing: 10,
      childAspectRatio: 1.5,
      children: _species.map((species) {
        final isSelected = selected == species;
        return GestureDetector(
          onTap: () => onChanged(species),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 150),
            decoration: BoxDecoration(
              color: isSelected
                  ? colorScheme.primaryContainer
                  : Colors.white,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(
                color: isSelected
                    ? colorScheme.primary
                    : Colors.transparent,
                width: 2,
              ),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.08),
                  blurRadius: 8,
                  offset: const Offset(0, 2),
                ),
              ],
            ),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                species.svgAsset != null
                    ? Stack(
                        alignment: Alignment.center,
                        children: [
                          ImageFiltered(
                            imageFilter: ImageFilter.blur(sigmaX: 3, sigmaY: 3),
                            child: SvgPicture.asset(
                              species.svgAsset!,
                              width: 64,
                              height: 64,
                              colorFilter: ColorFilter.mode(
                                Colors.white.withValues(alpha: 0.35),
                                BlendMode.srcIn,
                              ),
                            ),
                          ),
                          isSelected
                              ? ShaderMask(
                                  blendMode: BlendMode.srcIn,
                                  shaderCallback: (bounds) =>
                                      const LinearGradient(
                                    begin: Alignment.topLeft,
                                    end: Alignment.bottomRight,
                                    colors: [Color(0xFF9B4DC8), Color(0xFF3D0F7A)],
                                  ).createShader(bounds),
                                  child: SvgPicture.asset(
                                    species.svgAsset!,
                                    width: 56,
                                    height: 56,
                                  ),
                                )
                              : SvgPicture.asset(
                                  species.svgAsset!,
                                  width: 56,
                                  height: 56,
                                  colorFilter: const ColorFilter.mode(
                                    Color(0xFFB39DDB),
                                    BlendMode.srcIn,
                                  ),
                                ),
                        ],
                      )
                    : Text(
                        species.emoji,
                        style: const TextStyle(fontSize: 40),
                      ),
                const SizedBox(height: 6),
                Text(
                  species.label(l10n),
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: isSelected
                        ? FontWeight.w600
                        : FontWeight.normal,
                    color: isSelected
                        ? colorScheme.onPrimaryContainer
                        : colorScheme.onSurface,
                  ),
                ),
              ],
            ),
          ),
        );
      }).toList(),
    );
  }
}
