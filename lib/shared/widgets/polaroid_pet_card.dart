import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../core/router/app_router.dart';
import '../../features/pets/domain/pet_model.dart';
import '../../features/pets/domain/pet_species.dart';

class PolaroidPetCard extends StatelessWidget {
  const PolaroidPetCard({super.key, required this.pet});

  final Pet pet;

  static Color _speciesColor(PetSpecies species) => switch (species) {
        PetSpecies.cat => const Color(0xFF3D7DD8),
        PetSpecies.dog => const Color(0xFF4CAF82),
        PetSpecies.rabbit => const Color(0xFFE07B54),
        PetSpecies.hamster => const Color(0xFFD4A843),
        PetSpecies.other => const Color(0xFF78909C),
      };

  static String _speciesEmoji(PetSpecies species) => switch (species) {
        PetSpecies.cat => '🐱',
        PetSpecies.dog => '🐶',
        PetSpecies.rabbit => '🐰',
        PetSpecies.hamster => '🐹',
        PetSpecies.other => '🐾',
      };

  @override
  Widget build(BuildContext context) {
    final initials = pet.name.trim().isEmpty
        ? '?'
        : pet.name.trim()[0].toUpperCase();

    return GestureDetector(
      onTap: () => context.push(
        AppRoutes.petDetail.replaceFirst(':petId', pet.id),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Stack(
            clipBehavior: Clip.none,
            children: [
              // Zdjęcie — bez białego tła, zaokrąglone rogi
              ClipRRect(
                borderRadius: BorderRadius.circular(10),
                child: AspectRatio(
                  aspectRatio: 1,
                  child: pet.photoUrl != null
                      ? CachedNetworkImage(
                          imageUrl: pet.photoUrl!,
                          fit: BoxFit.cover,
                        )
                      : ColoredBox(
                          color: _speciesColor(pet.species),
                          child: Center(
                            child: Text(
                              initials,
                              style: const TextStyle(
                                fontSize: 36,
                                fontWeight: FontWeight.w600,
                                color: Colors.white,
                              ),
                            ),
                          ),
                        ),
                ),
              ),
              // Emoji gatunku — lewy górny róg
              Positioned(
                top: 6,
                left: 6,
                child: Text(
                  _speciesEmoji(pet.species),
                  style: const TextStyle(fontSize: 16),
                ),
              ),
              // Pill z imieniem — nachodzi na dół zdjęcia
              Positioned(
                bottom: -16,
                left: 10,
                right: 10,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(20),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.12),
                        blurRadius: 8,
                        offset: const Offset(0, 2),
                      ),
                    ],
                  ),
                  child: Text(
                    pet.name,
                    style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: Color(0xFF1A0630),
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.center,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
        ],
      ),
    );
  }
}
