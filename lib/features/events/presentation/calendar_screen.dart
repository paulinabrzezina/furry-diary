import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:table_calendar/table_calendar.dart';

import '../../../core/providers/locale_provider.dart';
import '../../../core/router/app_router.dart';
import '../../../core/utils/date_utils.dart';
import '../../../l10n/app_localizations.dart';
import '../data/event_repository.dart';
import '../domain/event_model.dart';
import '../domain/event_type.dart';

// Wybrany dzień — null oznacza że użytkownik jeszcze nie kliknął
final _selectedDayProvider = StateProvider<DateTime?>((ref) => null);

// Focused day (widok kalendarza) — oddzielny od wybranego
final _focusedDayProvider = StateProvider<DateTime>((ref) => DateTime.now());

// Markery kalendarza — tylko bieżący miesiąc, odświeżane przy nawigacji
final _eventsForMonthProvider = StreamProvider.autoDispose<List<PetEvent>>((ref) {
  final focused = ref.watch(_focusedDayProvider);
  return ref
      .watch(eventRepositoryProvider)
      .watchEventsForMonth(focused.year, focused.month);
});

final _eventsForDayProvider =
    StreamProvider.autoDispose.family<List<PetEvent>, DateTime>((ref, day) =>
        ref.watch(eventRepositoryProvider).watchEventsForDay(day));

/// Kolor markera dla danego typu zdarzenia.
Color _eventColor(EventType type, BuildContext context) => switch (type) {
      EventType.vet => Colors.red,
      EventType.medication => Colors.orange,
      EventType.vaccination => Colors.blue,
      EventType.procedure => Colors.purple,
      EventType.deworming => Colors.teal,
      EventType.grooming => Colors.pink,
      EventType.other => Theme.of(context).colorScheme.outline,
    };

class CalendarScreen extends ConsumerWidget {
  const CalendarScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final locale = ref.watch(localeProvider).languageCode;
    final selectedDay = ref.watch(_selectedDayProvider);
    final focusedDay = ref.watch(_focusedDayProvider);
    final allEvents = ref.watch(_eventsForMonthProvider).valueOrNull ?? [];

    return Scaffold(
      appBar: AppBar(title: Text(l10n.eventsCalendarTitle)),
      floatingActionButton: FloatingActionButton(
        onPressed: () => context.push(
          '${AppRoutes.eventAdd}'
          '?date=${(selectedDay ?? DateTime.now()).toIso8601String()}',
        ),
        child: const Icon(Icons.add),
      ),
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

            // Ładuje wydarzenia dla danego dnia (do markerów)
            eventLoader: (day) => allEvents
                .where((e) => AppDateUtils.isSameDay(e.dateTime, day))
                .toList(),

            onDaySelected: (selected, focused) {
              ref.read(_selectedDayProvider.notifier).state = selected;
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
                itemBuilder: (_, i) => _EventTile(event: list[i]),
              );
            },
          ),
        ),
      ],
    );
  }
}

class _EventTile extends ConsumerWidget {
  const _EventTile({required this.event});
  final PetEvent event;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final color = _eventColor(event.type, context);

    return Card(
      child: ListTile(
        leading: GestureDetector(
          onTap: () => event.isDone
              ? ref.read(eventRepositoryProvider).markAsUndone(event)
              : ref.read(eventRepositoryProvider).markAsDone(event),
          child: Icon(
            event.isDone ? Icons.check_circle : Icons.circle_outlined,
            color: event.isDone ? Colors.green : color,
          ),
        ),
        // Kolorowy pasek po lewej stronie kafelka
        contentPadding: const EdgeInsets.only(left: 12),
        title: Padding(
          padding: const EdgeInsets.only(right: 12),
          child: Row(
            children: [
              // Kolorowy pasek
              Container(
                width: 4,
                height: 48,
                decoration: BoxDecoration(
                  color: color,
                  borderRadius: const BorderRadius.only(
                    topLeft: Radius.circular(4),
                    bottomLeft: Radius.circular(4),
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      event.title,
                      style: TextStyle(
                        fontWeight: FontWeight.w600,
                        decoration: event.isDone
                            ? TextDecoration.lineThrough
                            : null,
                      ),
                    ),
                    Text(
                      '${event.type.label(l10n)} · '
                      '${AppDateUtils.formatTime(event.dateTime)}',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ],
                ),
              ),
              const Icon(Icons.chevron_right),
            ],
          ),
        ),
        onTap: () => context.push(
          AppRoutes.eventEdit.replaceFirst(':eventId', event.id),
          extra: event,
        ),
      ),
    );
  }
}
