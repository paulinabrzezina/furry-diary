import 'package:flutter/foundation.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../../core/providers/auth_provider.dart';
import '../../events/data/event_repository.dart';
import '../../events/domain/event_model.dart';
import '../domain/pet_model.dart';
import 'pet_repository.dart';

part 'pet_providers.g.dart';

/// Pet details by ID.
final petDetailProvider =
    StreamProvider.autoDispose.family<Pet?, String>((ref, petId) =>
        ref.watch(petRepositoryProvider).watchPet(petId));

/// E-mails of a shared pet's owners (uid → e-mail) – name the co-owners in
/// the event's assignee field. Empty while unknown or unreadable (e.g. the
/// caller just left the pet), never an error: the UI then says "Co-owner".
/// The first watch of a pet by a signed-in user in a session asks the server
/// to re-read them (pets shared before they existed, changed e-mails) – the
/// snapshot then brings the result.
@riverpod
Stream<Map<String, String>> petOwnerEmails(
    // ignore: deprecated_member_use_from_same_package
    PetOwnerEmailsRef ref,
    String petId) {
  final repo = ref.watch(petRepositoryProvider);
  final uid = ref.watch(authUserProvider).valueOrNull?.uid;
  // Per user: after an account switch the new user refreshes the pet too.
  final key = '$uid/$petId';
  if (uid != null && _ownerEmailsRefreshed.add(key)) {
    // Future.sync: a synchronous throw lands in catchError as well.
    Future.sync(() => repo.refreshOwnerEmails(petId)).catchError((Object e) {
      _ownerEmailsRefreshed.remove(key); // try again next time
      debugPrint('owner e-mails of $petId not refreshed: $e');
    });
  }
  return repo
      .watchOwnerEmails(petId)
      .handleError((Object e) => debugPrint('owner e-mails of $petId: $e'));
}

/// `<uid>/<petId>` of the pets whose owners' e-mails were refreshed in this
/// session.
final _ownerEmailsRefreshed = <String>{};

/// Event documents of a single pet – query by petId (full history,
/// includes contributions from all co-owners). autoDispose: released after
/// leaving the pet screen.
final _petEventDocsProvider =
    StreamProvider.autoDispose.family<List<PetEvent>, String>((ref, petId) =>
        ref.watch(eventRepositoryProvider).watchEventsForPet(petId));

/// Events assigned to the pet – full history from the dedicated per-pet
/// query, expanded with virtual series occurrences.
final petEventsProvider =
    Provider.autoDispose.family<AsyncValue<List<PetEvent>>, String>((ref, petId) {
  return ref.watch(_petEventDocsProvider(petId)).whenData(_expandWithVirtual);
});

/// Expands the document list: regular events + virtual occurrences from templates
/// (completed history, overdue from 90 days, one next scheduled).
List<PetEvent> _expandWithVirtual(List<PetEvent> allEvents) {
  final now = DateTime.now();
  final overdueFrom = now.subtract(const Duration(days: 90));

  final templates = allEvents.where((e) => e.isTemplate).toList();
  final regular = allEvents.where((e) => !e.isTemplate).toList();

  final virtual = <PetEvent>[];
  for (final tmpl in templates) {
    final rec = tmpl.recurrence;
    if (rec == null) continue;

    // History: virtual occurrences marked as done
    for (final key in tmpl.recurrenceCompletions) {
      final dt = _parseDateKey(key, tmpl.dateTime);
      virtual.add(tmpl.copyWith(
        dateTime: dt,
        isDone: true,
        templateId: tmpl.id,
        isTemplate: false,
      ));
    }

    // Overdue: past not-done occurrences (90-day-back window)
    final overdueOccurrences = generateVirtualEvents(
      templates: [tmpl],
      from: overdueFrom,
      to: now,
    ).where((e) => !e.isDone).toList();
    virtual.addAll(overdueOccurrences);

    // 1 next scheduled occurrence (skipping exceptions and completed)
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

  final all = [...regular, ...virtual];
  all.sort((a, b) => a.dateTime.compareTo(b.dateTime));
  return all;
}

/// Pet for editing in the form.
final petForEditProvider =
    StreamProvider.autoDispose.family<Pet?, String?>((ref, petId) {
  if (petId == null) return Stream.value(null);
  return ref.watch(petRepositoryProvider).watchPet(petId);
});

/// Converts an occurrence key into a full DateTime: `YYYY-MM-DD` + template
/// time, or `YYYY-MM-DDTHH:mm` (hourly series) with its own time.
DateTime _parseDateKey(String key, DateTime templateTime) {
  final parts = key.split('T');
  final p = parts[0].split('-');
  final time = parts.length > 1 ? parts[1].split(':') : null;
  return DateTime(
    int.parse(p[0]), int.parse(p[1]), int.parse(p[2]),
    time != null ? int.parse(time[0]) : templateTime.hour,
    time != null ? int.parse(time[1]) : templateTime.minute,
  );
}
