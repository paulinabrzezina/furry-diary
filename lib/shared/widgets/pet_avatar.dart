import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';

import '../../features/pets/domain/pet_model.dart';
import '../../features/pets/domain/pet_species.dart';

class PetAvatar extends StatelessWidget {
  const PetAvatar({super.key, required this.pet, this.radius = 28});

  final Pet pet;
  final double radius;

  @override
  Widget build(BuildContext context) {
    if (pet.photoUrl != null) {
      return CircleAvatar(
        radius: radius,
        backgroundImage: CachedNetworkImageProvider(pet.photoUrl!),
      );
    }

    // Fallback: inicjały imienia z kolorem zależnym od gatunku
    final trimmed = pet.name.trim();
    final initials = trimmed.isEmpty ? '?' : trimmed[0].toUpperCase();
    final bg = _speciesColor(pet.species);

    return CircleAvatar(
      radius: radius,
      backgroundColor: bg,
      child: Text(
        initials,
        style: TextStyle(
          fontSize: radius * 0.85,
          fontWeight: FontWeight.w600,
          color: Colors.white,
        ),
      ),
    );
  }

  static Color _speciesColor(PetSpecies species) => switch (species) {
        PetSpecies.cat => const Color(0xFF3D7DD8),    // blue
        PetSpecies.dog => const Color(0xFF4CAF82),    // teal green
        PetSpecies.rabbit => const Color(0xFFE07B54),  // terra cotta
        PetSpecies.hamster => const Color(0xFFD4A843), // amber
        PetSpecies.other => const Color(0xFF78909C),   // blue grey
      };
}
