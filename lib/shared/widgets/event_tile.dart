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
import 'event_badge.dart';

final _tilePetProvider =
    StreamProvider.autoDispose.family<Pet?, String>((ref, petId) =>
        ref.watch(petRepositoryProvider).watchPet(petId));

Color _tileEventColor(EventType type, BuildContext context) => type.color;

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

  /// Czy pokazywać zdjęcie zwierzaka (false w widoku szczegółów zwierzaka).
  final bool showPhoto;

  /// Wygaszona wersja dla minionych/wykonanych wydarzeń.
  final bool muted;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final locale = ref.watch(localeProvider).languageCode;
    final pet = showPhoto
        ? ref.watch(_tilePetProvider(event.petId)).valueOrNull
        : null;
    final color = _tileEventColor(event.type, context);
    final repo = ref.read(eventRepositoryProvider);
    final now = DateTime.now();
    final isToday = AppDateUtils.isSameDay(event.dateTime, now);
    final dateLabel = AppDateUtils.smartDate(event.dateTime, locale: locale);
    final timeLabel = AppDateUtils.formatTime(event.dateTime);

    return Card(
      clipBehavior: Clip.antiAlias,
      margin: const EdgeInsets.only(bottom: 8),
      child: InkWell(
        onTap: () => context.push(
          AppRoutes.eventDetail.replaceFirst(':eventId', event.id),
          extra: event,
        ),
        child: SizedBox(
          height: 80,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Kolorowy pasek
              Container(width: 8, color: color),

              // Zdjęcie zwierzaka (kwadratowe)
              if (showPhoto)
                SizedBox(
                  width: 80,
                  child: pet?.photoUrl != null
                      ? CachedNetworkImage(
                          imageUrl: pet!.photoUrl!,
                          fit: BoxFit.cover,
                        )
                      : ColoredBox(
                          color: pet != null
                              ? _tileSpeciesColor(pet.species)
                              : Theme.of(context).colorScheme.secondaryContainer,
                          child: Center(
                            child: Text(
                              pet != null && pet.name.isNotEmpty
                                  ? pet.name[0].toUpperCase()
                                  : '?',
                              style: const TextStyle(
                                fontSize: 20,
                                fontWeight: FontWeight.w600,
                                color: Colors.white,
                              ),
                            ),
                          ),
                        ),
                ),

              // Treść
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(10, 8, 4, 8),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisAlignment: MainAxisAlignment.center,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        event.title,
                        style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                              fontWeight: FontWeight.w600,
                              color: muted
                                  ? Theme.of(context).colorScheme.outline
                                  : null,
                              decoration: event.isDone
                                  ? TextDecoration.lineThrough
                                  : null,
                            ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      const SizedBox(height: 3),
                      Row(
                        children: [
                          if (showPhoto && pet != null) ...[
                            Text(
                              pet.name,
                              style: Theme.of(context).textTheme.bodySmall,
                            ),
                            Text(
                              '  ·  ',
                              style: Theme.of(context).textTheme.bodySmall,
                            ),
                          ],
                          EventBadge(type: event.type),
                        ],
                      ),
                      const SizedBox(height: 3),
                      Text(
                        '$dateLabel  ·  $timeLabel',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                              color: isToday && !muted
                                  ? Theme.of(context).colorScheme.error
                                  : Theme.of(context).colorScheme.outline,
                              fontWeight: isToday && !muted
                                  ? FontWeight.bold
                                  : FontWeight.normal,
                            ),
                      ),
                    ],
                  ),
                ),
              ),

              // Checkbox
              GestureDetector(
                onTap: () => event.isDone
                    ? repo.markAsUndone(event)
                    : repo.markAsDone(event),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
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
  }
}
