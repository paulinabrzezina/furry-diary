import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../domain/event_model.dart';
import '../domain/recurrence_config.dart' show generateVirtualEvents;
import 'event_repository.dart';

/// Wybrany dzień w kalendarzu — używany też przez MainShell do FAB.
final calendarSelectedDayProvider = StateProvider<DateTime?>((ref) => null);

/// Fokusowany miesiąc kalendarza (widok tabeli).
final calendarFocusedDayProvider = StateProvider<DateTime>((ref) => DateTime.now());

/// Wirtualne wydarzenia na wyświetlany miesiąc.
/// Przeliczane tylko gdy zmienią się szablony lub miesiąc — nie przy każdej
/// emisji streamu zwykłych wydarzeń.
final _virtualEventsForMonthProvider = Provider.autoDispose<List<PetEvent>>((ref) {
  final focused = ref.watch(calendarFocusedDayProvider);
  final templates = ref.watch(eventTemplatesProvider).valueOrNull ?? [];
  final start = DateTime(focused.year, focused.month);
  final end = DateTime(focused.year, focused.month + 1);
  return generateVirtualEvents(
    templates: templates,
    from: start,
    to: end.subtract(const Duration(microseconds: 1)),
  );
});

/// Wirtualne wydarzenia na wybrany dzień (family po dacie).
final _virtualEventsForDayProvider =
    Provider.autoDispose.family<List<PetEvent>, DateTime>((ref, day) {
  final templates = ref.watch(eventTemplatesProvider).valueOrNull ?? [];
  final start = DateTime(day.year, day.month, day.day);
  final end = start.add(const Duration(days: 1));
  return generateVirtualEvents(
    templates: templates,
    from: start,
    to: end.subtract(const Duration(microseconds: 1)),
  );
});

/// Wydarzenia na wyświetlany miesiąc (markery kalendarza).
/// Scala zwykłe wydarzenia ze streamu z zakeszowanymi wirtualnymi.
final eventsForMonthProvider = StreamProvider.autoDispose<List<PetEvent>>((ref) {
  final virtual = ref.watch(_virtualEventsForMonthProvider);
  final focused = ref.watch(calendarFocusedDayProvider);

  return ref
      .watch(eventRepositoryProvider)
      .watchEventsForMonth(focused.year, focused.month)
      .map((regular) => [...regular, ...virtual]);
});

/// Wydarzenia na wybrany dzień.
/// Scala zwykłe wydarzenia ze streamu z zakeszowanymi wirtualnymi.
final eventsForDayProvider =
    StreamProvider.autoDispose.family<List<PetEvent>, DateTime>((ref, day) {
  final virtual = ref.watch(_virtualEventsForDayProvider(day));

  return ref
      .watch(eventRepositoryProvider)
      .watchEventsForDay(day)
      .map((regular) {
    final all = [...regular, ...virtual];
    all.sort((a, b) => a.dateTime.compareTo(b.dateTime));
    return all;
  });
});
