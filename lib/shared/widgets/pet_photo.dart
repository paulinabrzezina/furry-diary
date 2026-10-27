import 'dart:io';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../features/pets/data/pet_photo_queue.dart';
import '../../features/pets/domain/pet_model.dart';

/// The pet's photo as an image provider, or null when it has none.
///
/// A photo still waiting for upload ([petPhotoQueueProvider]) wins over
/// `photoUrl` – it is newer, and offline the pet may have no URL yet.
ImageProvider? petPhotoImage(WidgetRef ref, Pet pet) {
  final pending = ref.watch(petPhotoQueueProvider)[pet.id];
  if (pending != null) return FileImage(File(pending));
  if (pet.photoUrl != null) return CachedNetworkImageProvider(pet.photoUrl!);
  return null;
}

/// The pet's photo filling its box ([BoxFit.cover]); [placeholder] shows
/// while it loads, when it fails, and when the pet has no photo.
class PetPhoto extends ConsumerWidget {
  const PetPhoto({super.key, required this.pet, required this.placeholder});

  final Pet pet;
  final Widget placeholder;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final image = petPhotoImage(ref, pet);
    if (image == null) return placeholder;
    return Image(
      image: image,
      fit: BoxFit.cover,
      filterQuality: FilterQuality.medium,
      frameBuilder: (_, child, frame, wasSyncLoaded) =>
          wasSyncLoaded || frame != null ? child : placeholder,
      errorBuilder: (_, __, ___) => placeholder,
    );
  }
}
