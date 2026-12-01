import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:firebase_auth_mocks/firebase_auth_mocks.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:furry_diary/core/constants/app_constants.dart';
import 'package:furry_diary/core/services/notification_service.dart';
import 'package:furry_diary/features/events/data/event_repository.dart';
import 'package:furry_diary/features/events/domain/event_model.dart';
import 'package:furry_diary/features/events/domain/event_type.dart';
import 'package:furry_diary/features/events/domain/recurrence_config.dart';
import 'package:mocktail/mocktail.dart';

class MockNotificationService extends Mock implements NotificationService {}

// Adding an event already done, and the vet visit details (reason,
// recommendations, medications given).
void main() {
  const uid = 'user-1';
  late FakeFirebaseFirestore firestore;
  late MockNotificationService notifications;
  late EventRepository repo;

  setUp(() {
    firestore = FakeFirebaseFirestore();
    notifications = MockNotificationService();
    when(() => notifications.ensurePermission()).thenAnswer((_) async => true);
    when(() => notifications.cancelNotification(any()))
        .thenAnswer((_) async {});
    repo = EventRepository(
      notificationService: notifications,
      firestore: firestore,
      auth: MockFirebaseAuth(signedIn: true, mockUser: MockUser(uid: uid)),
    );
  });

  CollectionReference<Map<String, dynamic>> events() =>
      firestore.collection(AppConstants.eventsCollection);

  Future<Map<String, dynamic>> read(String id) async =>
      (await events().doc(id).get()).data()!;

  group('addEvent already done', () {
    final at = DateTime(2026, 11, 20, 10, 30);

    test('a one-off event is saved done at its date, without a reminder',
        () async {
      final e = await repo.addEvent(
        title: 'Checkup',
        type: EventType.vet,
        dateTime: at,
        reminderMinutes: 60,
        isDone: true,
      );
      final data = await read(e.id);
      expect(data['isDone'], isTrue);
      expect((data['doneAt'] as Timestamp).toDate(), at);
      expect(data['notificationId'], isNull);
      verifyNever(() => notifications.ensurePermission());
      expect((await events().get()).docs, hasLength(1));
    });

    test('an explicit doneAt wins over the date', () async {
      final doneAt = at.add(const Duration(hours: 2));
      final e = await repo.addEvent(
        title: 'Checkup',
        type: EventType.vet,
        dateTime: at,
        isDone: true,
        doneAt: doneAt,
      );
      expect(((await read(e.id))['doneAt'] as Timestamp).toDate(), doneAt);
    });

    test('a fixed series has its first occurrence completed', () async {
      const rec = RecurrenceConfig(
        type: RecurrenceType.fixed,
        interval: 1,
        unit: RecurrenceUnit.days,
      );
      final e = await repo.addEvent(
        title: 'Pill',
        type: EventType.medication,
        dateTime: at,
        recurrence: rec,
        isDone: true,
      );
      final data = await read(e.id);
      final key = rec.occurrenceKey(at);
      expect(data['isTemplate'], isTrue);
      // The template itself isn't "done" – only its first occurrence.
      expect(data['isDone'], isFalse);
      expect(data['recurrenceCompletions'], [key]);
      expect(
          ((data['recurrenceDoneAt'] as Map)[key] as Timestamp).toDate(), at);
    });

    test('an afterDone series gets its next occurrence, linked', () async {
      const rec = RecurrenceConfig(
        type: RecurrenceType.afterDone,
        interval: 30,
        unit: RecurrenceUnit.days,
      );
      final e = await repo.addEvent(
        petId: null,
        title: 'Deworming',
        type: EventType.deworming,
        dateTime: at,
        reminderMinutes: 60,
        recurrence: rec,
        product: 'Milbemax',
        isDone: true,
      );
      final done = await read(e.id);
      expect(done['isDone'], isTrue);
      final nextId = done['nextOccurrenceId'] as String;
      final next = await read(nextId);
      expect(next['isDone'], isFalse);
      expect((next['dateTime'] as Timestamp).toDate(), rec.nextDate(at));
      expect(next['product'], 'Milbemax');
      expect(next['reminderMinutes'], 60);
      expect((await events().get()).docs, hasLength(2));
    });

    test('un-ticking it removes the next occurrence again', () async {
      const rec = RecurrenceConfig(
        type: RecurrenceType.afterDone,
        interval: 30,
        unit: RecurrenceUnit.days,
      );
      final e = await repo.addEvent(
        title: 'Deworming',
        type: EventType.deworming,
        dateTime: at,
        recurrence: rec,
        isDone: true,
      );
      await repo.markAsUndone(e);
      final docs = (await events().get()).docs;
      expect(docs.map((d) => d.id), [e.id]);
      expect(docs.single.data()['isDone'], isFalse);
    });

    test('no next occurrence past the series end', () async {
      final rec = RecurrenceConfig(
        type: RecurrenceType.afterDone,
        interval: 30,
        unit: RecurrenceUnit.days,
        endDate: at.add(const Duration(days: 5)),
      );
      final e = await repo.addEvent(
        title: 'Deworming',
        type: EventType.deworming,
        dateTime: at,
        recurrence: rec,
        isDone: true,
      );
      expect((await events().get()).docs, hasLength(1));
      expect((await read(e.id))['nextOccurrenceId'], isNull);
    });

    test('not done by default', () async {
      final e = await repo.addEvent(
          title: 'Checkup', type: EventType.vet, dateTime: at);
      final data = await read(e.id);
      expect(data['isDone'], isFalse);
      expect(data['doneAt'], isNull);
    });
  });

  group('vet clinics', () {
    Future<List<dynamic>?> remembered() async => (await firestore
            .collection(AppConstants.usersCollection)
            .doc(uid)
            .get())
        .data()?['vetClinics'] as List<dynamic>?;

    test('ticking a co-owner\'s visit does not remember their clinic',
        () async {
      const rec = RecurrenceConfig(
        type: RecurrenceType.afterDone,
        interval: 6,
        unit: RecurrenceUnit.months,
      );
      final theirs = PetEvent(
        id: 'theirs',
        userId: 'bob',
        title: 'Checkup',
        type: EventType.vet,
        dateTime: DateTime(2026, 11, 20, 10),
        recurrence: rec,
        clinic: 'Their Clinic',
      );
      await events().doc(theirs.id).set(theirs.toFirestore());
      await repo.markAsDone(theirs);
      // The next visit was created with the clinic…
      final next = await read((await read('theirs'))['nextOccurrenceId']);
      expect(next['clinic'], 'Their Clinic');
      // …but it isn't suggested to me.
      expect(await remembered(), isNull);
    });

    test('an afterDone visit added done remembers its clinic once', () async {
      const rec = RecurrenceConfig(
        type: RecurrenceType.afterDone,
        interval: 6,
        unit: RecurrenceUnit.months,
      );
      await repo.addEvent(
        title: 'Checkup',
        type: EventType.vet,
        dateTime: DateTime(2026, 11, 20, 10),
        recurrence: rec,
        clinic: 'Animal Care',
        isDone: true,
      );
      expect(await remembered(), ['Animal Care']);
    });

    test('a vet visit remembers its clinic once', () async {
      for (var i = 0; i < 2; i++) {
        await repo.addEvent(
          title: 'Vet',
          type: EventType.vet,
          dateTime: DateTime(2026, 11, 20, 10),
          clinic: 'Animal Care',
        );
      }
      expect(await remembered(), ['Animal Care']);
      expect(await repo.watchVetClinics().first, ['Animal Care']);
    });

    test('other types and empty clinics are not remembered', () async {
      await repo.addEvent(
        title: 'Grooming',
        type: EventType.grooming,
        dateTime: DateTime(2026, 11, 20, 10),
        clinic: 'Salon',
      );
      await repo.addEvent(
          title: 'Vet', type: EventType.vet, dateTime: DateTime(2026, 11, 20));
      expect(await remembered(), isNull);
      expect(await repo.watchVetClinics().first, isEmpty);
    });

    test('editing the clinic remembers the new one', () async {
      final e = await repo.addEvent(
        title: 'Vet',
        type: EventType.vet,
        dateTime: DateTime(2026, 11, 20, 10),
        clinic: 'Animal Care',
      );
      await repo.updateEvent(e.copyWith(clinic: 'City Vet'), original: e);
      expect((await read(e.id))['clinic'], 'City Vet');
      expect(await remembered(), ['Animal Care', 'City Vet']);
    });

    test('the next afterDone visit keeps the clinic', () async {
      const rec = RecurrenceConfig(
        type: RecurrenceType.afterDone,
        interval: 6,
        unit: RecurrenceUnit.months,
      );
      final e = await repo.addEvent(
        title: 'Checkup',
        type: EventType.vet,
        dateTime: DateTime(2026, 11, 20, 10),
        recurrence: rec,
        clinic: 'Animal Care',
        isDone: true,
      );
      final done = await read(e.id);
      final next = await read(done['nextOccurrenceId'] as String);
      expect(next['clinic'], 'Animal Care');
    });
  });

  group('vet visit details', () {
    test('addEvent saves them', () async {
      final e = await repo.addEvent(
        title: 'Vet',
        type: EventType.vet,
        dateTime: DateTime(2026, 11, 20, 10),
        visitReason: 'Limping',
        recommendations: 'Rest for a week',
        medicationsGiven: 'Metacam',
        proceduresPerformed: 'Dental cleaning',
      );
      final data = await read(e.id);
      expect(data['visitReason'], 'Limping');
      expect(data['recommendations'], 'Rest for a week');
      expect(data['medicationsGiven'], 'Metacam');
      expect(data['proceduresPerformed'], 'Dental cleaning');
    });

    test('round-trip through Firestore', () async {
      final e = await repo.addEvent(
        title: 'Vet',
        type: EventType.vet,
        dateTime: DateTime(2026, 11, 20, 10),
        visitReason: 'Limping',
        recommendations: 'Rest',
        medicationsGiven: 'Metacam',
        proceduresPerformed: 'Dental cleaning',
      );
      final loaded = PetEvent.fromFirestore(await events().doc(e.id).get());
      expect(loaded.visitReason, 'Limping');
      expect(loaded.recommendations, 'Rest');
      expect(loaded.medicationsGiven, 'Metacam');
      expect(loaded.copyWith(recommendations: null).recommendations, isNull);
      expect(loaded.copyWith().medicationsGiven, 'Metacam');
      expect(loaded.proceduresPerformed, 'Dental cleaning');
      expect(loaded.copyWith().proceduresPerformed, 'Dental cleaning');
    });

    test('updateEvent writes only the changed detail', () async {
      final e = await repo.addEvent(
        title: 'Vet',
        type: EventType.vet,
        dateTime: DateTime(2026, 11, 20, 10),
        visitReason: 'Limping',
      );
      // A co-owner added recommendations while the form was open.
      await events().doc(e.id).update({'recommendations': 'Rest'});
      await repo.updateEvent(e.copyWith(medicationsGiven: 'Metacam'),
          original: e);
      final data = await read(e.id);
      expect(data['visitReason'], 'Limping');
      expect(data['medicationsGiven'], 'Metacam');
      expect(data['recommendations'], 'Rest');
    });

    test('a completed afterDone visit does not pass them to the next one',
        () async {
      const rec = RecurrenceConfig(
        type: RecurrenceType.afterDone,
        interval: 6,
        unit: RecurrenceUnit.months,
      );
      final e = await repo.addEvent(
        title: 'Checkup',
        type: EventType.vet,
        dateTime: DateTime(2026, 11, 20, 10),
        recurrence: rec,
        visitReason: 'Annual checkup',
        recommendations: 'Diet',
        isDone: true,
      );
      final done = await read(e.id);
      expect(done['recommendations'], 'Diet');
      final next = await read(done['nextOccurrenceId'] as String);
      expect(next['visitReason'], isNull);
      expect(next['recommendations'], isNull);
    });

    test('a done visit turned into a fixed series keeps its outcome',
        () async {
      const rec = RecurrenceConfig(
        type: RecurrenceType.fixed,
        interval: 1,
        unit: RecurrenceUnit.years,
      );
      final at = DateTime(2026, 11, 20, 10);
      final visit = await repo.addEvent(
        title: 'Checkup',
        type: EventType.vet,
        dateTime: at,
        clinic: 'Animal Care',
        visitReason: 'Limping',
        recommendations: 'Rest',
        isDone: true,
      );
      final stored = PetEvent.fromFirestore(await events().doc(visit.id).get());
      // The form shows no outcome for a fixed series and saves none.
      await repo.updateEvent(
          stored.copyWith(
              recurrence: rec, visitReason: null, recommendations: null),
          original: stored);

      final docs = (await events().get()).docs;
      final history = docs.where((d) => d.id != visit.id).single.data();
      expect(history['isDone'], isTrue);
      expect(history['visitReason'], 'Limping');
      expect(history['recommendations'], 'Rest');
      expect((history['dateTime'] as Timestamp).toDate(), at);
      // The series' first occurrence is that visit – skipped, not doubled.
      final template = await read(visit.id);
      expect(template['isTemplate'], isTrue);
      expect(template['recurrenceExceptions'], [rec.occurrenceKey(at)]);
    });

    test('leaving a fixed series: done doses don\'t get the new outcome',
        () async {
      const rec = RecurrenceConfig(
        type: RecurrenceType.fixed,
        interval: 1,
        unit: RecurrenceUnit.days,
      );
      final e = await repo.addEvent(
        title: 'Physio',
        type: EventType.vet,
        dateTime: DateTime(2026, 11, 20, 10),
        recurrence: rec,
        isDone: true,
      );
      final template = PetEvent.fromFirestore(await events().doc(e.id).get());
      // Switched to a one-off, with this visit's medications typed in.
      await repo.updateEvent(
          template.copyWith(recurrence: null, medicationsGiven: 'Antibiotic'),
          original: template);
      final history = (await events().get())
          .docs
          .where((d) => d.id != e.id)
          .single
          .data();
      expect(history['isDone'], isTrue);
      expect(history['medicationsGiven'], isNull);
      expect((await read(e.id))['medicationsGiven'], 'Antibiotic');
    });

    test('done doses split off a series keep them', () async {
      const rec = RecurrenceConfig(
        type: RecurrenceType.fixed,
        interval: 1,
        unit: RecurrenceUnit.days,
      );
      final start = DateTime(2026, 11, 20, 10);
      final e = await repo.addEvent(
        title: 'Physio',
        type: EventType.vet,
        dateTime: start,
        recurrence: rec,
        visitReason: 'Knee',
        isDone: true,
      );
      final template = PetEvent.fromFirestore(await events().doc(e.id).get());
      // Turned into a one-off event – the done first dose stays as history.
      await repo.updateEvent(template.copyWith(recurrence: null),
          original: template);
      final history = (await events().get())
          .docs
          .where((d) => d.id != e.id)
          .map((d) => d.data())
          .toList();
      expect(history, hasLength(1));
      expect(history.single['isDone'], isTrue);
      expect(history.single['visitReason'], 'Knee');
    });
  });
}
