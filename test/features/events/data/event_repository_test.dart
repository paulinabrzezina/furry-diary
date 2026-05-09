import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:firebase_auth_mocks/firebase_auth_mocks.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:furry_diary/core/constants/app_constants.dart';
import 'package:furry_diary/core/services/notification_service.dart';
import 'package:furry_diary/features/events/data/event_repository.dart';
import 'package:furry_diary/features/events/domain/event_model.dart';
import 'package:furry_diary/features/events/domain/event_type.dart';
import 'package:furry_diary/features/events/domain/recurrence_config.dart';

// ─── mock ────────────────────────────────────────────────────────────────────

class MockNotificationService extends Mock implements NotificationService {}

void main() {
  late FakeFirebaseFirestore firestore;
  late MockFirebaseAuth auth;
  late MockNotificationService notifications;
  late EventRepository repo;

  const uid = 'user-1';

  setUp(() {
    firestore = FakeFirebaseFirestore();
    auth = MockFirebaseAuth(
      signedIn: true,
      mockUser: MockUser(uid: uid, email: 'test@test.com'),
    );
    notifications = MockNotificationService();
    when(() => notifications.cancelNotification(any()))
        .thenAnswer((_) async {});
    when(() => notifications.scheduleEventReminder(
          id: any(named: 'id'),
          title: any(named: 'title'),
          body: any(named: 'body'),
          scheduledAt: any(named: 'scheduledAt'),
        )).thenAnswer((_) async {});

    repo = EventRepository(
      notificationService: notifications,
      firestore: firestore,
      auth: auth,
    );
  });

  // ── helpers ────────────────────────────────────────────────────────────────

  CollectionReference<Map<String, dynamic>> eventsCol() => firestore
      .collection(AppConstants.usersCollection)
      .doc(uid)
      .collection(AppConstants.eventsCollection);

  Future<void> seedEvent(PetEvent event) async {
    await eventsCol().doc(event.id).set(event.toFirestore());
  }

  Future<Map<String, dynamic>> readData(String id) async {
    final doc = await eventsCol().doc(id).get();
    return doc.data()!;
  }

  PetEvent baseEvent({
    String id = 'evt-1',
    bool isTemplate = false,
    String? templateId,
    DateTime? dateTime,
    RecurrenceConfig? recurrence,
    List<String> exceptions = const [],
    List<String> completions = const [],
  }) =>
      PetEvent(
        id: id,
        userId: uid,
        title: 'Vet visit',
        type: EventType.vet,
        dateTime: dateTime ?? DateTime(2025, 4, 10, 9, 0),
        isTemplate: isTemplate,
        templateId: templateId,
        recurrence: recurrence,
        recurrenceExceptions: exceptions,
        recurrenceCompletions: completions,
      );

  // ── addEvent ───────────────────────────────────────────────────────────────

  group('addEvent', () {
    test('saves required fields', () async {
      final event = await repo.addEvent(
        title: 'Checkup',
        type: EventType.vet,
        dateTime: DateTime(2025, 4, 10, 9, 0),
      );
      final data = await readData(event.id);

      expect(data['title'], 'Checkup');
      expect(data['type'], 'vet');
      expect(data['userId'], uid);
      expect(data['isTemplate'], isFalse);
    });

    test('saves all optional fields', () async {
      final event = await repo.addEvent(
        title: 'Treatment',
        type: EventType.medication,
        dateTime: DateTime(2025, 4, 10, 9, 0),
        petId: 'pet-1',
        notes: 'Give with food',
        product: 'Frontline',
        disease: 'Fleas',
      );
      final data = await readData(event.id);

      expect(data['petId'], 'pet-1');
      expect(data['notes'], 'Give with food');
      expect(data['product'], 'Frontline');
      expect(data['disease'], 'Fleas');
    });

    test('sets isTemplate=true for fixed recurrence', () async {
      final event = await repo.addEvent(
        title: 'Monthly checkup',
        type: EventType.vet,
        dateTime: DateTime(2025, 4, 10, 9, 0),
        recurrence: const RecurrenceConfig(
          type: RecurrenceType.fixed,
          interval: 1,
          unit: RecurrenceUnit.months,
        ),
      );
      expect((await readData(event.id))['isTemplate'], isTrue);
    });

    test('sets isTemplate=false for afterDone recurrence', () async {
      final event = await repo.addEvent(
        title: 'Monthly deworming',
        type: EventType.deworming,
        dateTime: DateTime(2025, 4, 10, 9, 0),
        recurrence: const RecurrenceConfig(
          type: RecurrenceType.afterDone,
          interval: 30,
          unit: RecurrenceUnit.days,
        ),
      );
      expect((await readData(event.id))['isTemplate'], isFalse);
    });
  });

  // ── updateEvent ────────────────────────────────────────────────────────────

  group('updateEvent field updates', () {
    late PetEvent base;

    setUp(() async {
      base = baseEvent();
      await seedEvent(base);
    });

    test('updates title', () async {
      await repo.updateEvent(base.copyWith(title: 'New Title'));
      expect((await readData(base.id))['title'], 'New Title');
    });

    test('updates type', () async {
      await repo.updateEvent(base.copyWith(type: EventType.vaccination));
      expect((await readData(base.id))['type'], 'vaccination');
    });

    test('updates dateTime', () async {
      final newDate = DateTime(2025, 6, 20, 10, 0);
      await repo.updateEvent(base.copyWith(dateTime: newDate));
      final stored =
          ((await readData(base.id))['dateTime'] as Timestamp).toDate();
      expect(stored, newDate);
    });

    test('updates notes', () async {
      await repo.updateEvent(base.copyWith(notes: 'Annual booster'));
      expect((await readData(base.id))['notes'], 'Annual booster');
    });

    test('updates product', () async {
      await repo.updateEvent(base.copyWith(product: 'NexGard'));
      expect((await readData(base.id))['product'], 'NexGard');
    });

    test('updates disease', () async {
      await repo.updateEvent(base.copyWith(disease: 'Rabies'));
      expect((await readData(base.id))['disease'], 'Rabies');
    });
  });

  group('updateEvent — recurrence transitions', () {
    test('fixed → afterDone clears exceptions and completions', () async {
      final tmpl = baseEvent(
        id: 'tmpl-1',
        isTemplate: true,
        recurrence: const RecurrenceConfig(
          type: RecurrenceType.fixed,
          interval: 1,
          unit: RecurrenceUnit.months,
        ),
        exceptions: ['2025-04-10'],
        completions: ['2025-03-10'],
      );
      await seedEvent(tmpl);

      await repo.updateEvent(tmpl.copyWith(
        recurrence: const RecurrenceConfig(
          type: RecurrenceType.afterDone,
          interval: 30,
          unit: RecurrenceUnit.days,
        ),
      ));

      final data = await readData(tmpl.id);
      expect(data['recurrenceExceptions'], isEmpty);
      expect(data['recurrenceCompletions'], isEmpty);
    });
  });

  // ── markAsDone ─────────────────────────────────────────────────────────────

  group('markAsDone', () {
    test('regular event: sets isDone=true', () async {
      final event = baseEvent();
      await seedEvent(event);
      await repo.markAsDone(event);
      expect((await readData(event.id))['isDone'], isTrue);
    });

    test('regular event: sets doneAt to current time', () async {
      final event = baseEvent();
      await seedEvent(event);
      final before = DateTime.now();
      await repo.markAsDone(event);
      final doneAt =
          ((await readData(event.id))['doneAt'] as Timestamp).toDate();
      expect(doneAt.isAfter(before) || doneAt.isAtSameMomentAs(before), isTrue);
    });

    test('virtual event: adds date key to recurrenceCompletions on template',
        () async {
      final tmpl = baseEvent(
        id: 'tmpl-1',
        isTemplate: true,
        recurrence: const RecurrenceConfig(
          type: RecurrenceType.fixed,
          interval: 1,
          unit: RecurrenceUnit.months,
        ),
      );
      await seedEvent(tmpl);

      final virtual = baseEvent(
        id: 'virtual-1',
        templateId: 'tmpl-1',
        dateTime: DateTime(2025, 5, 10),
      );
      await repo.markAsDone(virtual);

      expect((await readData('tmpl-1'))['recurrenceCompletions'],
          contains('2025-05-10'));
    });

    test('afterDone event: creates a new occurrence in Firestore', () async {
      final event = PetEvent(
        id: 'evt-1',
        userId: uid,
        title: 'Monthly med',
        type: EventType.medication,
        dateTime: DateTime(2025, 4, 10),
        recurrence: const RecurrenceConfig(
          type: RecurrenceType.afterDone,
          interval: 30,
          unit: RecurrenceUnit.days,
        ),
      );
      await seedEvent(event);
      await repo.markAsDone(event);

      final all = await eventsCol().get();
      expect(all.docs.length, 2);
    });
  });

  // ── markAsUndone ───────────────────────────────────────────────────────────

  group('markAsUndone', () {
    test('regular event: sets isDone=false', () async {
      final event = PetEvent(
        id: 'evt-1',
        userId: uid,
        title: 'Vet',
        type: EventType.vet,
        dateTime: DateTime(2025, 4, 10),
        isDone: true,
      );
      await seedEvent(event);
      await repo.markAsUndone(event);
      expect((await readData('evt-1'))['isDone'], isFalse);
    });

    test('virtual event: removes date key from recurrenceCompletions', () async {
      final tmpl = baseEvent(
        id: 'tmpl-1',
        isTemplate: true,
        recurrence: const RecurrenceConfig(
          type: RecurrenceType.fixed,
          interval: 1,
          unit: RecurrenceUnit.months,
        ),
        completions: ['2025-05-10'],
      );
      await seedEvent(tmpl);

      final virtual = baseEvent(
        id: 'virtual-1',
        templateId: 'tmpl-1',
        dateTime: DateTime(2025, 5, 10),
      );
      await repo.markAsUndone(virtual);

      expect((await readData('tmpl-1'))['recurrenceCompletions'],
          isNot(contains('2025-05-10')));
    });
  });

  // ── deleteEvent ────────────────────────────────────────────────────────────

  group('deleteEvent', () {
    test('regular event: deletes the document', () async {
      final event = baseEvent();
      await seedEvent(event);
      await repo.deleteEvent(event);

      final doc = await eventsCol().doc(event.id).get();
      expect(doc.exists, isFalse);
    });

    test('virtual event: adds date key to recurrenceExceptions', () async {
      final tmpl = baseEvent(
        id: 'tmpl-1',
        isTemplate: true,
        recurrence: const RecurrenceConfig(
          type: RecurrenceType.fixed,
          interval: 1,
          unit: RecurrenceUnit.months,
        ),
      );
      await seedEvent(tmpl);

      final virtual = baseEvent(
        id: 'virtual-1',
        templateId: 'tmpl-1',
        dateTime: DateTime(2025, 5, 10),
      );
      await repo.deleteEvent(virtual);

      expect((await readData('tmpl-1'))['recurrenceExceptions'],
          contains('2025-05-10'));
    });
  });

  // ── deleteOccurrence ───────────────────────────────────────────────────────

  group('deleteOccurrence', () {
    test('adds date key to exceptions and removes it from completions',
        () async {
      final tmpl = baseEvent(
        id: 'tmpl-1',
        isTemplate: true,
        recurrence: const RecurrenceConfig(
          type: RecurrenceType.fixed,
          interval: 1,
          unit: RecurrenceUnit.months,
        ),
        completions: ['2025-05-10'],
      );
      await seedEvent(tmpl);

      final virtual = baseEvent(
        id: 'virtual-1',
        templateId: 'tmpl-1',
        dateTime: DateTime(2025, 5, 10),
      );
      await repo.deleteOccurrence(virtual);

      final data = await readData('tmpl-1');
      expect(data['recurrenceExceptions'], contains('2025-05-10'));
      expect(data['recurrenceCompletions'], isNot(contains('2025-05-10')));
    });
  });

  // ── deleteSeries ───────────────────────────────────────────────────────────

  group('deleteSeries', () {
    test('deletes the template document', () async {
      await seedEvent(baseEvent(id: 'tmpl-1', isTemplate: true));
      await repo.deleteSeries('tmpl-1');

      final doc = await eventsCol().doc('tmpl-1').get();
      expect(doc.exists, isFalse);
    });
  });

  // ── deleteSeriesFromDate ───────────────────────────────────────────────────

  group('deleteSeriesFromDate', () {
    test('sets endDate to the day before the given date', () async {
      final tmpl = baseEvent(
        id: 'tmpl-1',
        isTemplate: true,
        recurrence: const RecurrenceConfig(
          type: RecurrenceType.fixed,
          interval: 1,
          unit: RecurrenceUnit.months,
        ),
      );
      await seedEvent(tmpl);

      await repo.deleteSeriesFromDate('tmpl-1', DateTime(2025, 6, 10));

      final data = await readData('tmpl-1');
      final endDate =
          (data['recurrence']['endDate'] as Timestamp).toDate();
      expect(endDate, DateTime(2025, 6, 9));
    });
  });
}
