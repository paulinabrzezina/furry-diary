import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/router/app_router.dart';
import '../../../core/utils/date_utils.dart';
import '../../../l10n/app_localizations.dart';
import '../../../shared/widgets/event_badge.dart';
import '../../../shared/widgets/pet_avatar.dart';
import '../../pets/data/pet_repository.dart';
import '../../pets/domain/pet_model.dart';
import '../data/event_repository.dart';
import '../domain/event_model.dart';
import '../domain/event_type.dart';

final _eventPetProvider =
    StreamProvider.autoDispose.family<Pet?, String>((ref, petId) =>
        ref.watch(petRepositoryProvider).watchPet(petId));

Color _eventDetailColor(EventType type, BuildContext context) => type.color;

class EventDetailScreen extends ConsumerWidget {
  const EventDetailScreen({super.key, required this.event});

  final PetEvent event;

  Future<void> _showVirtualActions(BuildContext context, WidgetRef ref) async {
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
                await repo.deleteOccurrence(event);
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
                await repo.deleteSeriesFromDate(
                    event.templateId!, event.dateTime);
                if (context.mounted) context.pop();
              },
            ),
            ListTile(
              leading: const Icon(Icons.delete_forever_outlined),
              title: Text(
                  isPl ? 'Usuń całą serię' : 'Delete entire series'),
              onTap: () async {
                Navigator.pop(ctx);
                await repo.deleteSeries(event.templateId!);
                if (context.mounted) context.pop();
              },
            ),
            ListTile(
              leading: const Icon(Icons.edit_outlined),
              title: Text(isPl ? 'Edytuj serię' : 'Edit series'),
              onTap: () {
                Navigator.pop(ctx);
                context.push(
                  AppRoutes.eventEdit
                      .replaceFirst(':eventId', event.templateId!),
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
    final l10n = AppLocalizations.of(context);
    final isPl = l10n.localeName == 'pl';
    final pet = ref.watch(_eventPetProvider(event.petId)).valueOrNull;
    final color = _eventDetailColor(event.type, context);
    final repo = ref.read(eventRepositoryProvider);

    return Scaffold(
      appBar: AppBar(
        title: Text(event.title),
        actions: [
          if (event.isVirtual)
            IconButton(
              icon: const Icon(Icons.more_vert),
              onPressed: () => _showVirtualActions(context, ref),
            )
          else
            IconButton(
              icon: const Icon(Icons.edit_outlined),
              onPressed: () => context.push(
                AppRoutes.eventEdit.replaceFirst(':eventId', event.id),
                extra: event,
              ),
            ),
        ],
      ),
      body: SafeArea(
        top: false,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            // Kolorowy pasek + typ
            Card(
              clipBehavior: Clip.antiAlias,
              child: IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Container(width: 8, color: color),
                    const SizedBox(width: 16),
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            event.title,
                            style: Theme.of(context)
                                .textTheme
                                .titleMedium
                                ?.copyWith(
                                  fontWeight: FontWeight.bold,
                                  decoration: event.isDone
                                      ? TextDecoration.lineThrough
                                      : null,
                                ),
                          ),
                          const SizedBox(height: 6),
                          EventBadge(type: event.type),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 12),

            // Szczegóły
            Card(
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Column(
                  children: [
                    // Zwierzę
                    if (pet != null)
                      _DetailRow(
                        icon: Icons.pets_outlined,
                        label: isPl ? 'Zwierzę' : 'Pet',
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
                      icon: Icons.calendar_today_outlined,
                      label: isPl ? 'Data' : 'Date',
                      child: Text(
                        '${AppDateUtils.formatDate(event.dateTime)}'
                        '  ·  ${AppDateUtils.formatTime(event.dateTime)}',
                        style: Theme.of(context).textTheme.bodyMedium,
                      ),
                    ),

                    // Preparat
                    if (event.product != null && event.product!.isNotEmpty)
                      _DetailRow(
                        icon: Icons.medical_services_outlined,
                        label: l10n.eventFieldProduct,
                        child: Text(event.product!,
                            style: Theme.of(context).textTheme.bodyMedium),
                      ),

                    // Choroba
                    if (event.disease != null && event.disease!.isNotEmpty)
                      _DetailRow(
                        icon: Icons.sick_outlined,
                        label: l10n.eventFieldDisease,
                        child: Text(event.disease!,
                            style: Theme.of(context).textTheme.bodyMedium),
                      ),

                    // Notatki
                    if (event.notes != null && event.notes!.isNotEmpty)
                      _DetailRow(
                        icon: Icons.notes_outlined,
                        label: l10n.eventFieldNotes,
                        child: Text(event.notes!,
                            style: Theme.of(context).textTheme.bodyMedium),
                      ),

                    // Data wykonania
                    if (event.isDone && event.doneAt != null)
                      _DetailRow(
                        icon: Icons.check_circle_outline,
                        label: isPl ? 'Wykonano' : 'Completed',
                        child: Text(
                          '${AppDateUtils.formatDate(event.doneAt!)}'
                          '  ·  ${AppDateUtils.formatTime(event.doneAt!)}',
                          style: Theme.of(context).textTheme.bodyMedium,
                        ),
                      ),

                    // Powtarzanie
                    if (event.isVirtual)
                      _DetailRow(
                        icon: Icons.repeat,
                        label: isPl ? 'Seria' : 'Series',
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
            FilledButton.icon(
              onPressed: () {
                if (event.isDone) {
                  repo.markAsUndone(event);
                } else {
                  repo.markAsDone(event);
                }
                context.pop();
              },
              icon: Icon(
                  event.isDone ? Icons.undo : Icons.check_circle_outline),
              label: Text(
                event.isDone
                    ? (isPl ? 'Oznacz jako niewykonane' : 'Mark as undone')
                    : (isPl ? 'Oznacz jako wykonane' : 'Mark as done'),
              ),
              style: event.isDone
                  ? FilledButton.styleFrom(
                      backgroundColor:
                          Theme.of(context).colorScheme.surfaceContainerHighest,
                      foregroundColor:
                          Theme.of(context).colorScheme.onSurface,
                    )
                  : null,
            ),
          ],
        ),
      ),
    );
  }
}

class _DetailRow extends StatelessWidget {
  const _DetailRow(
      {required this.icon, required this.label, required this.child});

  final IconData icon;
  final String label;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon,
              size: 18, color: Theme.of(context).colorScheme.outline),
          const SizedBox(width: 12),
          SizedBox(
            width: 90,
            child: Text(
              label,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: Theme.of(context).colorScheme.outline,
                  ),
            ),
          ),
          Expanded(child: child),
        ],
      ),
    );
  }
}
