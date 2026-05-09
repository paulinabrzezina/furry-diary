import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:uuid/uuid.dart';

import '../../../core/constants/app_constants.dart';
import '../../../core/providers/auth_provider.dart';
import '../../../core/services/notification_service.dart';
import '../domain/event_model.dart';
import '../domain/event_type.dart';
import '../domain/i_event_repository.dart';
import '../domain/recurrence_config.dart' show RecurrenceConfig, RecurrenceType;

part 'event_repository.g.dart';

@riverpod
// ignore: deprecated_member_use_from_same_package
EventRepository eventRepository(EventRepositoryRef ref) =>
    EventRepository(notificationService: ref.watch(notificationServiceProvider));

/// Wspólny provider szablonów — jeden listener Firestore dla całej aplikacji.
final eventTemplatesProvider = StreamProvider<List<PetEvent>>(
  (ref) => ref.watch(eventRepositoryProvider).watchTemplates(),
);

/// Wirtualne nadchodzące wydarzenia — zakeszowane osobno.
/// Okno 14 dni — zgodne z wymaganiami home page.
final _virtualUpcomingEventsProvider = Provider<List<PetEvent>>((ref) {
  final now = DateTime.now();
  final horizon = now.add(const Duration(days: 14));
  final templates = ref.watch(eventTemplatesProvider).valueOrNull ?? [];
  return generateVirtualEvents(
    templates: templates,
    from: now,
    to: horizon,
  ).where((e) => !e.isDone).toList();
});

/// Wirtualne zaległe wystąpienia z serii fixed — niewykonane w oknie 90 dni wstecz.
/// Dla każdej serii zwraca wyłącznie najnowsze zaległe wystąpienie.
final overdueEventsProvider = Provider<List<PetEvent>>((ref) {
  final now = DateTime.now();
  final from = now.subtract(const Duration(days: 90));
  final templates = ref.watch(eventTemplatesProvider).valueOrNull ?? [];
  final all = generateVirtualEvents(
    templates: templates,
    from: from,
    to: now,
  ).where((e) => !e.isDone).toList();

  // Jedno (najnowsze) zaległe wystąpienie na serię
  final Map<String, PetEvent> latestPerSeries = {};
  for (final e in all) {
    final key = e.templateId ?? e.id;
    final existing = latestPerSeries[key];
    if (existing == null || e.dateTime.isAfter(existing.dateTime)) {
      latestPerSeries[key] = e;
    }
  }

  final result = latestPerSeries.values.toList();
  result.sort((a, b) => a.dateTime.compareTo(b.dateTime));
  return result;
});

/// Globalny stream nadchodzących wydarzeń.
/// Reaguje na zmiany auth — resetuje się przy zmianie użytkownika.
final upcomingEventsProvider = StreamProvider<List<PetEvent>>((ref) {
  final authState = ref.watch(authUserProvider);
  final user = authState.valueOrNull;
  if (user == null) return const Stream.empty();

  final virtual = ref.watch(_virtualUpcomingEventsProvider);

  return ref.read(eventRepositoryProvider).watchUpcomingEvents().map((regular) {
    final all = [...regular, ...virtual];
    all.sort((a, b) => a.dateTime.compareTo(b.dateTime));
    return all.take(50).toList();
  });
});


/// Generuje wirtualne wystąpienia z szablonów dla podanego przedziału czasu.
/// Funkcja czysto transformacyjna — zero callów do bazy.
List<PetEvent> generateVirtualEvents({
  required List<PetEvent> templates,
  required DateTime from,
  required DateTime to,
}) {
  final virtual = <PetEvent>[];
  for (final tmpl in templates) {
    if (tmpl.recurrence == null) continue;
    final dates = tmpl.recurrence!.generateOccurrencesForRange(
      templateDateTime: tmpl.dateTime,
      from: from,
      to: to,
      exceptions: tmpl.recurrenceExceptions,
    );
    for (final dt in dates) {
      final key = RecurrenceConfig.isoDateKey(dt);
      final isDone = tmpl.recurrenceCompletions.contains(key);
      virtual.add(tmpl.copyWith(
        dateTime: dt,
        isDone: isDone,
        templateId: tmpl.id,
        isTemplate: false,
      ));
    }
  }
  return virtual;
}

class EventRepository implements IEventRepository {
  EventRepository({
    required this.notificationService,
    FirebaseFirestore? firestore,
    FirebaseAuth? auth,
  })  : _firestore = firestore ?? FirebaseFirestore.instance,
        _auth = auth ?? FirebaseAuth.instance;

  final NotificationService notificationService;
  final FirebaseFirestore _firestore;
  final FirebaseAuth _auth;
  final _uuid = const Uuid();

  String get _userId {
    final uid = _auth.currentUser?.uid;
    if (uid == null) throw StateError('User not authenticated');
    return uid;
  }

  CollectionReference<Map<String, dynamic>> get _collection =>
      _firestore
          .collection(AppConstants.usersCollection)
          .doc(_userId)
          .collection(AppConstants.eventsCollection);

  /// Zwraca tylko szablony serii — subskrybowany przez [eventTemplatesProvider].
  Stream<List<PetEvent>> watchTemplates() => _collection
      .where('isTemplate', isEqualTo: true)
      .snapshots()
      .map((snap) => snap.docs.map(PetEvent.fromFirestore).toList());

  Stream<List<PetEvent>> watchEventsForPet(String petId) => _collection
      .where('petId', isEqualTo: petId)
      .snapshots()
      .map((snap) {
        final list = snap.docs.map(PetEvent.fromFirestore).toList();
        list.sort((a, b) => a.dateTime.compareTo(b.dateTime));
        return list;
      });

  /// Nadchodzące zwykłe wydarzenia w oknie 14 dni (bez szablonów, bez ukończonych).
  /// Łączenie z wirtualnymi odbywa się w [upcomingEventsProvider] przez ref.watch.
  Stream<List<PetEvent>> watchUpcomingEvents() {
    final now = DateTime.now();
    final horizon = now.add(const Duration(days: 14));
    return _collection
        .where('dateTime', isGreaterThanOrEqualTo: Timestamp.fromDate(now))
        .where('dateTime', isLessThanOrEqualTo: Timestamp.fromDate(horizon))
        .orderBy('dateTime')
        .limit(50)
        .snapshots()
        .map((snap) => snap.docs
            .map(PetEvent.fromFirestore)
            .where((e) => !e.isTemplate && !e.isDone)
            .toList());
  }

  /// Zwykłe wydarzenia miesiąca (bez szablonów).
  /// Łączenie z wirtualnymi odbywa się w [_eventsForMonthProvider] przez ref.watch.
  Stream<List<PetEvent>> watchEventsForMonth(int year, int month) {
    final start = DateTime(year, month);
    final end = DateTime(year, month + 1);
    return _collection
        .where('dateTime',
            isGreaterThanOrEqualTo: Timestamp.fromDate(start),
            isLessThan: Timestamp.fromDate(end))
        .snapshots()
        .map((snap) => snap.docs
            .map(PetEvent.fromFirestore)
            .where((e) => !e.isTemplate)
            .toList());
  }

  /// Zwykłe wydarzenia dnia (bez szablonów).
  /// Łączenie z wirtualnymi odbywa się w [_eventsForDayProvider] przez ref.watch.
  Stream<List<PetEvent>> watchEventsForDay(DateTime day) {
    final start = DateTime(day.year, day.month, day.day);
    final end = start.add(const Duration(days: 1));
    return _collection
        .where('dateTime',
            isGreaterThanOrEqualTo: Timestamp.fromDate(start),
            isLessThan: Timestamp.fromDate(end))
        .snapshots()
        .map((snap) {
          final list = snap.docs
              .map(PetEvent.fromFirestore)
              .where((e) => !e.isTemplate)
              .toList();
          list.sort((a, b) => a.dateTime.compareTo(b.dateTime));
          return list;
        });
  }

  /// Ostatnie [limit] wydarzeń — do podpowiedzi preparatów w formularzu.
  Stream<List<PetEvent>> watchRecentEvents({int limit = 200}) => _collection
      .orderBy('dateTime', descending: true)
      .limit(limit)
      .snapshots()
      .map((snap) => snap.docs
          .map(PetEvent.fromFirestore)
          .where((e) => !e.isTemplate)
          .toList());

  /// Jeden dokument po ID — potrzebny m.in. do edycji przeszłych wydarzeń.
  Stream<PetEvent?> watchEvent(String id) => _collection
      .doc(id)
      .snapshots()
      .map((doc) => doc.exists ? PetEvent.fromFirestore(doc) : null);

  /// Wszystkie wydarzenia użytkownika — używane do podpowiedzi preparatów.
  Stream<List<PetEvent>> watchAllUserEvents() => _collection
      .snapshots()
      .map((snap) => snap.docs
          .map(PetEvent.fromFirestore)
          .where((e) => !e.isTemplate)
          .toList());

  Future<PetEvent> addEvent({
    String? petId,
    required String title,
    required EventType type,
    required DateTime dateTime,
    String? notes,
    int? reminderMinutes,
    RecurrenceConfig? recurrence,
    String? product,
    String? disease,
  }) async {
    final id = _uuid.v4();

    // Dla serii fixed: zapisz jako szablon (isTemplate=true), nie twórz kopii.
    final isTemplate =
        recurrence != null && recurrence.type == RecurrenceType.fixed;

    int? notificationId;
    if (isTemplate) {
      // Powiadomienie dla szablonu → planuj na pierwsze nadchodzące wystąpienie
      final firstOccurrence = recurrence!.nextOccurrenceFrom(
        templateDateTime: dateTime,
        from: dateTime.isAfter(DateTime.now()) ? dateTime : DateTime.now(),
      );
      if (firstOccurrence != null) {
        notificationId = await _scheduleReminder(
          id: id,
          title: title,
          dateTime: firstOccurrence,
          reminderMinutes: reminderMinutes,
        );
      }
    } else {
      notificationId = await _scheduleReminder(
        id: id,
        title: title,
        dateTime: dateTime,
        reminderMinutes: reminderMinutes,
      );
    }

    final event = PetEvent(
      id: id,
      userId: _userId,
      petId: petId,
      title: title,
      type: type,
      dateTime: dateTime,
      notes: notes,
      reminderMinutes: reminderMinutes,
      notificationId: notificationId,
      recurrence: recurrence,
      product: product,
      disease: disease,
      isTemplate: isTemplate,
    );

    await _collection.doc(id).set(event.toFirestore());
    return event;
  }

  Future<void> updateEvent(PetEvent event) async {
    // Przelicz isTemplate na podstawie nowej konfiguracji powtarzania
    final rec = event.recurrence;
    final shouldBeTemplate = rec != null && rec.type == RecurrenceType.fixed;
    var updated = event.copyWith(isTemplate: shouldBeTemplate);

    // Zmiana fixed → inne: wyczyść dane serii (wyjątki, ukończenia)
    if (event.isTemplate && !shouldBeTemplate) {
      updated = updated.copyWith(
        recurrenceExceptions: [],
        recurrenceCompletions: [],
      );
    }

    if (updated.notificationId != null) {
      await notificationService.cancelNotification(updated.notificationId!);
    }

    int? notificationId;
    if (shouldBeTemplate && rec != null) {
      final nextDate = rec.nextOccurrenceFrom(
        templateDateTime: updated.dateTime,
        from: DateTime.now(),
        exceptions: updated.recurrenceExceptions,
      );
      if (nextDate != null) {
        notificationId = await _scheduleReminder(
          id: event.id,
          title: updated.title,
          dateTime: nextDate,
          reminderMinutes: updated.reminderMinutes,
        );
      }
    } else {
      notificationId = await _scheduleReminder(
        id: event.id,
        title: updated.title,
        dateTime: updated.dateTime,
        reminderMinutes: updated.reminderMinutes,
      );
    }

    await _collection
        .doc(event.id)
        .update(updated.copyWith(notificationId: notificationId).toFirestore());
  }

  /// Oznacza wydarzenie jako wykonane.
  /// Dla wirtualnych wystąpień (z szablonu) — dodaje datę do recurrenceCompletions
  /// i przekłada powiadomienie na następne wystąpienie.
  /// Dla zwykłych wydarzeń afterDone — tworzy kolejne wystąpienie.
  Future<void> markAsDone(PetEvent event) async {
    if (event.isVirtual) {
      final key = RecurrenceConfig.isoDateKey(event.dateTime);
      await _collection.doc(event.templateId!).update({
        'recurrenceCompletions': FieldValue.arrayUnion([key]),
      });
      await _rescheduleTemplateNotification(
          event.templateId!, event.dateTime, event.recurrenceExceptions);
      return;
    }

    await _collection.doc(event.id).update({
      'isDone': true,
      'doneAt': Timestamp.fromDate(DateTime.now()),
    });

    final rec = event.recurrence;
    if (rec == null) return;

    if (rec.type == RecurrenceType.afterDone) {
      final nextDateTime = rec.nextDate(DateTime.now());
      await addEvent(
        petId: event.petId,
        title: event.title,
        type: event.type,
        dateTime: nextDateTime,
        notes: event.notes,
        reminderMinutes: event.reminderMinutes,
        recurrence: rec,
        product: event.product,
        disease: event.disease,
      );
    }
  }

  Future<void> markAsUndone(PetEvent event) async {
    if (event.isVirtual) {
      final key = RecurrenceConfig.isoDateKey(event.dateTime);
      await _collection.doc(event.templateId!).update({
        'recurrenceCompletions': FieldValue.arrayRemove([key]),
      });
      return;
    }
    await _collection.doc(event.id).update({'isDone': false, 'doneAt': null});
  }

  /// Usuwa pojedyncze wystąpienie serii (dodaje wyjątek do szablonu).
  Future<void> deleteOccurrence(PetEvent virtualEvent) async {
    assert(virtualEvent.isVirtual);
    final key = RecurrenceConfig.isoDateKey(virtualEvent.dateTime);
    await _collection.doc(virtualEvent.templateId!).update({
      'recurrenceExceptions': FieldValue.arrayUnion([key]),
      'recurrenceCompletions': FieldValue.arrayRemove([key]),
    });
  }

  /// Usuwa całą serię (usuwa szablon).
  Future<void> deleteSeries(String templateId) async {
    await _collection.doc(templateId).delete();
  }

  /// Usuwa serię od danej daty — ustawia endDate na szablonie (dzień przed).
  Future<void> deleteSeriesFromDate(
      String templateId, DateTime fromDate) async {
    final newEnd = fromDate.subtract(const Duration(days: 1));
    await _collection.doc(templateId).update({
      'recurrence.endDate': Timestamp.fromDate(newEnd),
    });
  }

  Future<void> deleteEvent(PetEvent event) async {
    if (event.isVirtual) {
      await deleteOccurrence(event);
      return;
    }
    if (event.notificationId != null) {
      await notificationService
          .cancelNotification(event.notificationId!);
    }
    await _collection.doc(event.id).delete();
  }

  /// Przesuwa powiadomienie szablonu na następne wystąpienie po [completedDate].
  Future<void> _rescheduleTemplateNotification(
      String templateId, DateTime completedDate, List<String> exceptions) async {
    final doc = await _collection.doc(templateId).get();
    if (!doc.exists) return;
    final tmpl = PetEvent.fromFirestore(doc);
    if (tmpl.reminderMinutes == null || tmpl.recurrence == null) return;

    if (tmpl.notificationId != null) {
      await notificationService.cancelNotification(tmpl.notificationId!);
    }

    final allExceptions = [
      ...exceptions,
      ...tmpl.recurrenceCompletions,
    ];
    final nextDate = tmpl.recurrence!.nextOccurrenceFrom(
      templateDateTime: tmpl.dateTime,
      from: completedDate.add(const Duration(microseconds: 1)),
      exceptions: allExceptions,
    );

    final newId = nextDate != null
        ? await _scheduleReminder(
            id: templateId,
            title: tmpl.title,
            dateTime: nextDate,
            reminderMinutes: tmpl.reminderMinutes,
          )
        : null;

    await _collection.doc(templateId).update({'notificationId': newId});
  }

  Future<int?> _scheduleReminder({
    required String id,
    required String title,
    required DateTime dateTime,
    required int? reminderMinutes,
  }) async {
    if (reminderMinutes == null) return null;
    // hashCode całego UUID — deterministyczny, używa wszystkich 128 bitów.
    // & 0x7FFFFFFF zapewnia dodatni int wymagany przez Android.
    final notificationId = id.hashCode & 0x7FFFFFFF;
    final reminderAt = dateTime.subtract(Duration(minutes: reminderMinutes));
    if (reminderAt.isAfter(DateTime.now())) {
      await notificationService.scheduleEventReminder(
        id: notificationId,
        title: title,
        body: title,
        scheduledAt: reminderAt,
      );
    }
    return notificationId;
  }
}
