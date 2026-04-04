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
import '../../weight/presentation/weight_section.dart';
import '../data/pet_repository.dart';
import '../domain/pet_model.dart';
import '../domain/pet_sex.dart';

final _petDetailProvider =
    StreamProvider.autoDispose.family<Pet?, String>((ref, petId) =>
        ref.watch(petRepositoryProvider).watchPet(petId));

final _petEventsProvider =
    StreamProvider.autoDispose.family<List<PetEvent>, String>((ref, petId) =>
        ref.watch(eventRepositoryProvider).watchEventsForPet(petId));

class PetDetailScreen extends ConsumerWidget {
  const PetDetailScreen({super.key, required this.petId});

  final String petId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final petAsync = ref.watch(_petDetailProvider(petId));

    return petAsync.when(
      loading: () => const Scaffold(
          body: Center(child: CircularProgressIndicator())),
      error: (e, _) =>
          Scaffold(body: Center(child: Text(e.toString()))),
      data: (pet) {
        if (pet == null) {
          return Scaffold(
            appBar: AppBar(),
            body: const Center(child: Icon(Icons.error)),
          );
        }
        return Scaffold(
          appBar: AppBar(
            title: Text(pet.name),
            actions: [
              IconButton(
                icon: const Icon(Icons.edit_outlined),
                onPressed: () => context.push(
                  AppRoutes.petEdit.replaceFirst(':petId', pet.id),
                ),
              ),
              IconButton(
                icon: const Icon(Icons.delete_outlined),
                onPressed: () => _confirmDelete(context, ref, pet, l10n),
              ),
            ],
          ),
          body: _PetDetailBody(pet: pet),
        );
      },
    );
  }

  String _ageLabel(DateTime birthDate, AppLocalizations l10n) {
    final years = AppDateUtils.ageInYears(birthDate);
    if (years >= 1) return l10n.petAgeYears(years);
    final months = AppDateUtils.ageInMonths(birthDate);
    return l10n.petAgeMonths(months);
  }

  Future<void> _confirmDelete(
    BuildContext context,
    WidgetRef ref,
    Pet pet,
    AppLocalizations l10n,
  ) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(l10n.commonConfirmDelete),
        content: Text(l10n.petDeleteConfirm(pet.name)),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: Text(l10n.commonNo)),
          FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: Text(l10n.commonDelete)),
        ],
      ),
    );
    if (confirm == true && context.mounted) {
      context.go(AppRoutes.petsList);
      ref.read(petRepositoryProvider).deletePet(pet.id);
    }
  }
}

class _PetDetailBody extends ConsumerWidget {
  const _PetDetailBody({required this.pet});
  final Pet pet;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final locale = ref.watch(localeProvider).languageCode;
    final eventsAsync = ref.watch(_petEventsProvider(pet.id));
    final now = DateTime.now();

    final events = eventsAsync.valueOrNull ?? [];
    final upcoming = <PetEvent>[];
    final past = <PetEvent>[];
    for (final e in events) {
      if (!e.isDone && e.dateTime.isAfter(now)) {
        upcoming.add(e);
      } else {
        past.add(e);
      }
    }
    past.sort((a, b) => b.dateTime.compareTo(a.dateTime));

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        // Zdjęcie
        Center(child: PetAvatar(pet: pet, radius: 60)),
        const SizedBox(height: 24),

        // Informacje
        _InfoCard(children: [
          _InfoRow(label: l10n.petFieldName, value: pet.name),
          _InfoRow(label: l10n.petFieldSpecies, value: pet.species.label(l10n)),
          if (pet.birthDate != null) ...[
            _InfoRow(
              label: l10n.petFieldBirthDate,
              value: AppDateUtils.formatDate(pet.birthDate!, locale: locale),
            ),
            _InfoRow(label: l10n.petAge, value: _ageLabel(pet.birthDate!, l10n)),
          ],
          if (pet.sex != null)
            _InfoRow(label: l10n.petFieldSex, value: pet.sex!.label(l10n)),
          if (pet.breed != null)
            _InfoRow(label: l10n.petFieldBreed, value: pet.breed!),
          if (pet.color != null)
            _InfoRow(label: l10n.petFieldColor, value: pet.color!),
          if (pet.coatType != null)
            _InfoRow(label: l10n.petFieldCoatType, value: pet.coatType!),
          if (pet.distinguishingMarks != null)
            _InfoRow(label: l10n.petFieldDistinguishingMarks,
                value: pet.distinguishingMarks!),
          if (pet.chipNumber != null)
            _InfoRow(label: l10n.petFieldChipNumber, value: pet.chipNumber!),
        ]),
        const SizedBox(height: 16),

        // Przycisk: dodaj wydarzenie
        OutlinedButton.icon(
          onPressed: () => context.push(
            '${AppRoutes.eventAdd}?petId=${pet.id}',
          ),
          icon: const Icon(Icons.add),
          label: Text(l10n.eventsAddButton),
        ),
        const SizedBox(height: 24),

        // Waga
        const Divider(height: 32),
        WeightSection(petId: pet.id),
        const Divider(height: 32),

        // Zaplanowane wydarzenia
        if (upcoming.isNotEmpty) ...[
          _SectionHeader(
            icon: Icons.event_outlined,
            title: l10n.eventsUpcoming,
            color: Theme.of(context).colorScheme.primary,
          ),
          const SizedBox(height: 8),
          ...upcoming.map((e) => _EventTile(event: e, locale: locale, now: now)),
          const SizedBox(height: 20),
        ],

        // Przeszłe / wykonane
        if (past.isNotEmpty) ...[
          _SectionHeader(
            icon: Icons.history,
            title: l10n.eventsPast,
            color: Theme.of(context).colorScheme.outline,
          ),
          const SizedBox(height: 8),
          ...past.map((e) => _EventTile(event: e, locale: locale, muted: true, now: now)),
        ],

        if (events.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 16),
            child: Text(
              l10n.eventsEmpty,
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                    color: Theme.of(context).colorScheme.outline,
                  ),
            ),
          ),
      ],
    );
  }

  String _ageLabel(DateTime birthDate, AppLocalizations l10n) {
    final years = AppDateUtils.ageInYears(birthDate);
    if (years >= 1) return l10n.petAgeYears(years);
    final months = AppDateUtils.ageInMonths(birthDate);
    return l10n.petAgeMonths(months);
  }
}

class _SectionHeader extends StatelessWidget {
  const _SectionHeader(
      {required this.icon, required this.title, required this.color});
  final IconData icon;
  final String title;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Icon(icon, size: 18, color: color),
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

class _EventTile extends ConsumerWidget {
  const _EventTile(
      {required this.event, required this.locale, required this.now, this.muted = false});
  final PetEvent event;
  final String locale;
  final DateTime now;
  final bool muted;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isToday = AppDateUtils.isSameDay(event.dateTime, now);
    final dateLabel = AppDateUtils.smartDate(event.dateTime, locale: locale);

    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: ListTile(
        contentPadding:
            const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
        leading: GestureDetector(
          onTap: () => event.isDone
              ? ref.read(eventRepositoryProvider).markAsUndone(event)
              : ref.read(eventRepositoryProvider).markAsDone(event),
          child: event.isDone
              ? Icon(Icons.check_circle,
                  color: Theme.of(context).colorScheme.outline)
              : Icon(Icons.radio_button_unchecked,
                  color: Theme.of(context).colorScheme.primary),
        ),
        title: Text(
          event.title,
          style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                fontWeight: FontWeight.w600,
                color: muted
                    ? Theme.of(context).colorScheme.outline
                    : null,
              ),
        ),
        subtitle: Align(
          alignment: Alignment.centerLeft,
          child: EventBadge(type: event.type),
        ),
        trailing: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Text(
              dateLabel,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: isToday && !muted
                        ? Theme.of(context).colorScheme.error
                        : Theme.of(context).colorScheme.outline,
                    fontWeight: isToday && !muted
                        ? FontWeight.bold
                        : FontWeight.normal,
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
    );
  }
}

class _InfoCard extends StatelessWidget {
  const _InfoCard({required this.children});
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Card(
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Column(children: children),
        ),
      );
}

class _InfoRow extends StatelessWidget {
  const _InfoRow({required this.label, required this.value});
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              width: 140,
              child: Text(label,
                  style: Theme.of(context)
                      .textTheme
                      .bodySmall
                      ?.copyWith(
                          color: Theme.of(context).colorScheme.outline)),
            ),
            Expanded(
              child: Text(value,
                  style: Theme.of(context).textTheme.bodyMedium),
            ),
          ],
        ),
      );
}
