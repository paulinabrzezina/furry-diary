import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/router/app_router.dart';
import '../../../l10n/app_localizations.dart';
import '../data/pet_repository.dart';
import '../domain/pet_model.dart';
import '../domain/pet_species.dart';

final _petsListProvider = StreamProvider<List<Pet>>(
  (ref) => ref.watch(petRepositoryProvider).watchPets(),
);

class PetsListScreen extends ConsumerWidget {
  const PetsListScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final petsAsync = ref.watch(_petsListProvider);

    return Scaffold(
      appBar: AppBar(
        title: Text(l10n.petsListTitle),
        actions: [
          IconButton(
            icon: const Icon(Icons.add),
            onPressed: () => context.push(AppRoutes.petAdd),
          ),
        ],
      ),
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

          return GridView.builder(
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 80),
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 2,
              crossAxisSpacing: 8,
              mainAxisSpacing: 8,
              childAspectRatio: 0.88,
            ),
            itemCount: pets.length,
            itemBuilder: (_, i) => _PetCard(pet: pets[i]),
          );
        },
      ),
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
            // Zdjęcie — stałe proporcje 1.2:1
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
                            fontSize: 48,
                            fontWeight: FontWeight.w600,
                            color: Colors.white,
                          ),
                        ),
                      ),
                    ),
            ),
            // Opis
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 6, 8, 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Text(
                    pet.name,
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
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
