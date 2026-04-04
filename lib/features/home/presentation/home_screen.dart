import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/providers/locale_provider.dart';
import '../../../core/router/app_router.dart';
import '../../../core/utils/date_utils.dart';
import '../../../l10n/app_localizations.dart';
import '../../../shared/widgets/event_badge.dart';
import '../../../shared/widgets/pet_avatar.dart';
import '../../events/data/event_repository.dart';
import '../../events/domain/event_model.dart';
import '../../pets/data/pet_repository.dart';
import '../../pets/domain/pet_model.dart';

final _petsProvider = StreamProvider.autoDispose<List<Pet>>(
  (ref) => ref.watch(petRepositoryProvider).watchPets(),
);

final _upcomingProvider = StreamProvider.autoDispose<List<PetEvent>>(
  (ref) => ref.watch(eventRepositoryProvider).watchUpcomingEvents(),
);

class HomeScreen extends ConsumerWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final petsAsync = ref.watch(_petsProvider);
    final upcomingAsync = ref.watch(_upcomingProvider);

    return Scaffold(
      appBar: AppBar(title: Text(l10n.navHome)),
      body: petsAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(child: Text(e.toString())),
        data: (pets) {
          if (pets.isEmpty) {
            return Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.pets,
                      size: 80,
                      color: Theme.of(context).colorScheme.outline),
                  const SizedBox(height: 16),
                  Text(l10n.petsListEmpty,
                      style: Theme.of(context).textTheme.bodyLarge),
                ],
              ),
            );
          }

          final upcoming = (upcomingAsync.valueOrNull ?? []).take(5).toList();
          final petsById = {for (final p in pets) p.id: p};

          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              if (upcoming.isNotEmpty) ...[
                _SectionHeader(
                  icon: Icons.event_outlined,
                  title: l10n.eventsListTitle,
                ),
                const SizedBox(height: 8),
                ...upcoming.map((e) => _UpcomingEventCard(
                      event: e,
                      pet: petsById[e.petId],
                    )),
                const SizedBox(height: 20),
              ],

              _SectionHeader(
                icon: Icons.pets_outlined,
                title: l10n.petsListTitle,
              ),
              const SizedBox(height: 8),
              ...pets.map((p) => _PetCard(pet: p)),
            ],
          );
        },
      ),
    );
  }
}

class _SectionHeader extends StatelessWidget {
  const _SectionHeader({required this.icon, required this.title});
  final IconData icon;
  final String title;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Icon(icon, size: 18, color: Theme.of(context).colorScheme.primary),
        const SizedBox(width: 8),
        Text(
          title,
          style: Theme.of(context).textTheme.titleSmall?.copyWith(
                color: Theme.of(context).colorScheme.primary,
                fontWeight: FontWeight.bold,
              ),
        ),
      ],
    );
  }
}

class _UpcomingEventCard extends ConsumerWidget {
  const _UpcomingEventCard({required this.event, this.pet});
  final PetEvent event;
  final Pet? pet;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final locale = ref.watch(localeProvider).languageCode;
    final isToday = AppDateUtils.isSameDay(event.dateTime, DateTime.now());
    final dateLabel = AppDateUtils.smartDate(event.dateTime, locale: locale);

    final isDone = event.isDone;
    final swipeColor = isDone
        ? Theme.of(context).colorScheme.outline.withValues(alpha: 0.15)
        : Colors.green.withValues(alpha: 0.15);
    final swipeIcon = isDone ? Icons.undo : Icons.check;
    final swipeIconColor = isDone
        ? Theme.of(context).colorScheme.outline
        : Colors.green;

    return Dismissible(
      key: ValueKey(event.id),
      direction: DismissDirection.startToEnd,
      confirmDismiss: (_) async {
        isDone
            ? ref.read(eventRepositoryProvider).markAsUndone(event)
            : ref.read(eventRepositoryProvider).markAsDone(event);
        return false;
      },
      background: Container(
        margin: const EdgeInsets.only(bottom: 8),
        decoration: BoxDecoration(
          color: swipeColor,
          borderRadius: BorderRadius.circular(16),
        ),
        alignment: Alignment.centerLeft,
        padding: const EdgeInsets.only(left: 24),
        child: Icon(swipeIcon, color: swipeIconColor),
      ),
      child: Card(
        margin: const EdgeInsets.only(bottom: 8),
        child: ListTile(
          contentPadding:
              const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
          leading: pet != null
              ? PetAvatar(pet: pet!, radius: 22)
              : CircleAvatar(
                  radius: 22,
                  backgroundColor:
                      Theme.of(context).colorScheme.secondaryContainer,
                  child: const Icon(Icons.pets, size: 20),
                ),
          title: Text(event.title,
              style: Theme.of(context)
                  .textTheme
                  .bodyMedium
                  ?.copyWith(fontWeight: FontWeight.w600)),
          subtitle: Row(
            children: [
              if (pet != null) ...[
                Text(pet!.name,
                    style: Theme.of(context).textTheme.bodySmall),
                const Text(' · '),
              ],
              EventBadge(type: event.type),
            ],
          ),
          trailing: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                dateLabel,
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: isToday
                          ? Theme.of(context).colorScheme.error
                          : Theme.of(context).colorScheme.outline,
                      fontWeight:
                          isToday ? FontWeight.bold : FontWeight.normal,
                    ),
              ),
              Text(
                AppDateUtils.formatTime(event.dateTime),
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ],
          ),
          onTap: () => context.push(
            AppRoutes.eventEdit.replaceFirst(':eventId', event.id),
            extra: event,
          ),
        ),
      ),
    );
  }
}

class _PetCard extends StatelessWidget {
  const _PetCard({required this.pet});
  final Pet pet;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);

    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: ListTile(
        contentPadding:
            const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        leading: PetAvatar(pet: pet, radius: 28),
        title: Text(pet.name,
            style: Theme.of(context).textTheme.titleMedium),
        subtitle: Text(pet.species.label(l10n)),
        trailing: const Icon(Icons.chevron_right),
        onTap: () => context.push(
          AppRoutes.petDetail.replaceFirst(':petId', pet.id),
        ),
      ),
    );
  }
}
