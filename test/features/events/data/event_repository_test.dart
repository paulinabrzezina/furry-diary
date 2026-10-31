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
    when(() => notifications.ensurePermission()).thenAnswer((_) async => true);

    repo = EventRepository(
      notificationService: notifications,
      firestore: firestore,
      auth: auth,
    );
  });

  // ── helpers ────────────────────────────────────────────────────────────────

  CollectionReference<Map<String, dynamic>> eventsCol() =>
      firestore.collection(AppConstants.eventsCollection);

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

    test('clears the reminder', () async {
      final withReminder = base.copyWith(reminderMinutes: 60);
      await seedEvent(withReminder);
      await repo.updateEvent(withReminder.copyWith(reminderMinutes: null));
      expect((await readData(base.id))['reminderMinutes'], isNull);
    });

    test('keeps changes a co-owner made while the form was open', () async {
      // Co-owner ticks the event and cuts the series meanwhile.
      await eventsCol().doc(base.id).update({
        'isDone': true,
        'recurrenceCompletions': ['2025-04-10'],
      });
      await repo.updateEvent(base.copyWith(title: 'Edited'), original: base);

      final data = await readData(base.id);
      expect(data['title'], 'Edited');
      expect(data['isDone'], isTrue);
      expect(data['recurrenceCompletions'], ['2025-04-10']);
    });

    test('with original: an unchanged recurrence keeps a newer end date',
        () async {
      final tmpl = baseEvent(
        id: 'tmpl-2',
        isTemplate: true,
        recurrence: const RecurrenceConfig(
          type: RecurrenceType.fixed,
          interval: 1,
          unit: RecurrenceUnit.days,
        ),
      );
      await seedEvent(tmpl);
      // "Delete from here" by a co-owner while the form was open.
      await repo.deleteSeriesFromDate(tmpl.id, DateTime(2025, 5, 1, 9));

      await repo.updateEvent(tmpl.copyWith(title: 'Edited'), original: tmpl);

      final data = await readData(tmpl.id);
      expect(data['title'], 'Edited');
      expect((data['recurrence'] as Map)['endDate'], isNotNull);
    });
  });

  group('updateEvent – recurrence transitions', () {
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

    test('regular event deleted meanwhile: does nothing, does not throw',
        () async {
      final event = baseEvent();
      await repo.markAsDone(event);
      expect((await firestore.collection('events').doc(event.id).get()).exists,
          isFalse);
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

    test('afterDone: tick, untick, tick leaves a single next occurrence',
        () async {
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
      final nextId = (await readData('evt-1'))['nextOccurrenceId'] as String;
      expect((await eventsCol().doc(nextId).get()).exists, isTrue);

      await repo.markAsUndone(event.copyWith(isDone: true));
      expect((await eventsCol().doc(nextId).get()).exists, isFalse);
      expect((await readData('evt-1')).containsKey('nextOccurrenceId'),
          isFalse);

      await repo.markAsDone(event);
      expect((await eventsCol().get()).docs.length, 2);
    });

    test('afterDone: untick keeps a next occurrence that is already done',
        () async {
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
      final nextId = (await readData('evt-1'))['nextOccurrenceId'] as String;
      await eventsCol().doc(nextId).update({'isDone': true});

      await repo.markAsUndone(event.copyWith(isDone: true));
      expect((await eventsCol().doc(nextId).get()).exists, isTrue);

      // Ticking again reuses it instead of creating another one.
      await repo.markAsDone(event);
      expect((await eventsCol().get()).docs.length, 2);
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
    test('cuts the series just before the given occurrence', () async {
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
      // Day-based series: through the whole previous day (what the picker
      // stores), so the form and the description show the last day left.
      expect(endDate, DateTime(2025, 6, 9));
      final rec = RecurrenceConfig.fromMap(
          Map<String, dynamic>.from(data['recurrence'] as Map));
      expect(rec.isAfterEnd(DateTime(2025, 6, 9, 23)), isFalse);
      expect(rec.isAfterEnd(DateTime(2025, 6, 10)), isTrue);
    });
  });

  // ── viewerIds ──────────────────────────────────────────────────────────────

  Future<void> seedPet(String id, List<String> ownerIds) async {
    await firestore
        .collection(AppConstants.petsCollection)
        .doc(id)
        .set({'userId': ownerIds.first, 'ownerIds': ownerIds, 'name': 'Rex'});
  }

  group('viewerIds', () {
    test('addEvent without a pet sets viewerIds to [creator]', () async {
      final event = await repo.addEvent(
        title: 'Personal',
        type: EventType.other,
        dateTime: DateTime(2025, 4, 10),
      );
      expect((await readData(event.id))['viewerIds'], [uid]);
    });

    test('addEvent for a pet copies the pet ownerIds into viewerIds', () async {
      await seedPet('pet-1', [uid, 'co-owner']);
      final event = await repo.addEvent(
        title: 'Vet',
        type: EventType.vet,
        dateTime: DateTime(2025, 4, 10),
        petId: 'pet-1',
      );
      expect(
        (await readData(event.id))['viewerIds'],
        containsAll([uid, 'co-owner']),
      );
    });

    test('addEvent for a missing pet falls back to [creator]', () async {
      final event = await repo.addEvent(
        title: 'Vet',
        type: EventType.vet,
        dateTime: DateTime(2025, 4, 10),
        petId: 'ghost-pet',
      );
      expect((await readData(event.id))['viewerIds'], [uid]);
    });

    test('updateEvent refreshes viewerIds from the current pet owners',
        () async {
      await seedPet('pet-1', [uid]);
      final event = await repo.addEvent(
        title: 'Vet',
        type: EventType.vet,
        dateTime: DateTime(2025, 4, 10),
        petId: 'pet-1',
      );
      // A new co-owner joins the pet.
      await seedPet('pet-1', [uid, 'co-owner']);

      await repo.updateEvent(event.copyWith(title: 'Vet v2'));

      expect(
        (await readData(event.id))['viewerIds'],
        containsAll([uid, 'co-owner']),
      );
    });

  });

  // ── assignee ───────────────────────────────────────────────────────────────

  group('assigneeId', () {
    Future<PetEvent> add({String? petId = 'pet-1', String? assigneeId}) =>
        repo.addEvent(
          title: 'Vet',
          type: EventType.vet,
          dateTime: DateTime(2025, 4, 10),
          petId: petId,
          assigneeId: assigneeId,
        );

    test('addEvent keeps an assignee who owns the pet', () async {
      await seedPet('pet-1', [uid, 'co-owner']);
      final event = await add(assigneeId: 'co-owner');
      expect(event.assigneeId, 'co-owner');
      expect((await readData(event.id))['assigneeId'], 'co-owner');
    });

    test('addEvent drops an assignee who is not an owner', () async {
      await seedPet('pet-1', [uid, 'co-owner']);
      final event = await add(assigneeId: 'stranger');
      expect((await readData(event.id))['assigneeId'], isNull);
    });

    test('addEvent drops the assignee of a single-owner pet', () async {
      // e.g. the next after-done occurrence right after the co-owner left:
      // kept, it would silently stop a later co-owner from being reminded.
      await seedPet('pet-1', [uid]);
      final event = await add(assigneeId: uid);
      expect(event.assigneeId, isNull);
      expect((await readData(event.id))['assigneeId'], isNull);
    });

    test('a personal event has no assignee', () async {
      final event = await add(petId: null, assigneeId: uid);
      expect((await readData(event.id))['assigneeId'], isNull);
    });

    test('updateEvent writes a new assignee with assignedBy', () async {
      await seedPet('pet-1', [uid, 'co-owner']);
      final event = await add();
      await repo.updateEvent(event.copyWith(assigneeId: 'co-owner'),
          original: event);
      final data = await readData(event.id);
      expect(data['assigneeId'], 'co-owner');
      expect(data['assignedBy'], uid);
    });

    test('updateEvent without an assignee change leaves assignedBy alone',
        () async {
      await seedPet('pet-1', [uid, 'co-owner']);
      final event = await add(assigneeId: 'co-owner');
      await eventsCol().doc(event.id).update({'assignedBy': 'co-owner'});
      await repo.updateEvent(event.copyWith(title: 'Vet v2'), original: event);
      final data = await readData(event.id);
      expect(data['assigneeId'], 'co-owner');
      expect(data['assignedBy'], 'co-owner');
    });

    test('asks for notification permission only if the caller is reminded',
        () async {
      await seedPet('pet-1', [uid, 'co-owner']);
      Future<PetEvent> withReminder(String? assigneeId) => repo.addEvent(
            title: 'Vet',
            type: EventType.vet,
            dateTime: DateTime.now().add(const Duration(days: 2)),
            petId: 'pet-1',
            reminderMinutes: 60,
            assigneeId: assigneeId,
          );

      final forCoOwner = await withReminder('co-owner');
      verifyNever(() => notifications.ensurePermission());
      await repo.updateEvent(forCoOwner.copyWith(title: 'Vet v2'),
          original: forCoOwner);
      verifyNever(() => notifications.ensurePermission());

      await withReminder(uid);
      await withReminder(null);
      verify(() => notifications.ensurePermission()).called(2);
    });

    test('addEvent records who picked the assignee', () async {
      await seedPet('pet-1', [uid, 'co-owner']);
      expect((await readData((await add(assigneeId: 'co-owner')).id))
          ['assignedBy'], uid);
      // nobody assigned an event for everyone
      expect((await readData((await add()).id)).containsKey('assignedBy'),
          isFalse);
    });

    test('moving to another pet writes the assignee valid for it', () async {
      // A co-owner assigned the event to themselves while the form was open
      // – the form's original still says "everyone". The co-owner doesn't
      // own the new pet, so the stored assignee must go (rules check it).
      await seedPet('pet-1', [uid, 'co-owner']);
      await seedPet('pet-2', [uid]);
      final event = await add();
      await eventsCol().doc(event.id).update({'assigneeId': 'co-owner'});
      await repo.updateEvent(event.copyWith(petId: 'pet-2'), original: event);
      final data = await readData(event.id);
      expect(data['petId'], 'pet-2');
      expect(data['assigneeId'], isNull);
    });

    test('updateEvent clears an assignee who has left the pet', () async {
      await seedPet('pet-1', [uid, 'co-owner']);
      final event = await add(assigneeId: 'co-owner');
      await seedPet('pet-1', [uid]);
      await repo.updateEvent(event.copyWith(title: 'Vet v2'), original: event);
      expect((await readData(event.id))['assigneeId'], isNull);
    });

    test('afterDone: the next occurrence keeps the assignee', () async {
      await seedPet('pet-1', [uid, 'co-owner']);
      final event = await repo.addEvent(
        title: 'Monthly med',
        type: EventType.medication,
        dateTime: DateTime(2025, 4, 10),
        petId: 'pet-1',
        assigneeId: 'co-owner',
        recurrence: const RecurrenceConfig(
          type: RecurrenceType.afterDone,
          interval: 30,
          unit: RecurrenceUnit.days,
        ),
      );
      await repo.markAsDone(event);
      final nextId = (await readData(event.id))['nextOccurrenceId'] as String;
      final next = await readData(nextId);
      expect(next['assigneeId'], 'co-owner');
      // inherited, not assigned – announced as a new event, not "assigned
      // to you"
      expect(next.containsKey('assignedBy'), isFalse);
    });

    test('afterDone: the next occurrence takes the stored assignee, not the '
        'screen\'s stale copy', () async {
      await seedPet('pet-1', [uid, 'co-owner']);
      final stale = await repo.addEvent(
        title: 'Monthly med',
        type: EventType.medication,
        dateTime: DateTime(2025, 4, 10),
        petId: 'pet-1',
        recurrence: const RecurrenceConfig(
          type: RecurrenceType.afterDone,
          interval: 30,
          unit: RecurrenceUnit.days,
        ),
      );
      // The co-owner assigns it to themselves after this copy was read.
      await eventsCol().doc(stale.id).update({'assigneeId': 'co-owner'});
      await repo.markAsDone(stale);
      final nextId = (await readData(stale.id))['nextOccurrenceId'] as String;
      expect((await readData(nextId))['assigneeId'], 'co-owner');
    });
  });

  // ── queries feeding the views (after the pagination refactor) ────────────────

  Future<void> seedRawEvent(
    String id, {
    required String userId,
    List<String>? viewerIds,
    String? petId,
    DateTime? dateTime,
    bool isTemplate = false,
  }) async {
    await eventsCol().doc(id).set({
      'userId': userId,
      'title': id,
      'type': 'vet',
      'dateTime': Timestamp.fromDate(dateTime ?? DateTime.now()),
      'viewerIds': viewerIds ?? [userId],
      'petId': petId,
      'isTemplate': isTemplate,
    });
  }

  group('watchRecentVisible', () {
    test('zwraca tylko widoczne wydarzenia z okna (po viewerIds i dacie)',
        () async {
      final now = DateTime.now();
      await seedRawEvent('recent', userId: uid, dateTime: now);
      await seedRawEvent('old', userId: uid,
          dateTime: now.subtract(const Duration(days: 200)));
      await seedRawEvent('theirs', userId: 'other', viewerIds: ['other'],
          dateTime: now);

      final visible = await repo.watchRecentVisible().first;
      expect(visible.map((e) => e.id), ['recent']);
    });
  });

  group('watchTemplates', () {
    test('zwraca tylko moje szablony', () async {
      await seedRawEvent('tmpl', userId: uid, isTemplate: true);
      await seedRawEvent('regular', userId: uid, isTemplate: false);
      await seedRawEvent('theirs-tmpl', userId: 'other', viewerIds: ['other'],
          isTemplate: true);

      final templates = await repo.watchTemplates().first;
      expect(templates.map((e) => e.id), ['tmpl']);
    });
  });

  group('watchEventsForMonth', () {
    test('zwraca moje nie-szablonowe wydarzenia danego miesiąca', () async {
      await seedRawEvent('in', userId: uid, dateTime: DateTime(2025, 4, 15));
      await seedRawEvent('tmpl', userId: uid, dateTime: DateTime(2025, 4, 20),
          isTemplate: true);
      await seedRawEvent('other-month', userId: uid,
          dateTime: DateTime(2025, 5, 1));

      final april = await repo.watchEventsForMonth(2025, 4).first;
      expect(april.map((e) => e.id), ['in']);
    });
  });

  group('watchEventsForPet', () {
    test('zwraca wszystkie wydarzenia zwierzaka (zwykłe + szablony)', () async {
      await seedRawEvent('e1', userId: uid, petId: 'pet-1');
      await seedRawEvent('t1', userId: uid, petId: 'pet-1', isTemplate: true);
      await seedRawEvent('other-pet', userId: uid, petId: 'pet-2');

      final forPet = await repo.watchEventsForPet('pet-1').first;
      expect(forPet.map((e) => e.id).toSet(), {'e1', 't1'});
    });
  });
}
