import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:go_router/go_router.dart';

import '../../core/router/app_router.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/date_utils.dart';
import '../../features/pets/domain/pet_model.dart';
import '../../l10n/app_localizations.dart';

void _openPet(BuildContext context, Pet pet) =>
    context.push(AppRoutes.petDetail.replaceFirst(':petId', pet.id));

/// Short age for a card: "5 lat" / "7 miesięcy".
String? petShortAge(Pet pet, AppLocalizations l10n) {
  final birth = pet.birthDate;
  if (birth == null) return null;
  final years = AppDateUtils.ageInYears(birth);
  return years >= 1
      ? l10n.petAgeYears(years)
      : l10n.petAgeMonths(AppDateUtils.ageInMonths(birth));
}

/// The pet's photo, or its species artwork on the species gradient.
class PetPicture extends StatelessWidget {
  const PetPicture({super.key, required this.pet, this.iconSize = 56});

  final Pet pet;
  final double iconSize;

  @override
  Widget build(BuildContext context) {
    final fallback = DecoratedBox(
      decoration: BoxDecoration(gradient: pet.species.gradient),
    );
    if (pet.photoUrl != null) {
      return CachedNetworkImage(
        imageUrl: pet.photoUrl!,
        fit: BoxFit.cover,
        filterQuality: FilterQuality.medium,
        placeholder: (_, __) => fallback,
        errorWidget: (_, __, ___) => fallback,
      );
    }
    final svg = pet.species.svgAsset;
    return DecoratedBox(
      decoration: BoxDecoration(gradient: pet.species.gradient),
      child: Center(
        child: svg != null
            ? SvgPicture.asset(
                svg,
                width: iconSize,
                height: iconSize,
                colorFilter:
                    const ColorFilter.mode(Colors.white, BlendMode.srcIn),
              )
            : Text(
                pet.name.trim().isEmpty ? '?' : pet.name.trim()[0].toUpperCase(),
                style: TextStyle(
                  fontSize: iconSize * 0.6,
                  fontWeight: FontWeight.w700,
                  color: Colors.white,
                ),
              ),
      ),
    );
  }
}

/// Grid card on the pets tab: picture, name, species chip in the species
/// colour and an "overdue" badge when the pet has missed events.
class PetGridCard extends StatelessWidget {
  const PetGridCard({super.key, required this.pet, this.hasOverdue = false});

  final Pet pet;
  final bool hasOverdue;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final colors = AppColors.of(context);
    final age = petShortAge(pet, l10n);
    final speciesColor = pet.species.color;
    final isDark = theme.brightness == Brightness.dark;

    return Material(
      color: theme.colorScheme.surface,
      borderRadius: BorderRadius.circular(22),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => _openPet(context, pet),
        child: Padding(
          padding: const EdgeInsets.all(8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(16),
                      child: PetPicture(pet: pet, iconSize: 60),
                    ),
                    if (hasOverdue)
                      Positioned(
                        top: 8,
                        left: 8,
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 8, vertical: 4),
                          decoration: BoxDecoration(
                            color: colors.dangerFg,
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Text(
                            l10n.petOverdueBadge,
                            style: theme.textTheme.labelSmall?.copyWith(
                              color: isDark ? colors.dangerBg : Colors.white,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(6, 8, 6, 4),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      pet.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.titleMedium
                          ?.copyWith(fontWeight: FontWeight.w700),
                    ),
                    const SizedBox(height: 4),
                    Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 8, vertical: 2),
                          decoration: BoxDecoration(
                            color: speciesColor.withValues(
                                alpha: isDark ? 0.3 : 0.12),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Text(
                            pet.species.label(l10n),
                            style: theme.textTheme.labelSmall?.copyWith(
                              color: isDark
                                  ? Color.lerp(speciesColor, Colors.white, 0.6)
                                  : speciesColor,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                        if (age != null) ...[
                          const SizedBox(width: 6),
                          Flexible(
                            child: Text(
                              age,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.labelSmall?.copyWith(
                                color: theme.colorScheme.onSurfaceVariant,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Round avatar with the name below (home strip). A warm ring marks pets
/// with overdue events.
class PetRingAvatar extends StatelessWidget {
  const PetRingAvatar({
    super.key,
    required this.pet,
    this.hasOverdue = false,
    this.size = 66,
  });

  final Pet pet;
  final bool hasOverdue;

  /// Diameter of the ring (the name below takes the same width).
  final double size;

  static const _overdueRing = Color(0xFFC2410C);

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Semantics(
      button: true,
      label: pet.name,
      child: GestureDetector(
        onTap: () => _openPet(context, pet),
        child: SizedBox(
          width: size,
          child: Column(
            children: [
              Container(
                width: size,
                height: size,
                padding: const EdgeInsets.all(3),
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: hasOverdue
                        ? _overdueRing
                        : AppColors.of(context).outlineSoft,
                    width: 2.5,
                  ),
                ),
                child: ClipOval(child: PetPicture(pet: pet, iconSize: size * 0.45)),
              ),
              const SizedBox(height: 6),
              Text(
                pet.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.labelMedium
                    ?.copyWith(fontWeight: FontWeight.w600),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
