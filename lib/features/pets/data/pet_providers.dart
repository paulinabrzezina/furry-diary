import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../events/data/event_repository.dart';
import '../../events/domain/event_model.dart';
import '../domain/pet_model.dart';
import 'pet_repository.dart';

/// Szczegóły zwierzaka po ID.
final petDetailProvider =
    StreamProvider.autoDispose.family<Pet?, String>((ref, petId) =>
        ref.watch(petRepositoryProvider).watchPet(petId));

/// Wydarzenia przypisane do zwierzaka.
///
/// Dla serii fixed (szablony): generuje wirtualne wykonane wystąpienia
/// z recurrenceCompletions + dokładnie 1 następne zaplanowane.
/// Dla afterDone i pojedynczych: zwraca dokumenty Firestore bezpośrednio.
final petEventsProvider =
    StreamProvider.autoDispose.family<List<PetEvent>, String>((ref, petId) {
  final allTemplates = ref.watch(eventTemplatesProvider).valueOrNull ?? [];
  final petTemplates = allTemplates.where((t) => t.petId == petId).toList();
  final now = DateTime.now();

  final overdueFrom = now.subtract(const Duration(days: 90));
  final virtual = <PetEvent>[];
  for (final tmpl in petTemplates) {
    final rec = tmpl.recurrence;
    if (rec == null) continue;

    // Historia: wirtualne wystąpienia oznaczone jako wykonane
    for (final key in tmpl.recurrenceCompletions) {
      final dt = _parseDateKey(key, tmpl.dateTime);
      virtual.add(tmpl.copyWith(
        dateTime: dt,
        isDone: true,
        templateId: tmpl.id,
        isTemplate: false,
      ));
    }

    // Zaległe: przeszłe niewykonane wystąpienia (okno 90 dni wstecz)
    final overdueOccurrences = generateVirtualEvents(
      templates: [tmpl],
      from: overdueFrom,
      to: now,
    ).where((e) => !e.isDone).toList();
    virtual.addAll(overdueOccurrences);

    // 1 następne zaplanowane wystąpienie (pomijamy wyjątki i ukończone)
    final allExceptions = [
      ...tmpl.recurrenceExceptions,
      ...tmpl.recurrenceCompletions,
    ];
    final next = rec.nextOccurrenceFrom(
      templateDateTime: tmpl.dateTime,
      from: now,
      exceptions: allExceptions,
    );
    if (next != null) {
      virtual.add(tmpl.copyWith(
        dateTime: next,
        isDone: false,
        templateId: tmpl.id,
        isTemplate: false,
      ));
    }
  }

  return ref.watch(eventRepositoryProvider).watchEventsForPet(petId).map((events) {
    // Szablony reprezentowane są przez wirtualne wystąpienia — pomijamy surowe dokumenty
    final regular = events.where((e) => !e.isTemplate).toList();
    final all = [...regular, ...virtual];
    all.sort((a, b) => a.dateTime.compareTo(b.dateTime));
    return all;
  });
});

/// Zwierzak do edycji w formularzu.
final petForEditProvider =
    StreamProvider.autoDispose.family<Pet?, String?>((ref, petId) {
  if (petId == null) return Stream.value(null);
  return ref.watch(petRepositoryProvider).watchPet(petId);
});

/// Konwertuje klucz YYYY-MM-DD + czas szablonu na pełny DateTime.
DateTime _parseDateKey(String key, DateTime templateTime) {
  final p = key.split('-');
  return DateTime(
    int.parse(p[0]), int.parse(p[1]), int.parse(p[2]),
    templateTime.hour, templateTime.minute,
  );
}
