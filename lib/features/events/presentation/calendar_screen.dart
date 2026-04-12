import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:table_calendar/table_calendar.dart';

import '../../../core/providers/locale_provider.dart';
import '../../../core/router/app_router.dart';
import '../../../core/utils/date_utils.dart';
import '../../../l10n/app_localizations.dart';
import '../../../shared/widgets/event_tile.dart';
import '../../../shared/widgets/gradient_app_bar.dart';
import '../data/event_repository.dart';
import '../domain/event_model.dart';
import '../domain/event_type.dart';

// Wybrany dzień — publiczny, używany też przez shell do pre-fill daty w formularzu
final calendarSelectedDayProvider = StateProvider<DateTime?>((ref) => null);

// Focused day (widok kalendarza) — oddzielny od wybranego
final _focusedDayProvider = StateProvider<DateTime>((ref) => DateTime.now());

// Markery kalendarza — zwykłe wydarzenia + wirtualne z szablonów.
// Szablony pobierane przez wspólny eventTemplatesProvider (1 listener Firestore).
final _eventsForMonthProvider =
    StreamProvider.autoDispose<List<PetEvent>>((ref) {
  final focused = ref.watch(_focusedDayProvider);
  // ref.watch zapewnia, że eventTemplatesProvider jest dzielony z innymi ekranami
  final templates = ref.watch(eventTemplatesProvider).valueOrNull ?? [];
  final start = DateTime(focused.year, focused.month);
  final end = DateTime(focused.year, focused.month + 1);

  return ref
      .watch(eventRepositoryProvider)
      .watchEventsForMonth(focused.year, focused.month)
      .map((regular) => [
            ...regular,
            ...generateVirtualEvents(
              templates: templates,
              from: start,
              to: end.subtract(const Duration(microseconds: 1)),
            ),
          ]);
});

final _eventsForDayProvider =
    StreamProvider.autoDispose.family<List<PetEvent>, DateTime>((ref, day) {
  final templates = ref.watch(eventTemplatesProvider).valueOrNull ?? [];
  final start = DateTime(day.year, day.month, day.day);
  final end = start.add(const Duration(days: 1));

  return ref
      .watch(eventRepositoryProvider)
      .watchEventsForDay(day)
      .map((regular) {
    final virtual = generateVirtualEvents(
      templates: templates,
      from: start,
      to: end.subtract(const Duration(microseconds: 1)),
    );
    final all = [...regular, ...virtual];
    all.sort((a, b) => a.dateTime.compareTo(b.dateTime));
    return all;
  });
});

/// Kolor markera dla danego typu zdarzenia.
Color _eventColor(EventType type, BuildContext context) => type.color;

class CalendarScreen extends ConsumerWidget {
  const CalendarScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final locale = ref.watch(localeProvider).languageCode;
    final selectedDay = ref.watch(calendarSelectedDayProvider);
    final focusedDay = ref.watch(_focusedDayProvider);
    final allEvents = ref.watch(_eventsForMonthProvider).valueOrNull ?? [];

    return Scaffold(
      appBar: GradientAppBar(title: Text(l10n.eventsCalendarTitle)),
      body: Column(
        children: [
          TableCalendar<PetEvent>(
            locale: locale,
            firstDay: DateTime(2020),
            lastDay: DateTime(2100),
            focusedDay: focusedDay,
            selectedDayPredicate: (d) =>
                selectedDay != null &&
                AppDateUtils.isSameDay(d, selectedDay),
            calendarFormat: CalendarFormat.month,
            headerStyle: const HeaderStyle(formatButtonVisible: false),

            // Ładuje wydarzenia dla danego dnia (do markerów)
            eventLoader: (day) => allEvents
                .where((e) => AppDateUtils.isSameDay(e.dateTime, day))
                .toList(),

            onDaySelected: (selected, focused) {
              ref.read(calendarSelectedDayProvider.notifier).state = selected;
              ref.read(_focusedDayProvider.notifier).state = focused;
            },
            onPageChanged: (focused) {
              ref.read(_focusedDayProvider.notifier).state = focused;
            },

            // Kolorowe markery — jeden kółko na każdy unikalny typ
            calendarBuilders: CalendarBuilders(
              markerBuilder: (context, day, events) {
                if (events.isEmpty) return const SizedBox.shrink();
                // Zbierz unikalne typy (maks. 4 markerów)
                final types = events
                    .map((e) => e.type)
                    .toSet()
                    .take(4)
                    .toList();
                return Positioned(
                  bottom: 4,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: types.map((t) {
                      return Container(
                        width: 6,
                        height: 6,
                        margin: const EdgeInsets.symmetric(horizontal: 1),
                        decoration: BoxDecoration(
                          color: _eventColor(t, context),
                          shape: BoxShape.circle,
                        ),
                      );
                    }).toList(),
                  ),
                );
              },
            ),

            calendarStyle: CalendarStyle(
              todayDecoration: BoxDecoration(
                color: Theme.of(context)
                    .colorScheme
                    .primary
                    .withValues(alpha: 0.3),
                shape: BoxShape.circle,
              ),
              selectedDecoration: BoxDecoration(
                color: Theme.of(context).colorScheme.primary,
                shape: BoxShape.circle,
              ),
            ),
          ),

          const Divider(height: 1),

          // Lista wydarzeń — widoczna dopiero po wybraniu dnia
          Expanded(
            child: selectedDay == null
                ? Center(
                    child: Text(
                      l10n.localeName == 'pl'
                          ? 'Wybierz dzień aby zobaczyć wydarzenia'
                          : 'Tap a day to see events',
                      style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                            color: Theme.of(context).colorScheme.outline,
                          ),
                    ),
                  )
                : _EventsForDay(day: selectedDay),
          ),
        ],
      ),
    );
  }
}

class _EventsForDay extends ConsumerWidget {
  const _EventsForDay({required this.day});
  final DateTime day;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final locale = ref.watch(localeProvider).languageCode;
    final events = ref.watch(_eventsForDayProvider(day));
    final smartLabel = AppDateUtils.smartDate(day, locale: locale);
    final fullDate = AppDateUtils.formatDate(day, locale: locale);
    final headerLabel = smartLabel != fullDate
        ? '$smartLabel · $fullDate'
        : fullDate;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
          child: Text(
            headerLabel,
            style: Theme.of(context).textTheme.titleSmall?.copyWith(
                  color: Theme.of(context).colorScheme.primary,
                  fontWeight: FontWeight.bold,
                ),
          ),
        ),
        Expanded(
          child: events.when(
            loading: () => const Center(child: CircularProgressIndicator()),
            error: (e, _) => Center(child: Text(e.toString())),
            data: (list) {
              if (list.isEmpty) {
                return Center(
                  child: Text(l10n.eventsEmpty,
                      style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                            color: Theme.of(context).colorScheme.outline,
                          )),
                );
              }
              return ListView.builder(
                padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
                itemCount: list.length,
                itemBuilder: (_, i) => AppEventTile(event: list[i]),
              );
            },
          ),
        ),
      ],
    );
  }
}

