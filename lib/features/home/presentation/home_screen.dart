import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/router/app_router.dart';
import '../../../l10n/app_localizations.dart';
import '../../../shared/widgets/error_view.dart';
import '../../../shared/widgets/event_tile.dart';
import '../../../shared/widgets/gradient_app_bar.dart';
import '../../../shared/widgets/paw_svg_icon.dart';
import '../../../shared/widgets/polaroid_pet_card.dart';
import '../../events/data/event_repository.dart';
import '../../events/domain/event_model.dart';
import '../../pets/data/pet_repository.dart';
import '../../pets/domain/pet_model.dart';

class HomeScreen extends ConsumerWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final petsAsync = ref.watch(petsStreamProvider);
    final upcomingAsync = ref.watch(upcomingEventsProvider);

    return Scaffold(
      appBar: GradientAppBar(title: Text(l10n.navHome)),
      body: petsAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => ErrorView(error: e),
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
                  const SizedBox(height: 16),
                  OutlinedButton(
                    onPressed: () => context.push(AppRoutes.petAdd),
                    child: Text(l10n.petAddButton),
                  ),
                ],
              ),
            );
          }

          final upcoming = upcomingAsync.valueOrNull ?? [];
          final overdue = ref.watch(overdueEventsProvider);
          return ListView(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
            children: [
              if (overdue.isNotEmpty) ...[
                _SectionHeader(
                  icon: Icon(Icons.warning_amber_outlined, size: 18, color: Theme.of(context).colorScheme.error),
                  title: l10n.eventsOverdue,
                  titleColor: Theme.of(context).colorScheme.error,
                ),
                const SizedBox(height: 8),
                ...overdue.map((e) => AppEventTile(event: e)),
                const SizedBox(height: 20),
              ],
              if (upcoming.isNotEmpty) ...[
                _SectionHeader(
                  icon: Icon(Icons.event_outlined, size: 18, color: Theme.of(context).colorScheme.primary),
                  title: l10n.eventsListTitle,
                ),
                const SizedBox(height: 8),
                ...upcoming.map((e) => AppEventTile(event: e)),
                const SizedBox(height: 20),
              ],

              _SectionHeader(
                icon: PawSvgIcon(size: 18, color: Theme.of(context).colorScheme.primary),
                title: l10n.petsListTitle,
              ),
              const SizedBox(height: 8),
              GridView.builder(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: 3,
                  crossAxisSpacing: 6,
                  mainAxisSpacing: 3,
                  childAspectRatio: 0.86,
                ),
                itemCount: pets.length,
                itemBuilder: (_, i) => PolaroidPetCard(pet: pets[i], iconSize: 48),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _SectionHeader extends StatelessWidget {
  const _SectionHeader({required this.icon, required this.title, this.titleColor});
  final Widget icon;
  final String title;
  final Color? titleColor;

  @override
  Widget build(BuildContext context) {
    final color = titleColor ?? Theme.of(context).colorScheme.primary;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Padding(
          padding: const EdgeInsets.only(bottom: 2),
          child: icon,
        ),
        const SizedBox(width: 8),
        Text(
          title,
          style: Theme.of(context).textTheme.titleSmall?.copyWith(
                color: color,
                fontWeight: FontWeight.bold,
              ),
        ),
      ],
    );
  }
}
