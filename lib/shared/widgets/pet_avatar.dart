import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_svg/flutter_svg.dart';

import '../../features/pets/domain/pet_model.dart';
import 'pet_photo.dart';

class PetAvatar extends ConsumerWidget {
  const PetAvatar({super.key, required this.pet, this.radius = 28});

  final Pet pet;
  final double radius;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final fallback = _speciesAvatar();
    if (petPhotoImage(ref, pet) == null) return fallback;
    // PetPhoto falls back to the species avatar while loading and when the
    // photo fails (offline, not cached) – a bare CircleAvatar reported that
    // failure as an uncaught error.
    return ClipOval(
      child: SizedBox(
        width: radius * 2,
        height: radius * 2,
        child: PetPhoto(pet: pet, placeholder: fallback),
      ),
    );
  }

  Widget _speciesAvatar() {
    final svgAsset = pet.species.svgAsset;
    final iconSize = radius * 0.9;

    return Container(
      width: radius * 2,
      height: radius * 2,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: pet.species.gradient,
      ),
      child: Center(
        child: svgAsset != null
            ? SvgPicture.asset(
                svgAsset,
                width: iconSize,
                height: iconSize,
                colorFilter: const ColorFilter.mode(Colors.white, BlendMode.srcIn),
              )
            : Text(
                pet.name.trim().isEmpty ? '?' : pet.name.trim()[0].toUpperCase(),
                style: TextStyle(
                  fontSize: radius * 0.85,
                  fontWeight: FontWeight.w600,
                  color: Colors.white,
                ),
              ),
      ),
    );
  }
}
