import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/router/app_router.dart';
import '../../../core/utils/date_utils.dart';
import '../../../l10n/app_localizations.dart';
import '../../../shared/widgets/gradient_app_bar.dart';
import '../../../shared/widgets/gradient_button.dart';
import '../../../shared/widgets/paw_svg_icon.dart';
import '../../../shared/widgets/pet_avatar.dart';
import '../../pets/data/pet_repository.dart';
import '../../pets/domain/pet_model.dart';
import '../data/event_repository.dart';
import '../domain/event_model.dart';
import '../domain/event_type.dart';

final _eventPetProvider =
    StreamProvider.autoDispose.family<Pet?, String>((ref, petId) =>
        ref.watch(petRepositoryProvider).watchPet(petId));


final _eventByIdProvider =
    StreamProvider.autoDispose.family<PetEvent?, String>((ref, eventId) =>
        ref.watch(eventRepositoryProvider).watchEvent(eventId));

class EventDetailScreen extends ConsumerWidget {
  const EventDetailScreen({
    super.key,
    required this.eventId,
    this.event,
  });

  final String eventId;
  final PetEvent? event;

  Future<void> _showVirtualActions(BuildContext context, WidgetRef ref, PetEvent e) async {
    final l10n = AppLocalizations.of(context);
    final isPl = l10n.localeName == 'pl';
    final repo = ref.read(eventRepositoryProvider);
    await showModalBottomSheet<void>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.delete_outline),
              title: Text(isPl
                  ? 'Usuń to wystąpienie'
                  : 'Delete this occurrence'),
              onTap: () async {
                Navigator.pop(ctx);
                await repo.deleteOccurrence(e);
                if (context.mounted) context.pop();
              },
            ),
            ListTile(
              leading: const Icon(Icons.remove_circle_outline),
              title: Text(isPl
                  ? 'Usuń to i kolejne wystąpienia'
                  : 'Delete this and future occurrences'),
              onTap: () async {
                Navigator.pop(ctx);
                await repo.deleteSeriesFromDate(e.templateId!, e.dateTime);
                if (context.mounted) context.pop();
              },
            ),
            ListTile(
              leading: const Icon(Icons.delete_forever_outlined),
              title: Text(isPl ? 'Usuń całą serię' : 'Delete entire series'),
              onTap: () async {
                Navigator.pop(ctx);
                await repo.deleteSeries(e.templateId!);
                if (context.mounted) context.pop();
              },
            ),
            ListTile(
              leading: const Icon(Icons.edit_outlined),
              title: Text(isPl ? 'Edytuj serię' : 'Edit series'),
              onTap: () {
                Navigator.pop(ctx);
                context.push(
                  AppRoutes.eventEdit.replaceFirst(':eventId', e.templateId!),
                );
              },
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final resolvedEvent = ref.watch(_eventByIdProvider(eventId)).valueOrNull ?? event;

    if (resolvedEvent == null) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }

    final l10n = AppLocalizations.of(context);
    final isPl = l10n.localeName == 'pl';
    final pet = ref.watch(_eventPetProvider(resolvedEvent.petId)).valueOrNull;
    final repo = ref.read(eventRepositoryProvider);

    return Scaffold(
      appBar: GradientAppBar(
        title: Text(resolvedEvent.title),
        actions: [
          if (resolvedEvent.isVirtual)
            IconButton(
              icon: const Icon(Icons.more_vert),
              onPressed: () => _showVirtualActions(context, ref, resolvedEvent),
            )
          else
            IconButton(
              icon: const Icon(Icons.edit_outlined),
              onPressed: () => context.push(
                AppRoutes.eventEdit.replaceFirst(':eventId', resolvedEvent.id),
                extra: resolvedEvent,
              ),
            ),
        ],
      ),
      body: SafeArea(
        top: false,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            // Ikona + tytuł
            Card(
              elevation: 3,
              shadowColor: Colors.black.withValues(alpha: 0.12),
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: Icon(resolvedEvent.type.icon, size: 20, color: resolvedEvent.type.color),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        resolvedEvent.title,
                        style: Theme.of(context)
                            .textTheme
                            .titleMedium
                            ?.copyWith(
                              fontWeight: FontWeight.bold,
                              decoration: resolvedEvent.isDone
                                  ? TextDecoration.lineThrough
                                  : null,
                            ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 12),

            // Szczegóły
            Card(
              elevation: 3,
              shadowColor: Colors.black.withValues(alpha: 0.12),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Column(
                  children: [
                    // Zwierzę
                    if (pet != null)
                      _DetailRow(
                        icon: PawSvgIcon(size: 18, color: const Color(0xFF7925B8)),
                        child: Row(
                          children: [
                            PetAvatar(pet: pet, radius: 12),
                            const SizedBox(width: 8),
                            Text(pet.name,
                                style: Theme.of(context).textTheme.bodyMedium),
                          ],
                        ),
                      ),

                    // Data i czas
                    _DetailRow(
                      icon: const Icon(Icons.calendar_today_outlined, size: 18, color: Color(0xFF7925B8)),
                      child: Text(
                        '${AppDateUtils.formatDate(resolvedEvent.dateTime)}'
                        '  ·  ${AppDateUtils.formatTime(resolvedEvent.dateTime)}',
                        style: Theme.of(context).textTheme.bodyMedium,
                      ),
                    ),

                    // Preparat
                    if (resolvedEvent.product != null && resolvedEvent.product!.isNotEmpty)
                      _DetailRow(
                        icon: const Icon(Icons.medical_services_outlined, size: 18, color: Color(0xFF7925B8)),
                        child: Text(resolvedEvent.product!,
                            style: Theme.of(context).textTheme.bodyMedium),
                      ),

                    // Choroba
                    if (resolvedEvent.disease != null && resolvedEvent.disease!.isNotEmpty)
                      _DetailRow(
                        icon: const Icon(Icons.sick_outlined, size: 18, color: Color(0xFF7925B8)),
                        child: Text(resolvedEvent.disease!,
                            style: Theme.of(context).textTheme.bodyMedium),
                      ),

                    // Notatki
                    if (resolvedEvent.notes != null && resolvedEvent.notes!.isNotEmpty)
                      _DetailRow(
                        icon: const Icon(Icons.notes_outlined, size: 18, color: Color(0xFF7925B8)),
                        child: Text(resolvedEvent.notes!,
                            style: Theme.of(context).textTheme.bodyMedium),
                      ),

                    // Data wykonania
                    if (resolvedEvent.isDone && resolvedEvent.doneAt != null)
                      _DetailRow(
                        icon: const Icon(Icons.check_circle_outline, size: 18, color: Color(0xFF7925B8)),
                        child: Text(
                          '${AppDateUtils.formatDate(resolvedEvent.doneAt!)}'
                          '  ·  ${AppDateUtils.formatTime(resolvedEvent.doneAt!)}',
                          style: Theme.of(context).textTheme.bodyMedium,
                        ),
                      ),

                    // Powtarzanie
                    if (resolvedEvent.isVirtual)
                      _DetailRow(
                        icon: const Icon(Icons.repeat, size: 18, color: Color(0xFF7925B8)),
                        child: Text(
                          isPl ? 'Wydarzenie cykliczne' : 'Recurring event',
                          style: Theme.of(context).textTheme.bodyMedium,
                        ),
                      ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 16),

            // Przycisk done/undone
            if (resolvedEvent.isDone)
              OutlinedButton.icon(
                onPressed: () {
                  repo.markAsUndone(resolvedEvent);
                  context.pop();
                },
                icon: const Icon(Icons.undo),
                label: Text(isPl ? 'Oznacz jako niewykonane' : 'Mark as undone'),
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size(double.infinity, 48),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(8),
                  ),
                ),
              )
            else
              GradientButton(
                onPressed: () {
                  repo.markAsDone(resolvedEvent);
                  context.pop();
                },
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    const Icon(Icons.check_circle_outline),
                    const SizedBox(width: 8),
                    Text(isPl ? 'Oznacz jako wykonane' : 'Mark as done'),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _DetailRow extends StatelessWidget {
  const _DetailRow({required this.icon, required this.child});

  final Widget icon;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          icon,
          const SizedBox(width: 12),
          Expanded(child: child),
        ],
      ),
    );
  }
}
