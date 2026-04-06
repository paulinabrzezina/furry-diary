import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/router/app_router.dart';
import '../../../l10n/app_localizations.dart';
import '../../../shared/widgets/event_tile.dart';
import '../../events/data/event_repository.dart';
import '../../events/domain/event_model.dart';
import '../../pets/data/pet_repository.dart';
import '../../pets/domain/pet_model.dart';
import '../../pets/domain/pet_species.dart';

final _petsProvider = StreamProvider.autoDispose<List<Pet>>(
  (ref) => ref.watch(petRepositoryProvider).watchPets(),
);

final _upcomingProvider = StreamProvider.autoDispose<List<PetEvent>>((ref) {
  final now = DateTime.now();
  final horizon = now.add(const Duration(days: 30));
  // Szablony z dzielonego providera — ten sam listener co kalendarz
  final templates = ref.watch(eventTemplatesProvider).valueOrNull ?? [];

  return ref
      .watch(eventRepositoryProvider)
      .watchUpcomingEvents()
      .map((regular) {
    final virtual = generateVirtualEvents(
      templates: templates,
      from: now,
      to: horizon,
    ).where((e) => !e.isDone).toList();
    final all = [...regular, ...virtual];
    all.sort((a, b) => a.dateTime.compareTo(b.dateTime));
    return all.take(50).toList();
  });
});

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

          final upcoming = upcomingAsync.valueOrNull ?? [];
          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              if (upcoming.isNotEmpty) ...[
                _SectionHeader(
                  icon: Icons.event_outlined,
                  title: l10n.eventsListTitle,
                ),
                const SizedBox(height: 8),
                ...upcoming.map((e) => AppEventTile(event: e)),
                const SizedBox(height: 20),
              ],

              _SectionHeader(
                icon: Icons.pets_outlined,
                title: l10n.petsListTitle,
              ),
              const SizedBox(height: 8),
              GridView.builder(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: 3,
                  crossAxisSpacing: 8,
                  mainAxisSpacing: 8,
                  childAspectRatio: 0.82,
                ),
                itemCount: pets.length,
                itemBuilder: (_, i) => _PetCard(pet: pets[i]),
              ),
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

class _PetCard extends StatelessWidget {
  const _PetCard({required this.pet});
  final Pet pet;

  static Color _speciesColor(PetSpecies species) => switch (species) {
        PetSpecies.cat => const Color(0xFF3D7DD8),
        PetSpecies.dog => const Color(0xFF4CAF82),
        PetSpecies.rabbit => const Color(0xFFE07B54),
        PetSpecies.hamster => const Color(0xFFD4A843),
        PetSpecies.other => const Color(0xFF78909C),
      };

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final initials = pet.name.trim().isEmpty
        ? '?'
        : pet.name.trim()[0].toUpperCase();

    return Card(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => context.push(
          AppRoutes.petDetail.replaceFirst(':petId', pet.id),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            AspectRatio(
              aspectRatio: 1.2,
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
                            fontSize: 32,
                            fontWeight: FontWeight.w600,
                            color: Colors.white,
                          ),
                        ),
                      ),
                    ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(6, 4, 6, 2),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Text(
                    pet.name,
                    style: Theme.of(context).textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.center,
                  ),
                  Text(
                    pet.species.label(l10n),
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: Theme.of(context).colorScheme.outline,
                        ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.center,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
