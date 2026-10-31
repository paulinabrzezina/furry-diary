import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/providers/auth_provider.dart';
import '../domain/event_model.dart';
import 'event_repository.dart';

/// Regular events for a given month – an on-demand (per-month) query,
/// independent of the main feed window so the calendar can show any month
/// (including historical ones). autoDispose: released after leaving the month.
final _regularEventsForMonthProvider =
    StreamProvider.autoDispose.family<List<PetEvent>, DateTime>((ref, month) {
  final user = ref.watch(authUserProvider).valueOrNull;
  if (user == null) return const Stream.empty();
  return ref
      .watch(eventRepositoryProvider)
      .watchEventsForMonth(month.year, month.month);
});

/// Selected day in the calendar – also used by MainShell for the FAB.
final calendarSelectedDayProvider = StateProvider<DateTime?>((ref) => null);

/// Focused calendar month (table view).
final calendarFocusedDayProvider = StateProvider<DateTime>((ref) => DateTime.now());

/// Virtual events for the displayed month.
/// Recomputed only when the templates or the month change.
final _virtualEventsForMonthProvider = Provider.autoDispose<List<PetEvent>>((ref) {
  final focused = ref.watch(calendarFocusedDayProvider);
  final start = DateTime(focused.year, focused.month);
  final end = DateTime(focused.year, focused.month + 1);
  return generateVirtualEvents(
    templates: ref.watch(eventTemplatesProvider),
    from: start,
    to: end.subtract(const Duration(microseconds: 1)),
  );
});

/// Virtual events for the selected day (family keyed by date).
final _virtualEventsForDayProvider =
    Provider.autoDispose.family<List<PetEvent>, DateTime>((ref, day) {
  final start = DateTime(day.year, day.month, day.day);
  // Next midnight, not +24 h: DST days are 23 or 25 hours long.
  final end = DateTime(day.year, day.month, day.day + 1);
  return generateVirtualEvents(
    templates: ref.watch(eventTemplatesProvider),
    from: start,
    to: end.subtract(const Duration(microseconds: 1)),
  );
});

/// Events for the displayed month (calendar markers).
/// Merges regular visible events (own + co-owners') with virtual ones.
final eventsForMonthProvider =
    Provider.autoDispose<AsyncValue<List<PetEvent>>>((ref) {
  final virtual = ref.watch(_virtualEventsForMonthProvider);
  final focused = ref.watch(calendarFocusedDayProvider);
  final month = DateTime(focused.year, focused.month);

  final regular = ref.watch(_regularEventsForMonthProvider(month));
  // Series markers are computed locally – show them while the month's
  // regular events are still loading instead of an empty calendar.
  if (regular.isLoading && !regular.hasValue) return AsyncData(virtual);
  return regular.whenData((regular) => [...regular, ...virtual]);
});

/// Events for the selected day.
/// Merges regular visible events (own + co-owners') with virtual ones.
final eventsForDayProvider =
    Provider.autoDispose.family<AsyncValue<List<PetEvent>>, DateTime>((ref, day) {
  final virtual = ref.watch(_virtualEventsForDayProvider(day));
  final month = DateTime(day.year, day.month);
  final start = DateTime(day.year, day.month, day.day);
  // Next midnight, not +24 h: DST days are 23 or 25 hours long.
  final end = DateTime(day.year, day.month, day.day + 1);

  // Reuses the month listener (same family key when browsing days).
  return ref.watch(_regularEventsForMonthProvider(month)).whenData((monthRegular) {
    final regular = monthRegular.where((e) =>
        !e.dateTime.isBefore(start) && e.dateTime.isBefore(end));
    final list = [...regular, ...virtual];
    list.sort((a, b) => a.dateTime.compareTo(b.dateTime));
    return list;
  });
});
