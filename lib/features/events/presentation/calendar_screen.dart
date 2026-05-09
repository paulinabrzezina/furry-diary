import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:table_calendar/table_calendar.dart';

import '../../../core/providers/locale_provider.dart';
import '../../../core/router/app_router.dart';
import '../../../core/utils/date_utils.dart';
import '../../../l10n/app_localizations.dart';
import '../../../shared/widgets/error_view.dart';
import '../../../shared/widgets/event_tile.dart';
import '../../../shared/widgets/gradient_app_bar.dart';
import '../data/calendar_providers.dart';
import '../data/event_repository.dart';
import '../domain/event_model.dart';
import '../domain/event_type.dart';

/// Kolor markera dla danego typu zdarzenia.
Color _eventColor(EventType type, BuildContext context) => type.color;

class CalendarScreen extends ConsumerStatefulWidget {
  const CalendarScreen({super.key});

  @override
  ConsumerState<CalendarScreen> createState() => _CalendarScreenState();
}

class _CalendarScreenState extends ConsumerState<CalendarScreen> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final now = DateTime.now();
      ref.read(calendarSelectedDayProvider.notifier).state = null;
      ref.read(calendarFocusedDayProvider.notifier).state = now;
    });
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final locale = ref.watch(localeProvider).languageCode;
    final selectedDay = ref.watch(calendarSelectedDayProvider);
    final focusedDay = ref.watch(calendarFocusedDayProvider);
    final allEvents = ref.watch(eventsForMonthProvider).valueOrNull ?? [];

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
              ref.read(calendarFocusedDayProvider.notifier).state = focused;
            },
            onPageChanged: (focused) {
              ref.read(calendarFocusedDayProvider.notifier).state = focused;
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
                      l10n.calendarSelectDay,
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
    final events = ref.watch(eventsForDayProvider(day));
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
            error: (e, _) => ErrorView(error: e),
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
                cacheExtent: 400,
                prototypeItem: AppEventTile(event: list.first),
                itemBuilder: (_, i) => AppEventTile(event: list[i]),
              );
            },
          ),
        ),
      ],
    );
  }
}

