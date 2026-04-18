import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:go_router/go_router.dart';

import '../../core/router/app_router.dart';
import '../../features/pets/domain/pet_model.dart';

class PolaroidPetCard extends StatelessWidget {
  const PolaroidPetCard({super.key, required this.pet, this.iconSize = 72});

  final Pet pet;
  final double iconSize;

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
                      : DecoratedBox(
                          decoration: const BoxDecoration(
                            gradient: LinearGradient(
                              begin: Alignment.topLeft,
                              end: Alignment.bottomRight,
                              colors: [Color(0xFFDDD8F8), Color(0xFF9480E0)],
                            ),
                          ),
                          child: Center(
                            child: pet.species.svgAsset != null
                                ? SvgPicture.asset(
                                    pet.species.svgAsset!,
                                    width: iconSize,
                                    height: iconSize,
                                    colorFilter: const ColorFilter.mode(
                                      Colors.white,
                                      BlendMode.srcIn,
                                    ),
                                  )
                                : Text(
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
