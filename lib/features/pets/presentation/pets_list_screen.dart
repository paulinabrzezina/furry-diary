import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/router/app_router.dart';
import '../../../l10n/app_localizations.dart';
import '../../../shared/widgets/gradient_app_bar.dart';
import '../../../shared/widgets/paw_svg_icon.dart';
import '../../../shared/widgets/polaroid_pet_card.dart';
import '../data/pet_repository.dart';
import '../domain/pet_model.dart';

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
      appBar: GradientAppBar(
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
                  PawSvgIcon(size: 80, color: Theme.of(context).colorScheme.outline),
                  const SizedBox(height: 16),
                  Text(l10n.petsListEmpty,
                      style: Theme.of(context).textTheme.bodyLarge),
                ],
              ),
            );
          }

          return GridView.builder(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 80),
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 2,
              crossAxisSpacing: 6,
              mainAxisSpacing: 6,
              childAspectRatio: 0.88,
            ),
            itemCount: pets.length,
            itemBuilder: (_, i) => PolaroidPetCard(pet: pets[i]),
          );
        },
      ),
    );
  }
}

