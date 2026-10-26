import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:table_calendar/table_calendar.dart';

import '../../../core/providers/locale_provider.dart';
import '../../../core/router/app_router.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/date_utils.dart';
import '../../../core/widgets/main_shell.dart';
import '../../../l10n/app_localizations.dart';
import '../../../shared/widgets/error_view.dart';
import '../../../shared/widgets/event_tile.dart';
import '../../../shared/widgets/filter_pills.dart';
import '../../../shared/widgets/screen_header.dart';
import '../data/calendar_providers.dart';
import '../data/event_repository.dart';
import '../domain/event_model.dart';
import '../domain/event_type.dart';

class CalendarScreen extends ConsumerStatefulWidget {
  const CalendarScreen({super.key});

  @override
  ConsumerState<CalendarScreen> createState() => _CalendarScreenState();
}

class _CalendarScreenState extends ConsumerState<CalendarScreen> {
  /// null = all types.
  EventType? _typeFilter;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final now = DateTime.now();
      // Start on today with its events listed – today used to be
      // highlighted while the list below asked to "pick a day".
      ref.read(calendarSelectedDayProvider.notifier).state =
          DateTime(now.year, now.month, now.day);
      ref.read(calendarFocusedDayProvider.notifier).state = now;
    });
  }

  bool _matches(PetEvent e) => _typeFilter == null || e.type == _typeFilter;

  void _goToMonth(DateTime focused) {
    // A new month: list that month's events instead of the day picked on
    // the previous page.
    ref.read(calendarSelectedDayProvider.notifier).state = null;
    ref.read(calendarFocusedDayProvider.notifier).state = focused;
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final materialL10n = MaterialLocalizations.of(context);
    final locale = ref.watch(localeProvider).languageCode;
    final selectedDay = ref.watch(calendarSelectedDayProvider);
    final focusedDay = ref.watch(calendarFocusedDayProvider);
    final allEvents = (ref.watch(eventsForMonthProvider).valueOrNull ?? [])
        .where(_matches)
        .toList();

    return Scaffold(
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ScreenHeader(
            title: l10n.eventsCalendarTitle,
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                RoundIconButton(
                  icon: Icons.chevron_left_rounded,
                  tooltip: materialL10n.previousMonthTooltip,
                  onPressed: () => _goToMonth(
                      DateTime(focusedDay.year, focusedDay.month - 1)),
                ),
                const SizedBox(width: 6),
                RoundIconButton(
                  icon: Icons.chevron_right_rounded,
                  tooltip: materialL10n.nextMonthTooltip,
                  onPressed: () => _goToMonth(
                      DateTime(focusedDay.year, focusedDay.month + 1)),
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          EventTypeFilterBar(
            types: EventType.values,
            selected: _typeFilter,
            onChanged: (t) => setState(() => _typeFilter = t),
          ),
          const SizedBox(height: 12),
          _MonthCard(
            locale: locale,
            focusedDay: focusedDay,
            selectedDay: selectedDay,
            events: allEvents,
            onDaySelected: (selected, focused) {
              ref.read(calendarSelectedDayProvider.notifier).state = selected;
              ref.read(calendarFocusedDayProvider.notifier).state = focused;
            },
            onPageChanged: _goToMonth,
          ),

          // The selected day's events, or – after switching months, before a
          // day is picked – all events of the visible month.
          Expanded(
            child: selectedDay == null
                ? _EventsForMonth(month: focusedDay, matches: _matches)
                : _EventsForDay(day: selectedDay, matches: _matches),
          ),
        ],
      ),
    );
  }
}

/// The month grid on a white card; today is outlined, the selected day gets
/// the accent gradient, event days get one dot per type.
class _MonthCard extends StatelessWidget {
  const _MonthCard({
    required this.locale,
    required this.focusedDay,
    required this.selectedDay,
    required this.events,
    required this.onDaySelected,
    required this.onPageChanged,
  });

  final String locale;
  final DateTime focusedDay;
  final DateTime? selectedDay;
  final List<PetEvent> events;
  final void Function(DateTime selected, DateTime focused) onDaySelected;
  final ValueChanged<DateTime> onPageChanged;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final monthLabel = toBeginningOfSentenceCase(
        DateFormat.yMMMM(locale).format(focusedDay), locale);

    Widget dayCell(DateTime day,
        {BoxDecoration? decoration, Color? color, FontWeight? weight}) {
      return Center(
        child: Container(
          width: 38,
          height: 38,
          alignment: Alignment.center,
          decoration: decoration,
          child: Text(
            '${day.day}',
            style: theme.textTheme.bodyMedium?.copyWith(
              color: color ?? scheme.onSurface,
              fontWeight: weight ?? FontWeight.w600,
            ),
          ),
        ),
      );
    }

    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 12),
      padding: const EdgeInsets.fromLTRB(8, 14, 8, 8),
      decoration: BoxDecoration(
        color: scheme.surface,
        borderRadius: BorderRadius.circular(28),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(10, 0, 10, 8),
            child: Text(
              monthLabel,
              style: theme.textTheme.titleMedium
                  ?.copyWith(fontWeight: FontWeight.w700),
            ),
          ),
          TableCalendar<PetEvent>(
            locale: locale,
            firstDay: DateTime(2020),
            lastDay: DateTime(2100),
            focusedDay: focusedDay,
            headerVisible: false,
            rowHeight: 46,
            daysOfWeekHeight: 26,
            selectedDayPredicate: (d) =>
                selectedDay != null && AppDateUtils.isSameDay(d, selectedDay!),
            calendarFormat: CalendarFormat.month,
            // Polish calendars start on Monday.
            startingDayOfWeek: locale == 'pl'
                ? StartingDayOfWeek.monday
                : StartingDayOfWeek.sunday,
            daysOfWeekStyle: DaysOfWeekStyle(
              weekdayStyle: theme.textTheme.labelSmall!.copyWith(
                color: scheme.onSurfaceVariant,
                fontWeight: FontWeight.w700,
              ),
              weekendStyle: theme.textTheme.labelSmall!.copyWith(
                color: scheme.onSurfaceVariant,
                fontWeight: FontWeight.w700,
              ),
            ),
            // Loads events for the given day (for markers)
            eventLoader: (day) => events
                .where((e) => AppDateUtils.isSameDay(e.dateTime, day))
                .toList(),
            onDaySelected: onDaySelected,
            onPageChanged: onPageChanged,
            calendarBuilders: CalendarBuilders(
              defaultBuilder: (context, day, _) => dayCell(day),
              outsideBuilder: (context, day, _) => dayCell(day,
                  color: scheme.onSurfaceVariant.withValues(alpha: 0.5),
                  weight: FontWeight.w500),
              todayBuilder: (context, day, _) => dayCell(
                day,
                color: scheme.primary,
                weight: FontWeight.w800,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: scheme.primary, width: 1.5),
                ),
              ),
              selectedBuilder: (context, day, _) => dayCell(
                day,
                color: Colors.white,
                weight: FontWeight.w800,
                decoration: BoxDecoration(
                  gradient: AppTheme.gradientAccent,
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
              // Coloured markers – one dot per unique type (max. 4)
              markerBuilder: (context, day, dayEvents) {
                if (dayEvents.isEmpty) return const SizedBox.shrink();
                final types =
                    dayEvents.map((e) => e.type).toSet().take(4).toList();
                return Positioned(
                  bottom: 1,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      for (final t in types)
                        Container(
                          width: 5,
                          height: 5,
                          margin: const EdgeInsets.symmetric(horizontal: 1),
                          decoration: BoxDecoration(
                            color: t.color,
                            shape: BoxShape.circle,
                          ),
                        ),
                    ],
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

/// Section title above the list under the calendar.
class _ListHeader extends StatelessWidget {
  const _ListHeader(this.text);
  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(AppTheme.screenGutter + 4, 16, AppTheme.screenGutter, 8),
      child: Text(
        text,
        style: Theme.of(context).textTheme.labelLarge?.copyWith(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
              fontWeight: FontWeight.w700,
            ),
      ),
    );
  }
}

/// "Free day" card, plus a shortcut to the overdue events when there are any.
class _EmptyState extends ConsumerWidget {
  const _EmptyState({required this.title, required this.body});

  final String title;
  final String body;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final colors = AppColors.of(context);
    final overdue = ref.watch(overdueEventsProvider).length;

    return ListView(
      padding: const EdgeInsets.fromLTRB(
          AppTheme.screenGutter, 0, AppTheme.screenGutter, kFloatingNavClearance),
      children: [
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: colors.outlineSoft, width: 1.5),
          ),
          child: Row(
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: scheme.primaryContainer,
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Icon(Icons.event_available_rounded,
                    color: scheme.onPrimaryContainer),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title,
                        style: theme.textTheme.titleSmall
                            ?.copyWith(fontWeight: FontWeight.w700)),
                    Text(body,
                        style: theme.textTheme.bodySmall
                            ?.copyWith(color: scheme.onSurfaceVariant)),
                  ],
                ),
              ),
            ],
          ),
        ),
        if (overdue > 0) ...[
          const SizedBox(height: 10),
          Material(
            color: colors.dangerBg,
            borderRadius: BorderRadius.circular(16),
            child: InkWell(
              borderRadius: BorderRadius.circular(16),
              onTap: () => context.go(AppRoutes.home),
              child: Padding(
                padding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        l10n.calendarOverdueShortcut(overdue),
                        style: theme.textTheme.labelLarge?.copyWith(
                          color: colors.dangerFg,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    Icon(Icons.chevron_right_rounded, color: colors.dangerFg),
                  ],
                ),
              ),
            ),
          ),
        ],
      ],
    );
  }
}

class _EventsForMonth extends ConsumerWidget {
  const _EventsForMonth({required this.month, required this.matches});
  final DateTime month;
  final bool Function(PetEvent) matches;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final locale = ref.watch(localeProvider).languageCode;
    final events = ref.watch(eventsForMonthProvider);
    final header = DateFormat.yMMMM(locale).format(month);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _ListHeader(header),
        Expanded(
          child: events.when(
            loading: () => const Center(child: CircularProgressIndicator()),
            error: (e, _) => ErrorView(error: e),
            data: (all) {
              final list = all.where(matches).toList()
                ..sort((a, b) => a.dateTime.compareTo(b.dateTime));
              if (list.isEmpty) {
                return _EmptyState(
                  title: l10n.calendarFreeDay,
                  body: l10n.calendarNoEventsInMonth,
                );
              }
              return ListView.builder(
                padding:
                    const EdgeInsets.fromLTRB(AppTheme.screenGutter, 0,
                        AppTheme.screenGutter, kFloatingNavClearance),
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

class _EventsForDay extends ConsumerWidget {
  const _EventsForDay({required this.day, required this.matches});
  final DateTime day;
  final bool Function(PetEvent) matches;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final locale = ref.watch(localeProvider).languageCode;
    final events = ref.watch(eventsForDayProvider(day));
    final smartLabel = AppDateUtils.smartDate(day, locale: locale);
    final fullDate = DateFormat.MMMMEEEEd(locale).format(day);
    final headerLabel =
        smartLabel != AppDateUtils.formatDate(day, locale: locale)
            ? '$smartLabel · $fullDate'
            : fullDate;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _ListHeader(headerLabel),
        Expanded(
          child: events.when(
            loading: () => const Center(child: CircularProgressIndicator()),
            error: (e, _) => ErrorView(error: e),
            data: (all) {
              final list = all.where(matches).toList();
              if (list.isEmpty) {
                return _EmptyState(
                  title: l10n.calendarFreeDay,
                  body: l10n.eventsEmpty,
                );
              }
              return ListView.builder(
                padding:
                    const EdgeInsets.fromLTRB(AppTheme.screenGutter, 0,
                        AppTheme.screenGutter, kFloatingNavClearance),
                itemCount: list.length,
                cacheExtent: 400,
                itemBuilder: (_, i) => AppEventTile(event: list[i]),
              );
            },
          ),
        ),
      ],
    );
  }
}
