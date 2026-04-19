import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/router/app_router.dart';
import '../../../core/utils/date_utils.dart';
import '../../../l10n/app_localizations.dart';
import '../../../shared/widgets/dialog_actions.dart';
import '../../../shared/widgets/gradient_app_bar.dart';
import '../../../shared/widgets/gradient_button.dart';
import '../../../shared/widgets/pet_avatar.dart';
import '../../pets/domain/pet_model.dart';
import '../data/event_providers.dart';
import '../data/event_repository.dart';
import '../domain/event_model.dart';
import '../domain/event_type.dart';

class EventDetailScreen extends ConsumerStatefulWidget {
  const EventDetailScreen({
    super.key,
    required this.eventId,
    this.event,
  });

  final String eventId;
  final PetEvent? event;

  @override
  ConsumerState<EventDetailScreen> createState() => _EventDetailScreenState();
}

class _EventDetailScreenState extends ConsumerState<EventDetailScreen> {
  bool _deleting = false;

  Future<void> _showTemplateActions(PetEvent e) async {
    final l10n = AppLocalizations.of(context);
    final repo = ref.read(eventRepositoryProvider);
    await showModalBottomSheet<void>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.edit_outlined),
              title: Text(l10n.eventEditSeries),
              onTap: () {
                Navigator.pop(ctx);
                context.push(
                  AppRoutes.eventEdit.replaceFirst(':eventId', e.id),
                  extra: e,
                );
              },
            ),
            ListTile(
              leading: const Icon(Icons.delete_forever_outlined),
              title: Text(l10n.eventDeleteSeries),
              onTap: () async {
                Navigator.pop(ctx);
                await repo.deleteSeries(e.id);
                if (context.mounted) context.pop();
              },
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _showVirtualActions(PetEvent e) async {
    final l10n = AppLocalizations.of(context);
    final repo = ref.read(eventRepositoryProvider);
    await showModalBottomSheet<void>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.delete_outline),
              title: Text(l10n.eventDeleteOccurrence),
              onTap: () async {
                Navigator.pop(ctx);
                await repo.deleteOccurrence(e);
                if (context.mounted) context.pop();
              },
            ),
            ListTile(
              leading: const Icon(Icons.remove_circle_outline),
              title: Text(l10n.eventDeleteFromHere),
              onTap: () async {
                Navigator.pop(ctx);
                await repo.deleteSeriesFromDate(e.templateId!, e.dateTime);
                if (context.mounted) context.pop();
              },
            ),
            ListTile(
              leading: const Icon(Icons.delete_forever_outlined),
              title: Text(l10n.eventDeleteSeries),
              onTap: () async {
                Navigator.pop(ctx);
                await repo.deleteSeries(e.templateId!);
                if (context.mounted) context.pop();
              },
            ),
            ListTile(
              leading: const Icon(Icons.edit_outlined),
              title: Text(l10n.eventEditSeries),
              onTap: () {
                Navigator.pop(ctx);
                // Przekaż załadowany szablon jako extra, żeby formularz miał dane
                final template = ref.read(eventByIdProvider(e.templateId!)).valueOrNull;
                context.push(
                  AppRoutes.eventEdit.replaceFirst(':eventId', e.templateId!),
                  extra: template,
                );
              },
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _confirmDelete(PetEvent e) async {
    final l10n = AppLocalizations.of(context);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(l10n.commonConfirmDelete),
        actions: [
          DialogActions(
            cancelLabel: l10n.commonCancel,
            actionLabel: l10n.commonDelete,
            onCancel: () => Navigator.pop(ctx, false),
            onAction: () => Navigator.pop(ctx, true),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() => _deleting = true);
    try {
      await ref.read(eventRepositoryProvider).deleteEvent(e);
      if (mounted) context.pop();
    } finally {
      if (mounted) setState(() => _deleting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    // eventByIdProvider zawsze wskazuje na dokument Firestore po widget.eventId.
    // Dla wirtualnych wystąpień widget.eventId = templateId → loadedEvent to szablon.
    final loadedEvent = ref.watch(eventByIdProvider(widget.eventId)).valueOrNull;

    final PetEvent? resolved;
    if (widget.event?.isVirtual == true && loadedEvent != null) {
      // Wirtualne wystąpienie: scal aktualne dane szablonu z zamrożoną datą/isDone wystąpienia.
      // Dzięki temu zmiany serii (np. usunięcie powtarzania) natychmiast widać.
      resolved = loadedEvent.copyWith(
        dateTime: widget.event!.dateTime,
        isDone: widget.event!.isDone,
        templateId: widget.event!.templateId,
        isTemplate: false,
      );
    } else if (widget.event?.isVirtual == true) {
      resolved = widget.event;
    } else {
      resolved = loadedEvent ?? widget.event;
    }

    if (resolved == null) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    // Osobna zmienna non-nullable — Dart nie zawęża typów w domknięciach dla zmiennych
    // przypisywanych w wielu gałęziach if/else.
    final e = resolved;

    final l10n = AppLocalizations.of(context);
    final pet = e.petId != null
        ? ref.watch(eventPetProvider(e.petId!)).valueOrNull
        : null;
    final repo = ref.read(eventRepositoryProvider);

    return Scaffold(
      appBar: GradientAppBar(
        title: Text(e.title),
        actions: [
          if (e.isVirtual)
            IconButton(
              icon: const Icon(Icons.more_vert),
              onPressed: () => _showVirtualActions(e),
            )
          else if (e.isTemplate)
            IconButton(
              icon: const Icon(Icons.more_vert),
              onPressed: () => _showTemplateActions(e),
            )
          else ...[
            IconButton(
              icon: const Icon(Icons.edit_outlined),
              onPressed: () => context.push(
                AppRoutes.eventEdit.replaceFirst(':eventId', e.id),
                extra: e,
              ),
            ),
            IconButton(
              icon: _deleting
                  ? const SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                    )
                  : const Icon(Icons.delete_outlined),
              onPressed: _deleting ? null : () => _confirmDelete(e),
            ),
          ],
        ],
      ),
      body: SafeArea(
        top: false,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            // Awatar zwierzaka na górze
            if (pet != null) ...[
              Center(
                child: Column(
                  children: [
                    PetAvatar(pet: pet, radius: 44),
                    const SizedBox(height: 8),
                    Text(
                      pet.name,
                      style: Theme.of(context).textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w600,
                          ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
            ],

            // Tytuł + szczegóły — jedna karta
            Card(
              elevation: 3,
              shadowColor: Colors.black.withValues(alpha: 0.12),
              child: Column(
                children: [
                  // Tytuł
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: Text(
                        e.title,
                        style: Theme.of(context).textTheme.titleMedium?.copyWith(
                              fontWeight: FontWeight.bold,
                            ),
                      ),
                    ),
                  ),

                  Divider(
                    height: 1,
                    indent: 16,
                    endIndent: 16,
                    color: Theme.of(context).colorScheme.outlineVariant.withValues(alpha: 0.45),
                  ),

                  // Szczegóły
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: Column(
                      children: [
                        // Typ wydarzenia — pierwsza pozycja
                        _DetailRow(
                          icon: Icon(e.type.icon, size: 18, color: e.type.color),
                          child: Text(
                            e.type.label(l10n),
                            style: Theme.of(context).textTheme.bodyMedium,
                          ),
                        ),

                        // Data i czas
                        _DetailRow(
                          icon: const Icon(Icons.calendar_today_outlined, size: 18, color: Color(0xFF7925B8)),
                          child: Text(
                            '${AppDateUtils.formatDate(e.dateTime)}'
                            '  ·  ${AppDateUtils.formatTime(e.dateTime)}',
                            style: Theme.of(context).textTheme.bodyMedium,
                          ),
                        ),

                        // Preparat
                        if (e.product != null && e.product!.isNotEmpty)
                          _DetailRow(
                            icon: const Icon(Icons.medical_services_outlined, size: 18, color: Color(0xFF7925B8)),
                            child: Text(e.product!,
                                style: Theme.of(context).textTheme.bodyMedium),
                          ),

                        // Choroba
                        if (e.disease != null && e.disease!.isNotEmpty)
                          _DetailRow(
                            icon: const Icon(Icons.sick_outlined, size: 18, color: Color(0xFF7925B8)),
                            child: Text(e.disease!,
                                style: Theme.of(context).textTheme.bodyMedium),
                          ),

                        // Notatki
                        if (e.notes != null && e.notes!.isNotEmpty)
                          _DetailRow(
                            icon: const Icon(Icons.notes_outlined, size: 18, color: Color(0xFF7925B8)),
                            child: Text(e.notes!,
                                style: Theme.of(context).textTheme.bodyMedium),
                          ),

                        // Data wykonania
                        if (e.isDone && e.doneAt != null)
                          _DetailRow(
                            icon: const Icon(Icons.check_circle_outline, size: 18, color: Color(0xFF7925B8)),
                            child: Text(
                              '${AppDateUtils.formatDate(e.doneAt!)}'
                              '  ·  ${AppDateUtils.formatTime(e.doneAt!)}',
                              style: Theme.of(context).textTheme.bodyMedium,
                            ),
                          ),

                        // Powtarzanie
                        if (e.recurrence != null)
                          _DetailRow(
                            icon: const Icon(Icons.repeat, size: 18, color: Color(0xFF7925B8)),
                            child: Text(
                              e.recurrence!.describe(l10n),
                              style: Theme.of(context).textTheme.bodyMedium,
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),

            // Przycisk done/undone
            if (e.isDone)
              OutlinedButton.icon(
                onPressed: () {
                  repo.markAsUndone(e);
                  context.pop();
                },
                icon: const Icon(Icons.undo),
                label: Text(l10n.eventMarkUndone),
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
                  repo.markAsDone(e);
                  context.pop();
                },
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    const Icon(Icons.check_circle_outline),
                    const SizedBox(width: 8),
                    Text(l10n.eventIsDone),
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
