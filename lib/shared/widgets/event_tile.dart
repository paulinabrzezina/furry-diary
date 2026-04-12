import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/providers/locale_provider.dart';
import '../../core/router/app_router.dart';
import '../../core/utils/date_utils.dart';
import '../../l10n/app_localizations.dart';
import '../../features/events/data/event_repository.dart';
import '../../features/events/domain/event_model.dart';
import '../../features/events/domain/event_type.dart';
import '../../features/pets/data/pet_repository.dart';
import '../../features/pets/domain/pet_model.dart';
import '../../features/pets/domain/pet_species.dart';

final _tilePetProvider =
    StreamProvider.autoDispose.family<Pet?, String>((ref, petId) =>
        ref.watch(petRepositoryProvider).watchPet(petId));

Color _tileSpeciesColor(PetSpecies species) => switch (species) {
      PetSpecies.cat => const Color(0xFF3D7DD8),
      PetSpecies.dog => const Color(0xFF4CAF82),
      PetSpecies.rabbit => const Color(0xFFE07B54),
      PetSpecies.hamster => const Color(0xFFD4A843),
      PetSpecies.other => const Color(0xFF78909C),
    };

class AppEventTile extends ConsumerWidget {
  const AppEventTile({
    super.key,
    required this.event,
    this.showPhoto = true,
    this.muted = false,
  });

  final PetEvent event;
  final bool showPhoto;
  final bool muted;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final locale = ref.watch(localeProvider).languageCode;
    final pet = showPhoto
        ? ref.watch(_tilePetProvider(event.petId)).valueOrNull
        : null;
    final repo = ref.read(eventRepositoryProvider);
    final now = DateTime.now();
    final isToday = AppDateUtils.isSameDay(event.dateTime, now);
    final dateLabel = AppDateUtils.smartDate(event.dateTime, locale: locale);
    final timeLabel = AppDateUtils.formatTime(event.dateTime);

    const double avatarSize = 62;
    const double avatarOverhang = 18;

    Widget card = Card(
      margin: EdgeInsets.zero,
      elevation: 3,
      shadowColor: Colors.black.withValues(alpha: 0.12),
      child: InkWell(
        onTap: () => context.push(
          AppRoutes.eventDetail.replaceFirst(':eventId', event.id),
          extra: event,
        ),
        child: Padding(
          padding: EdgeInsets.fromLTRB(
            showPhoto ? avatarSize + 8 : 12,
            10,
            8,
            10,
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Padding(
                          padding: const EdgeInsets.only(top: 2),
                          child: Icon(event.type.icon, size: 16, color: event.type.color),
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            event.title,
                            style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                                  fontWeight: FontWeight.w600,
                                  color: muted
                                      ? Theme.of(context).colorScheme.outline
                                      : null,
                                  decoration: event.isDone
                                      ? TextDecoration.lineThrough
                                      : null,
                                ),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 3),
                    Padding(
                      padding: const EdgeInsets.only(left: 22),
                      child: Text(
                      '$dateLabel  ·  $timeLabel',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                            color: isToday && !muted
                                ? Theme.of(context).colorScheme.error
                                : Theme.of(context).colorScheme.outline,
                            fontWeight: isToday && !muted
                                ? FontWeight.bold
                                : FontWeight.normal,
                          ),
                      ),
                    ),
                  ],
                ),
              ),
              // Checkbox — zawsze w prawym górnym rogu
              GestureDetector(
                onTap: () => event.isDone
                    ? repo.markAsUndone(event)
                    : repo.markAsDone(event),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(8, 2, 8, 0),
                  child: Icon(
                    event.isDone
                        ? Icons.check_circle
                        : Icons.circle_outlined,
                    color: Theme.of(context).colorScheme.outline,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );

    if (!showPhoto) {
      return Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: card,
      );
    }

    // Widok listy — avatar + ikona w lewym dolnym rogu
    return Padding(
      padding: const EdgeInsets.only(bottom: 8, top: avatarOverhang),
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          card,
          Positioned(
            top: -avatarOverhang,
            left: 4,
            child: _PetAvatar(pet: pet, size: avatarSize),
          ),
        ],
      ),
    );
  }
}

class _PetAvatar extends StatelessWidget {
  const _PetAvatar({required this.pet, required this.size});
  final Pet? pet;
  final double size;

  @override
  Widget build(BuildContext context) {
    final color = pet != null
        ? _tileSpeciesColor(pet!.species)
        : Theme.of(context).colorScheme.secondaryContainer;
    final initial = pet != null && pet!.name.isNotEmpty
        ? pet!.name[0].toUpperCase()
        : '?';

    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        border: Border.all(
          color: Theme.of(context).colorScheme.surface,
          width: 2,
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.12),
            blurRadius: 6,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: ClipOval(
        child: pet?.photoUrl != null
            ? CachedNetworkImage(
                imageUrl: pet!.photoUrl!,
                fit: BoxFit.cover,
              )
            : ColoredBox(
                color: color,
                child: Center(
                  child: Text(
                    initial,
                    style: const TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w600,
                      color: Colors.white,
                    ),
                  ),
                ),
              ),
      ),
    );
  }
}
