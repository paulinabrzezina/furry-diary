import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';

import '../../features/pets/domain/pet_model.dart';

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

    final svgAsset = pet.species.svgAsset;
    final iconSize = radius * 0.9;

    return Container(
      width: radius * 2,
      height: radius * 2,
      decoration: const BoxDecoration(
        shape: BoxShape.circle,
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFFDDD8F8), Color(0xFF9480E0)],
        ),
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
