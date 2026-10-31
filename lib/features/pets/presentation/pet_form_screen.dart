import 'dart:io';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:image_cropper/image_cropper.dart';
import 'package:image_picker/image_picker.dart';
import 'package:intl/intl.dart';
import 'package:uuid/uuid.dart';

import '../../../core/router/app_router.dart';
import '../../../core/services/error_reporter.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/input_sanitizer.dart';
import '../../../core/utils/network_error.dart';
import '../../../core/utils/save_with_timeout.dart';
import '../../../l10n/app_localizations.dart';
import '../../auth/data/auth_repository.dart';
import '../data/pet_photo_queue.dart';
import '../data/pet_providers.dart';
import '../data/pet_repository.dart';
import '../domain/pet_model.dart';
import '../domain/pet_sex.dart';
import '../domain/pet_species.dart';
import 'package:flutter_svg/flutter_svg.dart';

import '../../../shared/widgets/gradient_app_bar.dart';
import '../../../shared/widgets/filter_pills.dart';
import '../../../shared/widgets/gradient_button.dart';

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
  final _linkCtrl = TextEditingController();

  PetSpecies _species = PetSpecies.cat;
  PetSex? _sex;
  DateTime? _birthDate;
  String? _existingPhotoUrl;
  File? _newPhotoFile;

  /// The user removed the photo (saved as none, a pending upload dropped).
  bool _photoRemoved = false;
  bool _loading = false;
  bool _showValidationError = false;
  bool _populated = false;

  /// The pet as the form was filled from – only fields that differ from it
  /// are saved, so a co-owner's edit made meanwhile isn't reverted.
  Pet? _original;

  bool get _isEditing => widget.petId != null;

  /// Known up front for a new pet too – the photo queue needs it. Fixed for
  /// the form's lifetime, so saving again after an error overwrites the same
  /// pet instead of adding a duplicate.
  late final String _petId = widget.petId ?? const Uuid().v4();

  @override
  void initState() {
    super.initState();
    // Fill the form from the already-loaded pet list right away. It used to
    // render with the defaults (cat) first and switch once the per-pet
    // stream arrived – the wrong species flashed as selected.
    if (_isEditing) {
      final cached = ref
          .read(petsStreamProvider)
          .valueOrNull
          ?.where((p) => p.id == widget.petId)
          .firstOrNull;
      if (cached != null) {
        _populateFromPet(cached);
        _populated = true;
      }
    }
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _breedCtrl.dispose();
    _colorCtrl.dispose();
    _coatTypeCtrl.dispose();
    _marksCtrl.dispose();
    _chipCtrl.dispose();
    _linkCtrl.dispose();
    super.dispose();
  }

  void _populateFromPet(Pet pet) {
    _original = pet;
    _nameCtrl.text = pet.name;
    _breedCtrl.text = pet.breed ?? '';
    _colorCtrl.text = pet.color ?? '';
    _coatTypeCtrl.text = pet.coatType ?? '';
    _marksCtrl.text = pet.distinguishingMarks ?? '';
    _chipCtrl.text = pet.chipNumber ?? '';
    _linkCtrl.text = pet.registryLink ?? '';
    _species = pet.species;
    _sex = pet.sex;
    _birthDate = pet.birthDate;
    _existingPhotoUrl = pet.photoUrl;
  }

  /// Picks a photo; without [source] it first asks camera vs gallery.
  Future<void> _pickPhoto([ImageSource? source]) async {
    final l10n = AppLocalizations.of(context);
    final toolbarColor = Theme.of(context).colorScheme.primary;

    source ??= await showModalBottomSheet<ImageSource>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.camera_alt_outlined),
              title: Text(l10n.photoPickerCamera),
              onTap: () => Navigator.pop(ctx, ImageSource.camera),
            ),
            ListTile(
              leading: const Icon(Icons.photo_library_outlined),
              title: Text(l10n.photoPickerGallery),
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
      // Avatars are shown small; full-resolution camera shots (50+ MP) would
      // upload slowly and can exceed the 5 MB limit in storage.rules.
      maxWidth: 2048,
      maxHeight: 2048,
    );
    if (picked == null) return;

    final cropped = await ImageCropper().cropImage(
      sourcePath: picked.path,
      aspectRatio: const CropAspectRatio(ratioX: 1, ratioY: 1),
      maxWidth: 1080,
      maxHeight: 1080,
      compressQuality: 85,
      uiSettings: [
        AndroidUiSettings(
          toolbarTitle: l10n.photoPickerCrop,
          toolbarColor: toolbarColor,
          toolbarWidgetColor: Colors.white,
          lockAspectRatio: true,
          hideBottomControls: false,
        ),
      ],
    );
    if (cropped != null) {
      setState(() {
        _newPhotoFile = File(cropped.path);
        _photoRemoved = false;
      });
    }
  }

  /// Scans a QR code and inserts the raw content into the given field.
  /// No analysis – the chip and link fields are independent.
  Future<void> _scanInto(TextEditingController target) async {
    final result = await context.push<String>(AppRoutes.chipScanner);
    if (result == null || !mounted) return;
    setState(() => target.text = result.trim());
  }

  Future<void> _submit(AppLocalizations l10n) async {
    if (!_formKey.currentState!.validate()) {
      setState(() => _showValidationError = true);
      return;
    }
    setState(() {
      _showValidationError = false;
      _loading = true;
    });
    var synced = true;

    try {
      final repo = ref.read(petRepositoryProvider);
      final userId = ref.read(authRepositoryProvider).currentUser?.uid;
      if (userId == null) throw StateError('User not authenticated');
      final photoQueue = ref.read(petPhotoQueueProvider.notifier);
      final petId = _petId;
      final newPhoto = _newPhotoFile;
      var photoFailed = false;
      if (_photoRemoved && newPhoto == null) {
        // Before the pet write: an upload of the removed photo finishing
        // while the write is pending would otherwise set photoUrl back.
        try {
          await photoQueue.remove(petId);
        } catch (e, st) {
          reportError(e, st, 'pet photo queue failed');
          photoFailed = true;
        }
      }

      final name = InputSanitizer.sanitizeRequired(_nameCtrl.text, maxLength: 50);
      final breed = InputSanitizer.sanitize(_breedCtrl.text, maxLength: 50);
      final color = InputSanitizer.sanitize(_colorCtrl.text, maxLength: 50);
      // The field is hidden for fish – don't keep a value typed before the
      // species was switched.
      final coatType = _species == PetSpecies.fish
          ? null
          : InputSanitizer.sanitize(_coatTypeCtrl.text, maxLength: 50);
      final marks = InputSanitizer.sanitize(_marksCtrl.text, maxLength: 500);
      final chipNumber = InputSanitizer.sanitize(_chipCtrl.text, maxLength: 15);
      final registryLink =
          InputSanitizer.sanitize(_linkCtrl.text, maxLength: 500);

      if (_isEditing) {
        // the per-pet stream may still be connecting – fall back to the list
        final current =
            ref.read(petForEditProvider(widget.petId)).valueOrNull ??
                ref
                    .read(petsStreamProvider)
                    .valueOrNull
                    ?.where((p) => p.id == widget.petId)
                    .firstOrNull;
        if (current != null) {
          synced = await saveWithTimeout(repo.updatePet(current.copyWith(
            name: name,
            species: _species,
            // A new photo is set by the queue once uploaded; until then the
            // latest URL stays (it may have changed since the form opened).
            photoUrl: _photoRemoved ? null : current.photoUrl,
            birthDate: _birthDate,
            sex: _sex,
            breed: breed,
            color: color,
            coatType: coatType,
            distinguishingMarks: marks,
            chipNumber: chipNumber,
            registryLink: registryLink,
          ), original: _original));
        }
      } else {
        synced = await saveWithTimeout(repo.addPet(
          id: petId,
          name: name,
          species: _species,
          birthDate: _birthDate,
          sex: _sex,
          breed: breed,
          color: color,
          coatType: coatType,
          distinguishingMarks: marks,
          chipNumber: chipNumber,
          registryLink: registryLink,
        ));
      }

      // After the pet write: the queue skips photos of pets it can't find.
      // Storage has no offline queue, so the photo uploads in the background.
      try {
        if (newPhoto != null) {
          await photoQueue.enqueue(
              petId: petId, userId: userId, source: newPhoto);
        }
      } catch (e, st) {
        // The pet is already saved – a photo that couldn't be queued (e.g.
        // the cropped file is gone, no space left) must not fail the save.
        reportError(e, st, 'pet photo queue failed');
        photoFailed = true;
      }

      if ((photoFailed || !synced) && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(photoFailed
              ? l10n.petPhotoFailed
              : newPhoto != null
                  ? l10n.petPhotoPending
                  : l10n.commonSavedOffline),
          behavior: SnackBarBehavior.floating,
        ));
      }
      if (mounted) context.pop();
    } catch (e, st) {
      // Used to escape unhandled: the spinner stopped but nothing told the
      // user the save failed.
      reportError(e, st, 'pet save failed');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(errorMessage(l10n, e)),
          behavior: SnackBarBehavior.floating,
        ));
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    // A photo still waiting for upload is newer than the saved URL.
    final pendingPhoto = _isEditing && !_photoRemoved
        ? ref.watch(petPhotoQueueProvider)[widget.petId]
        : null;
    ImageProvider? photo;
    if (_newPhotoFile != null) {
      photo = FileImage(_newPhotoFile!);
    } else if (pendingPhoto != null) {
      photo = FileImage(File(pendingPhoto));
    } else if (_existingPhotoUrl != null) {
      // Cached – the same file the lists show, also offline.
      photo = CachedNetworkImageProvider(_existingPhotoUrl!);
    }

    if (_isEditing) {
      ref.listen(petForEditProvider(widget.petId), (_, next) {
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

    // Editing, but the pet isn't loaded yet: don't show the defaults.
    if (_isEditing && !_populated) {
      return Scaffold(
        appBar: GradientAppBar(title: Text(l10n.petFormEditTitle)),
        body: const Center(child: CircularProgressIndicator()),
      );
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
            padding: const EdgeInsets.fromLTRB(AppTheme.screenGutter, 8, AppTheme.screenGutter, 24),
          children: [
            // Photo + direct camera / gallery buttons
            Center(
              child: _PhotoPicker(
                species: _species,
                image: photo,
                onTap: _pickPhoto,
              ),
            ),
            const SizedBox(height: 12),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                _SoftButton(
                  icon: Icons.photo_camera_outlined,
                  label: l10n.photoPickerCamera,
                  onTap: () => _pickPhoto(ImageSource.camera),
                ),
                const SizedBox(width: 8),
                _SoftButton(
                  icon: Icons.photo_library_outlined,
                  label: l10n.photoPickerGallery,
                  onTap: () => _pickPhoto(ImageSource.gallery),
                ),
                // Removing saves the pet without a photo; the onPetPhotoChanged
                // function then deletes the old file from Storage.
                if (photo != null) ...[
                  const SizedBox(width: 8),
                  _SoftButton(
                    icon: Icons.delete_outline_rounded,
                    label: l10n.commonDelete,
                    danger: true,
                    onTap: () => setState(() {
                      _newPhotoFile = null;
                      _existingPhotoUrl = null;
                      _photoRemoved = true;
                    }),
                  ),
                ],
              ],
            ),
            const SizedBox(height: 24),

            // Name
            TextFormField(
              controller: _nameCtrl,
              textCapitalization: TextCapitalization.sentences,
              maxLength: 50,
              decoration: InputDecoration(labelText: l10n.petFieldName),
              validator: (v) =>
                  (v == null || v.trim().isEmpty) ? l10n.formFieldRequired : null,
            ),
            const SizedBox(height: 16),

            // Species
            _SpeciesPicker(
              selected: _species,
              onChanged: (s) => setState(() => _species = s),
              l10n: l10n,
            ),
            const SizedBox(height: 16),

            // Birth date
            InkWell(
              borderRadius: BorderRadius.circular(14),
              onTap: () async {
                final picked = await showDatePicker(
                  context: context,
                  initialDate: _birthDate ?? DateTime.now(),
                  firstDate: DateTime(2000),
                  lastDate: DateTime.now(),
                );
                if (picked != null) setState(() => _birthDate = picked);
              },
              child: InputDecorator(
                isEmpty: _birthDate == null,
                decoration: InputDecoration(
                  labelText: l10n.petFieldBirthDate,
                  suffixIcon: _birthDate != null
                      ? IconButton(
                          icon: const Icon(Icons.clear, size: 18),
                          tooltip: MaterialLocalizations.of(context)
                              .deleteButtonTooltip,
                          onPressed: () => setState(() => _birthDate = null),
                        )
                      : const Icon(Icons.calendar_today_outlined),
                ),
                child: Text(_birthDate != null
                    ? DateFormat('d.MM.yyyy').format(_birthDate!)
                    : ''),
              ),
            ),
            const SizedBox(height: 16),

            // Sex – tapping the selected option again clears it
            _FieldLabel(l10n.petFieldSex),
            SegmentedPills<PetSex?>(
              options: {
                for (final s in PetSex.values) s: s.label(l10n),
              },
              selected: _sex,
              onChanged: (v) => setState(() => _sex = _sex == v ? null : v),
            ),
            const SizedBox(height: 24),

            Text.rich(
              TextSpan(
                text: '${l10n.petFormDetails} ',
                children: [
                  TextSpan(
                    text: l10n.petFormOptional,
                    style: TextStyle(
                      fontWeight: FontWeight.w600,
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
              style: Theme.of(context)
                  .textTheme
                  .titleMedium
                  ?.copyWith(fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 14),

            // Breed + coat colour side by side
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: TextFormField(
                    controller: _breedCtrl,
                    maxLength: 50,
                    decoration:
                        InputDecoration(labelText: l10n.petFieldBreed),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: TextFormField(
                    controller: _colorCtrl,
                    maxLength: 50,
                    decoration:
                        InputDecoration(labelText: l10n.petFieldColor),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),

            // Coat type – fish have none
            if (_species != PetSpecies.fish) ...[
              TextFormField(
                controller: _coatTypeCtrl,
                maxLength: 50,
                decoration:
                    InputDecoration(labelText: l10n.petFieldCoatType),
              ),
              const SizedBox(height: 16),
            ],

            // Distinguishing marks
            TextFormField(
              controller: _marksCtrl,
              maxLines: 3,
              maxLength: 500,
              decoration: InputDecoration(
                  labelText: l10n.petFieldDistinguishingMarks),
            ),
            const SizedBox(height: 16),

            // Microchip number
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: TextFormField(
                    controller: _chipCtrl,
                    decoration: InputDecoration(
                      labelText: l10n.petFieldChipNumber,
                      prefixIcon: const Icon(Icons.memory_outlined),
                    ),
                    keyboardType: TextInputType.number,
                    maxLength: 15,
                  ),
                ),
                const SizedBox(width: 8),
                _ScanButton(
                  tooltip: l10n.petScanChip,
                  onPressed: () => _scanInto(_chipCtrl),
                ),
              ],
            ),
            const SizedBox(height: 16),

            // Pet link (e.g. registry profile from the QR code)
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: TextFormField(
                    controller: _linkCtrl,
                    keyboardType: TextInputType.url,
                    maxLength: 500,
                    decoration: InputDecoration(
                      labelText: l10n.petFieldRegistryLink,
                      prefixIcon: const Icon(Icons.link_rounded),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                _ScanButton(
                  tooltip: l10n.petScanChip,
                  onPressed: () => _scanInto(_linkCtrl),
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
    PetSpecies.fish,
    PetSpecies.other,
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
              gradient: isSelected ? species.gradient : null,
              color: isSelected ? null : colorScheme.surface,
              borderRadius: BorderRadius.circular(18),
              border: Border.all(
                color: Colors.transparent,
                width: 2,
              ),
            ),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                SvgPicture.asset(
                  species.svgAsset!,
                  width: 56,
                  height: 56,
                  colorFilter: ColorFilter.mode(
                    isSelected ? Colors.white : const Color(0xFFB39DDB),
                    BlendMode.srcIn,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  species.label(l10n),
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: isSelected
                        ? FontWeight.w600
                        : FontWeight.normal,
                    color: isSelected ? Colors.white : colorScheme.onSurface,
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

/// Round photo slot: the picked / current photo, or a camera icon on the
/// species' soft colour.
class _PhotoPicker extends StatelessWidget {
  const _PhotoPicker({
    required this.species,
    required this.image,
    required this.onTap,
  });

  final PetSpecies species;
  final ImageProvider? image;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return Semantics(
      button: true,
      label: l10n.petFieldPhoto,
      child: GestureDetector(
        onTap: onTap,
        child: Container(
          width: 116,
          height: 116,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: species.color.withValues(alpha: 0.12),
            border: Border.all(
              color: species.color.withValues(alpha: 0.35),
              width: 2,
            ),
            image: image == null
                ? null
                : DecorationImage(
                    image: image!,
                    fit: BoxFit.cover,
                    // Offline and not cached: leave the circle empty instead
                    // of reporting an uncaught image error.
                    onError: (e, _) => debugPrint('pet photo failed: $e'),
                  ),
          ),
          child: image == null
              ? Icon(Icons.add_a_photo_outlined, size: 34, color: species.color)
              : null,
        ),
      ),
    );
  }
}

/// Small white pill with an icon (camera / gallery).
class _SoftButton extends StatelessWidget {
  const _SoftButton({
    required this.icon,
    required this.label,
    required this.onTap,
    this.danger = false,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  /// Destructive action (remove photo): danger colours.
  final bool danger;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = AppColors.of(context);
    final fg = danger ? colors.dangerFg : null;
    return Material(
      color: danger ? colors.dangerBg : theme.colorScheme.surface,
      shape: const StadiumBorder(),
      child: InkWell(
        customBorder: const StadiumBorder(),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 18, color: fg),
              const SizedBox(width: 6),
              Text(label,
                  style: theme.textTheme.labelLarge
                      ?.copyWith(fontWeight: FontWeight.w700, color: fg)),
            ],
          ),
        ),
      ),
    );
  }
}

class _FieldLabel extends StatelessWidget {
  const _FieldLabel(this.text);
  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(left: 4, bottom: 6),
      child: Text(
        text,
        style: Theme.of(context)
            .textTheme
            .labelLarge
            ?.copyWith(fontWeight: FontWeight.w700),
      ),
    );
  }
}

/// QR-scan button as tall as the text field next to it next to the chip / link fields.
class _ScanButton extends StatelessWidget {
  const _ScanButton({required this.tooltip, required this.onPressed});

  final String tooltip;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Tooltip(
      message: tooltip,
      child: Material(
        color: scheme.primaryContainer,
        borderRadius: BorderRadius.circular(14),
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: onPressed,
          child: SizedBox.square(
            dimension: 56,
            child: Icon(Icons.qr_code_scanner_rounded,
                color: scheme.onPrimaryContainer),
          ),
        ),
      ),
    );
  }
}
