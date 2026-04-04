import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:uuid/uuid.dart';

import '../../../core/constants/app_constants.dart';
import '../../../core/services/notification_service.dart';
import '../domain/event_model.dart';
import '../domain/event_type.dart';
import '../domain/recurrence_config.dart';

part 'event_repository.g.dart';

@riverpod
// ignore: deprecated_member_use_from_same_package
EventRepository eventRepository(EventRepositoryRef ref) => EventRepository();

class EventRepository {
  final _firestore = FirebaseFirestore.instance;
  final _auth = FirebaseAuth.instance;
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

  Stream<List<PetEvent>> watchEventsForPet(String petId) => _collection
      .where('petId', isEqualTo: petId)
      .snapshots()
      .map((snap) {
        final list = snap.docs.map(PetEvent.fromFirestore).toList();
        list.sort((a, b) => a.dateTime.compareTo(b.dateTime));
        return list;
      });

  Stream<List<PetEvent>> watchUpcomingEvents() => _collection
      .where('dateTime', isGreaterThanOrEqualTo: Timestamp.now())
      .orderBy('dateTime')
      .limit(50)
      .snapshots()
      .map((snap) => snap.docs
          .map(PetEvent.fromFirestore)
          .where((e) => !e.isDone)
          .toList());

  /// Wydarzenia dla danego miesiąca — do markerów kalendarza.
  Stream<List<PetEvent>> watchEventsForMonth(int year, int month) {
    final start = DateTime(year, month);
    final end = DateTime(year, month + 1);
    return _collection
        .where('dateTime',
            isGreaterThanOrEqualTo: Timestamp.fromDate(start),
            isLessThan: Timestamp.fromDate(end))
        .snapshots()
        .map((snap) => snap.docs.map(PetEvent.fromFirestore).toList());
  }

  /// Ostatnie [limit] wydarzeń — do podpowiedzi preparatów w formularzu.
  Stream<List<PetEvent>> watchRecentEvents({int limit = 200}) => _collection
      .orderBy('dateTime', descending: true)
      .limit(limit)
      .snapshots()
      .map((snap) => snap.docs.map(PetEvent.fromFirestore).toList());

  Stream<List<PetEvent>> watchEventsForDay(DateTime day) {
    final start = DateTime(day.year, day.month, day.day);
    final end = start.add(const Duration(days: 1));
    return _collection
        .where('dateTime',
            isGreaterThanOrEqualTo: Timestamp.fromDate(start),
            isLessThan: Timestamp.fromDate(end))
        .snapshots()
        .map((snap) {
          final list = snap.docs.map(PetEvent.fromFirestore).toList();
          list.sort((a, b) => a.dateTime.compareTo(b.dateTime));
          return list;
        });
  }

  /// Jeden dokument po ID — potrzebny m.in. do edycji przeszłych wydarzeń.
  Stream<PetEvent?> watchEvent(String id) => _collection
      .doc(id)
      .snapshots()
      .map((doc) => doc.exists ? PetEvent.fromFirestore(doc) : null);

  /// Wszystkie wydarzenia użytkownika — używane do podpowiedzi preparatów.
  Stream<List<PetEvent>> watchAllUserEvents() => _collection
      .snapshots()
      .map((snap) => snap.docs.map(PetEvent.fromFirestore).toList());

  Future<PetEvent> addEvent({
    required String petId,
    required String title,
    required EventType type,
    required DateTime dateTime,
    String? notes,
    int? reminderMinutes,
    RecurrenceConfig? recurrence,
    String? product,
    String? disease,
    int occurrenceNumber = 1,
  }) async {
    final id = _uuid.v4();
    final notificationId = await _scheduleReminder(
      id: id,
      title: title,
      dateTime: dateTime,
      reminderMinutes: reminderMinutes,
    );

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
      occurrenceNumber: occurrenceNumber,
    );

    await _collection.doc(id).set(event.toFirestore());
    return event;
  }

  Future<void> updateEvent(PetEvent event) async {
    if (event.notificationId != null) {
      await NotificationService.instance
          .cancelNotification(event.notificationId!);
    }

    final notificationId = await _scheduleReminder(
      id: event.id,
      title: event.title,
      dateTime: event.dateTime,
      reminderMinutes: event.reminderMinutes,
    );

    await _collection.doc(event.id).update(
        event.copyWith(notificationId: notificationId).toFirestore());
  }

  /// Oznacza wydarzenie jako wykonane.
  /// Jeśli ma konfigurację powtarzania — automatycznie tworzy kolejne.
  Future<void> markAsDone(PetEvent event) async {
    await _collection.doc(event.id).update({'isDone': true});

    final rec = event.recurrence;
    if (rec == null) return;

    if (rec.maxOccurrences != null &&
        event.occurrenceNumber >= rec.maxOccurrences!) return;

    final base = rec.type == RecurrenceType.afterDone
        ? DateTime.now()
        : event.dateTime;

    final nextDate = rec.nextDate(base);

    await addEvent(
      petId: event.petId,
      title: event.title,
      type: event.type,
      dateTime: nextDate,
      notes: event.notes,
      reminderMinutes: event.reminderMinutes,
      recurrence: rec,
      product: event.product,
      disease: event.disease,
      occurrenceNumber: event.occurrenceNumber + 1,
    );
  }

  Future<void> markAsUndone(PetEvent event) async {
    await _collection.doc(event.id).update({'isDone': false});
  }

  Future<void> deleteEvent(PetEvent event) async {
    if (event.notificationId != null) {
      await NotificationService.instance
          .cancelNotification(event.notificationId!);
    }
    await _collection.doc(event.id).delete();
  }

  Future<int?> _scheduleReminder({
    required String id,
    required String title,
    required DateTime dateTime,
    required int? reminderMinutes,
  }) async {
    if (reminderMinutes == null) return null;
    // Stabilny int z pierwszych 8 znaków UUID (hex), unikamy hashCode który
    // nie jest gwarantowany jako stabilny i może kolidować.
    final hex = id.replaceAll('-', '').substring(0, 8);
    final notificationId = int.parse(hex, radix: 16) & 0x7FFFFFFF;
    final reminderAt = dateTime.subtract(Duration(minutes: reminderMinutes));
    if (reminderAt.isAfter(DateTime.now())) {
      await NotificationService.instance.scheduleEventReminder(
        id: notificationId,
        title: title,
        body: title,
        scheduledAt: reminderAt,
      );
    }
    return notificationId;
  }
}
