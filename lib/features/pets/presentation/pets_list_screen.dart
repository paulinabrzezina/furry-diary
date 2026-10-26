import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/router/app_router.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/main_shell.dart';
import '../../../l10n/app_localizations.dart';
import '../../../shared/widgets/error_view.dart';
import '../../../shared/widgets/empty_pets.dart';
import '../../../shared/widgets/pet_cards.dart';
import '../../../shared/widgets/screen_header.dart';
import '../../events/data/event_repository.dart';
import '../data/pet_repository.dart';

class PetsListScreen extends ConsumerWidget {
  const PetsListScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final petsAsync = ref.watch(petsStreamProvider);
    final overduePets = ref.watch(overduePetIdsProvider);
    final pets = petsAsync.valueOrNull;

    String? subtitle;
    if (pets != null && pets.isNotEmpty) {
      final withOverdue = pets.where((p) => overduePets.contains(p.id)).length;
      subtitle = [
        l10n.petsCount(pets.length),
        if (withOverdue > 0) l10n.petsWithOverdue(withOverdue),
      ].join(' · ');
    }

    return Scaffold(
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ScreenHeader(
            title: l10n.navPets,
            subtitle: subtitle,
            trailing: _AddPetButton(
              label: l10n.commonAdd,
              tooltip: l10n.petsAddButton,
              onTap: () => context.push(AppRoutes.petAdd),
            ),
          ),
          Expanded(
            child: petsAsync.when(
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (e, _) => ErrorView(error: e),
              data: (pets) {
                if (pets.isEmpty) {
                  return const EmptyPets();
                }

                return GridView.builder(
                  padding: const EdgeInsets.fromLTRB(
                      AppTheme.screenGutter, 14, AppTheme.screenGutter, kFloatingNavClearance),
                  gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: 2,
                    crossAxisSpacing: 12,
                    mainAxisSpacing: 12,
                    childAspectRatio: 0.82,
                  ),
                  itemCount: pets.length,
                  itemBuilder: (_, i) => PetGridCard(
                    pet: pets[i],
                    hasOverdue: overduePets.contains(pets[i].id),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

/// Gradient "+ Add" pill in the header.
class _AddPetButton extends StatelessWidget {
  const _AddPetButton({
    required this.label,
    required this.tooltip,
    required this.onTap,
  });

  final String label;
  final String tooltip;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: Semantics(
        button: true,
        label: tooltip,
        excludeSemantics: true,
        child: GestureDetector(
          onTap: onTap,
          child: Container(
            height: 44,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            decoration: BoxDecoration(
              gradient: AppTheme.gradientAccent,
              borderRadius: BorderRadius.circular(22),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.add_rounded, color: Colors.white, size: 20),
                const SizedBox(width: 6),
                Text(
                  label,
                  style: Theme.of(context).textTheme.labelLarge?.copyWith(
                        color: Colors.white,
                        fontWeight: FontWeight.w700,
                      ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
