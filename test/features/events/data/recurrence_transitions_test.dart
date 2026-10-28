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

// Scenarios where an event changes its recurrence type (one-off ↔ fixed ↔
// afterDone) or its series settings, often after some occurrences were
// already done. Each test drives the repository the way the event form and
// the done checkbox do, then checks what the user would see.

class MockNotificationService extends Mock implements NotificationService {}

void main() {
  late FakeFirebaseFirestore firestore;
  late EventRepository repo;

  const uid = 'user-1';

  const fixedDaily = RecurrenceConfig(
      type: RecurrenceType.fixed, interval: 1, unit: RecurrenceUnit.days);
  const fixedWeekly = RecurrenceConfig(
      type: RecurrenceType.fixed, interval: 1, unit: RecurrenceUnit.weeks);
  const fixedEvery2Days = RecurrenceConfig(
      type: RecurrenceType.fixed, interval: 2, unit: RecurrenceUnit.days);
  const fixedEvery8h = RecurrenceConfig(
      type: RecurrenceType.fixed, interval: 8, unit: RecurrenceUnit.hours);
  const afterDone30d = RecurrenceConfig(
      type: RecurrenceType.afterDone, interval: 30, unit: RecurrenceUnit.days);

  setUp(() {
    firestore = FakeFirebaseFirestore();
    final notifications = MockNotificationService();
    when(() => notifications.cancelNotification(any()))
        .thenAnswer((_) async {});
    when(() => notifications.ensurePermission()).thenAnswer((_) async => true);
    repo = EventRepository(
      notificationService: notifications,
      firestore: firestore,
      auth: MockFirebaseAuth(
        signedIn: true,
        mockUser: MockUser(uid: uid, email: 'test@test.com'),
      ),
    );
  });

  // ── helpers ────────────────────────────────────────────────────────────────

  CollectionReference<Map<String, dynamic>> eventsCol() =>
      firestore.collection(AppConstants.eventsCollection);

  Future<PetEvent> load(String id) async =>
      PetEvent.fromFirestore(await eventsCol().doc(id).get());

  Future<Map<String, dynamic>> raw(String id) async =>
      (await eventsCol().doc(id).get()).data()!;

  Future<bool> exists(String id) async =>
      (await eventsCol().doc(id).get()).exists;

  Future<int> docCount() async => (await eventsCol().get()).docs.length;

  /// Events other than the series [templateId] – the history its edits
  /// left behind – as (time, done), sorted.
  Future<List<(DateTime, bool)>> history(String templateId) async =>
      (await eventsCol().get())
          .docs
          .where((d) => d.id != templateId)
          .map(PetEvent.fromFirestore)
          .map((e) => (e.dateTime, e.isDone))
          .toList()
        ..sort((a, b) => a.$1.compareTo(b.$1));

  /// Saves the form: [original] is what the form loaded, [edited] what it saves.
  Future<void> saveForm(PetEvent original, PetEvent edited) =>
      repo.updateEvent(edited, original: original);

  /// Virtual occurrences of a stored template in [from, to] – what the
  /// calendar and the home screen show.
  Future<List<PetEvent>> occurrences(
      String templateId, DateTime from, DateTime to) async {
    final tmpl = await load(templateId);
    return generateVirtualEvents(templates: [tmpl], from: from, to: to);
  }

  PetEvent oneOff({
    String id = 'evt-1',
    DateTime? dateTime,
    bool isDone = false,
    RecurrenceConfig? recurrence,
  }) =>
      PetEvent(
        id: id,
        userId: uid,
        title: 'Deworming',
        type: EventType.deworming,
        dateTime: dateTime ?? DateTime(2025, 4, 10, 9),
        isDone: isDone,
        doneAt: isDone ? DateTime(2025, 4, 10, 10) : null,
        recurrence: recurrence,
      );

  Future<PetEvent> seed(PetEvent e) async {
    await eventsCol().doc(e.id).set(e.toFirestore());
    return e;
  }

  /// A fixed series as addEvent stores it (isTemplate=true).
  Future<PetEvent> seedTemplate({
    String id = 'tmpl-1',
    DateTime? start,
    RecurrenceConfig recurrence = fixedDaily,
    List<String> completions = const [],
    List<String> exceptions = const [],
  }) =>
      seed(PetEvent(
        id: id,
        userId: uid,
        title: 'Pill',
        type: EventType.medication,
        dateTime: start ?? DateTime(2025, 4, 10, 9),
        isTemplate: true,
        recurrence: recurrence,
        recurrenceCompletions: completions,
        recurrenceExceptions: exceptions,
      ));

  // ── one-off → recurring ────────────────────────────────────────────────────

  group('one-off → fixed', () {
    test('becomes a template that generates occurrences from its date',
        () async {
      final e = await seed(oneOff());
      await saveForm(e, e.copyWith(recurrence: fixedDaily));

      final stored = await load(e.id);
      expect(stored.isTemplate, isTrue);
      final occ = await occurrences(
          e.id, DateTime(2025, 4, 10), DateTime(2025, 4, 12, 23));
      expect(occ.map((o) => o.dateTime), [
        DateTime(2025, 4, 10, 9),
        DateTime(2025, 4, 11, 9),
        DateTime(2025, 4, 12, 9),
      ]);
      expect(occ.every((o) => o.templateId == e.id), isTrue);
    });

    test(
      'an already done event keeps its first occurrence done',
      () async {
        final e = await seed(oneOff(isDone: true));
        await saveForm(e, e.copyWith(recurrence: fixedDaily));

        final occ = await occurrences(
            e.id, DateTime(2025, 4, 10), DateTime(2025, 4, 11, 23));
        expect(occ.first.dateTime, DateTime(2025, 4, 10, 9));
        // The visit already happened – it must not reappear as overdue.
        expect(occ.first.isDone, isTrue,
            reason: 'done state of the one-off lost when it became a series');
        expect(occ[1].isDone, isFalse);
      },
    );
  });

  group('one-off → afterDone', () {
    test('ticking it then creates the next occurrence from now', () async {
      final e = await seed(oneOff());
      await saveForm(e, e.copyWith(recurrence: afterDone30d));
      expect((await load(e.id)).isTemplate, isFalse);

      final before = DateTime.now();
      await repo.markAsDone(await load(e.id));

      final nextId = (await raw(e.id))['nextOccurrenceId'] as String;
      final next = await load(nextId);
      expect(next.isDone, isFalse);
      expect(next.recurrence, afterDone30d);
      // 30 days counted from the moment it was ticked, not from 10 April.
      expect(
          next.dateTime.isAfter(before.add(const Duration(days: 29))), isTrue);
    });
  });

  // ── fixed → other ──────────────────────────────────────────────────────────

  group('fixed → afterDone', () {
    test('stops generating occurrences and works as a regular event', () async {
      final t = await seedTemplate(completions: ['2025-04-10', '2025-04-11']);
      await saveForm(t, t.copyWith(recurrence: afterDone30d));

      final stored = await load(t.id);
      expect(stored.isTemplate, isFalse);
      expect(stored.recurrenceCompletions, isEmpty);
      // The calendar must not keep showing the old daily doses.
      final templates = (await eventsCol().get())
          .docs
          .map(PetEvent.fromFirestore)
          .where((e) => e.isTemplate)
          .toList();
      expect(templates, isEmpty);

      await repo.markAsDone(stored);
      expect((await load(t.id)).isDone, isTrue);
      // 2 done doses kept as history + the event + its next occurrence.
      expect(await docCount(), 4);
    });

    test('done doses stay in the history as done one-off events', () async {
      final t = await seedTemplate(completions: ['2025-04-10', '2025-04-11']);
      await saveForm(t, t.copyWith(recurrence: afterDone30d));

      final others = (await eventsCol().get())
          .docs
          .where((d) => d.id != t.id)
          .map(PetEvent.fromFirestore)
          .toList()
        ..sort((a, b) => a.dateTime.compareTo(b.dateTime));
      expect(others.map((e) => (e.dateTime, e.isDone, e.recurrence)), [
        (DateTime(2025, 4, 10, 9), true, null),
        (DateTime(2025, 4, 11, 9), true, null),
      ]);
      expect(others.every((e) => e.title == 'Pill' && !e.isTemplate), isTrue);
    });

    test('the event moves past the last done dose (skipping deleted ones)',
        () async {
      final t = await seedTemplate(
          completions: ['2025-04-10', '2025-04-11'],
          exceptions: ['2025-04-12']);
      await saveForm(t, t.copyWith(recurrence: afterDone30d));
      expect((await load(t.id)).dateTime, DateTime(2025, 4, 13, 9));
    });

    test('a date picked in the form is kept', () async {
      final t = await seedTemplate(completions: ['2025-04-10']);
      await saveForm(
          t,
          t.copyWith(
              recurrence: afterDone30d, dateTime: DateTime(2025, 5, 1, 18)));
      expect((await load(t.id)).dateTime, DateTime(2025, 5, 1, 18));
    });

    test('keeps the real done time of each dose', () async {
      final t = await seedTemplate();
      final dose = (await occurrences(
              t.id, DateTime(2025, 4, 10), DateTime(2025, 4, 10, 23)))
          .single;
      await repo.markAsDone(dose, doneAt: DateTime(2025, 4, 10, 12, 15));
      await saveForm(t, t.copyWith(recurrence: afterDone30d));

      final history = (await eventsCol().get())
          .docs
          .where((d) => d.id != t.id)
          .map(PetEvent.fromFirestore)
          .single;
      expect(history.doneAt, DateTime(2025, 4, 10, 12, 15));
    });
  });

  group('fixed → one-off', () {
    test('clears the series data and ticking creates nothing new', () async {
      final t = await seedTemplate(
          completions: ['2025-04-10'], exceptions: ['2025-04-12']);
      await saveForm(t, t.copyWith(recurrence: null));

      final stored = await load(t.id);
      expect(stored.isTemplate, isFalse);
      expect(stored.recurrence, isNull);
      expect(stored.recurrenceCompletions, isEmpty);
      expect(stored.recurrenceExceptions, isEmpty);

      // Moved past the done dose (10th) and the deleted one (12th).
      expect(stored.dateTime, DateTime(2025, 4, 11, 9));

      await repo.markAsDone(stored);
      expect((await load(t.id)).isDone, isTrue);
      expect(await docCount(), 2, reason: 'event + one done dose in history');
    });
  });

  // ── afterDone → fixed ──────────────────────────────────────────────────────

  group('afterDone → fixed', () {
    test('pending occurrence becomes a template; ticking a dose adds no docs',
        () async {
      final e = await seed(oneOff(recurrence: afterDone30d));
      await saveForm(e, e.copyWith(recurrence: fixedWeekly));
      expect((await load(e.id)).isTemplate, isTrue);

      final occ = await occurrences(
          e.id, DateTime(2025, 4, 10), DateTime(2025, 4, 17, 23));
      expect(occ, hasLength(2));
      await repo.markAsDone(occ.first);

      expect((await load(e.id)).recurrenceCompletions, ['2025-04-10']);
      expect(await docCount(), 1,
          reason: 'a fixed series never creates occurrence documents');
    });

    test(
      'un-ticking the previous done occurrence keeps the new series',
      () async {
        // A was done → B created as the next afterDone occurrence.
        final a = await seed(oneOff(recurrence: afterDone30d));
        await repo.markAsDone(a);
        final bId = (await raw(a.id))['nextOccurrenceId'] as String;

        // The user edits B (the pending one) into a fixed weekly series.
        final b = await load(bId);
        await saveForm(b, b.copyWith(recurrence: fixedWeekly));
        expect((await load(bId)).isTemplate, isTrue);

        // Later they un-tick A by mistake (history list).
        await repo.markAsUndone((await load(a.id)));

        expect(await exists(bId), isTrue,
            reason: 'un-ticking A deleted the whole fixed series B');
      },
    );

    test(
      'un-ticking the previous done occurrence keeps a one-off',
      () async {
        final a = await seed(oneOff(recurrence: afterDone30d));
        await repo.markAsDone(a);
        final bId = (await raw(a.id))['nextOccurrenceId'] as String;

        // B edited into a one-off with its own notes – no longer part of A's chain.
        final b = await load(bId);
        await saveForm(b, b.copyWith(recurrence: null, notes: 'Vet said once'));

        await repo.markAsUndone(await load(a.id));
        expect(await exists(bId), isTrue,
            reason: 'un-ticking A deleted the edited one-off B');
      },
    );
  });

  // ── afterDone chain ────────────────────────────────────────────────────────

  group('afterDone chain', () {
    test('a changed interval applies to the next occurrence', () async {
      final e = await seed(oneOff(recurrence: afterDone30d));
      const every2Weeks = RecurrenceConfig(
          type: RecurrenceType.afterDone,
          interval: 2,
          unit: RecurrenceUnit.weeks);
      await saveForm(e, e.copyWith(recurrence: every2Weeks));

      await repo.markAsDone(await load(e.id));
      final next = await load((await raw(e.id))['nextOccurrenceId'] as String);
      expect(next.recurrence, every2Weeks);
      final expected = DateTime.now().add(const Duration(days: 14));
      expect(next.dateTime.difference(expected).inHours.abs() <= 2, isTrue);
    });

    test('no next occurrence past the series end date', () async {
      final ended = RecurrenceConfig(
        type: RecurrenceType.afterDone,
        interval: 30,
        unit: RecurrenceUnit.days,
        endDate: DateTime.now().add(const Duration(days: 5)),
      );
      final e = await seed(oneOff(recurrence: ended));
      await repo.markAsDone(e);

      expect((await load(e.id)).isDone, isTrue);
      expect(await docCount(), 1);
    });

    test('afterDone → one-off on a pending occurrence: ticking ends the chain',
        () async {
      final e = await seed(oneOff(recurrence: afterDone30d));
      await saveForm(e, e.copyWith(recurrence: null));
      await repo.markAsDone(await load(e.id));
      expect(await docCount(), 1);
    });

    test('ticking twice (stale event object) creates a single next occurrence',
        () async {
      // Sequential on purpose: the fake Firestore doesn't retry contended
      // transactions like the real one, so a parallel run can't be tested here.
      final e = await seed(oneOff(recurrence: afterDone30d));
      await repo.markAsDone(e);
      await repo.markAsDone(e);
      expect(await docCount(), 2);
    });
  });

  // ── fixed → fixed (series settings changed) ────────────────────────────────

  group('fixed series edited', () {
    test('daily → weekly keeps done doses that still fall on the series',
        () async {
      final t = await seedTemplate(
          completions: ['2025-04-10', '2025-04-11', '2025-04-17']);
      await saveForm(t, t.copyWith(recurrence: fixedWeekly));

      final occ = await occurrences(
          t.id, DateTime(2025, 4, 10), DateTime(2025, 4, 24, 23));
      expect(occ.map((o) => (o.dateTime.day, o.isDone)), [
        (10, true),
        (17, true),
        (24, false),
      ]);
      // The dose of the 11th is no longer on the series – kept as history.
      expect(await history(t.id), [(DateTime(2025, 4, 11, 9), true)]);
    });

    test('daily → every 2 days keeps a done dose off the new days as history',
        () async {
      final t = await seedTemplate(completions: ['2025-04-10', '2025-04-11']);
      await saveForm(t, t.copyWith(recurrence: fixedEvery2Days));

      final occ = await occurrences(
          t.id, DateTime(2025, 4, 10), DateTime(2025, 4, 13, 23));
      expect(occ.map((o) => (o.dateTime.day, o.isDone)), [
        (10, true),
        (12, false),
      ]);
      expect(await history(t.id), [(DateTime(2025, 4, 11, 9), true)]);
      expect((await load(t.id)).recurrenceCompletions, ['2025-04-10']);
    });

    test(
      'every 8 h → daily keeps the doses already ticked that day',
      () async {
        final t = await seedTemplate(
          start: DateTime(2025, 4, 10, 8),
          recurrence: fixedEvery8h,
          completions: ['2025-04-10T08:00', '2025-04-10T16:00'],
        );
        await saveForm(t, t.copyWith(recurrence: fixedDaily));

        final occ = await occurrences(
            t.id, DateTime(2025, 4, 10), DateTime(2025, 4, 11, 23));
        expect(occ.first.dateTime, DateTime(2025, 4, 10, 8));
        expect(occ.first.isDone, isTrue,
            reason: 'hourly completion keys do not match the daily key');
        expect(occ[1].isDone, isFalse);
        // The 16:00 dose isn't on the daily series – kept as history.
        expect(await history(t.id), [(DateTime(2025, 4, 10, 16), true)]);
      },
    );

    test('an end date added in the form hides later occurrences only',
        () async {
      final t = await seedTemplate(completions: ['2025-04-10']);
      await saveForm(
        t,
        t.copyWith(
          recurrence: RecurrenceConfig(
            type: RecurrenceType.fixed,
            interval: 1,
            unit: RecurrenceUnit.days,
            endDate: DateTime(2025, 4, 12),
          ),
        ),
      );

      final occ =
          await occurrences(t.id, DateTime(2025, 4, 1), DateTime(2025, 4, 30));
      expect(occ.map((o) => (o.dateTime.day, o.isDone)), [
        (10, true),
        (11, false),
        (12, false),
      ]);
    });

    test('editing only the title keeps ticked and deleted occurrences',
        () async {
      final t = await seedTemplate(
          completions: ['2025-04-10'], exceptions: ['2025-04-11']);
      await saveForm(t, t.copyWith(title: 'Antibiotic'));

      final stored = await load(t.id);
      expect(stored.title, 'Antibiotic');
      expect(stored.recurrenceCompletions, ['2025-04-10']);
      expect(stored.recurrenceExceptions, ['2025-04-11']);
    });

    test('a new time of day moves only the pending occurrences', () async {
      final t = await seedTemplate(completions: ['2025-04-10']);
      final dose = (await occurrences(
              t.id, DateTime(2025, 4, 10), DateTime(2025, 4, 10, 23)))
          .single;
      await repo.setDoneAt(
          dose.copyWith(isDone: true), DateTime(2025, 4, 10, 9, 5));
      await saveForm(
          t, t.copyWith(dateTime: DateTime(2025, 4, 10, 18), title: 'New'));

      // The done dose keeps its time, details and done time.
      final history = (await eventsCol().get())
          .docs
          .where((d) => d.id != t.id)
          .map(PetEvent.fromFirestore)
          .single;
      expect((history.dateTime, history.isDone, history.doneAt, history.title),
          (DateTime(2025, 4, 10, 9), true, DateTime(2025, 4, 10, 9, 5), 'Pill'));

      // The series shows no second dose on the 10th, later ones at 18:00.
      final occ = await occurrences(
          t.id, DateTime(2025, 4, 10), DateTime(2025, 4, 12, 23));
      expect(occ.map((o) => (o.dateTime, o.isDone, o.title)), [
        (DateTime(2025, 4, 11, 18), false, 'New'),
        (DateTime(2025, 4, 12, 18), false, 'New'),
      ]);
      final stored = await load(t.id);
      expect(stored.recurrenceCompletions, isEmpty);
      expect(stored.recurrenceDoneAt, isEmpty);
    });

    test('an earlier time of day does not add a dose on the done day',
        () async {
      final t = await seedTemplate(completions: ['2025-04-10', '2025-04-11']);
      await saveForm(t, t.copyWith(dateTime: DateTime(2025, 4, 10, 7)));

      final occ = await occurrences(
          t.id, DateTime(2025, 4, 10), DateTime(2025, 4, 12, 23));
      expect(occ.map((o) => o.dateTime), [DateTime(2025, 4, 12, 7)]);
      expect(await docCount(), 3, reason: 'series + two done doses');
    });

    test('every 8 h shifted by an hour keeps the ticked doses at their times',
        () async {
      final t = await seedTemplate(
        start: DateTime(2025, 4, 10, 8),
        recurrence: fixedEvery8h,
        completions: ['2025-04-10T08:00', '2025-04-10T16:00'],
      );
      await saveForm(t, t.copyWith(dateTime: DateTime(2025, 4, 10, 9)));

      final history = (await eventsCol().get())
          .docs
          .where((d) => d.id != t.id)
          .map((d) => PetEvent.fromFirestore(d).dateTime)
          .toList()
        ..sort();
      expect(history, [DateTime(2025, 4, 10, 8), DateTime(2025, 4, 10, 16)]);
      final occ = await occurrences(
          t.id, DateTime(2025, 4, 10), DateTime(2025, 4, 11, 12));
      expect(occ.map((o) => o.dateTime),
          [DateTime(2025, 4, 11, 1), DateTime(2025, 4, 11, 9)]);
    });

    test('every 8 h shifted by an hour keeps a deleted dose deleted',
        () async {
      for (final done in [const <String>[], ['2025-04-10T08:00']]) {
        final t = await seedTemplate(
          id: 'tmpl-${done.length}',
          start: DateTime(2025, 4, 10, 8),
          recurrence: fixedEvery8h,
          completions: done,
          exceptions: ['2025-04-11T00:00'],
        );
        await saveForm(t, t.copyWith(dateTime: DateTime(2025, 4, 10, 9)));

        final occ = await occurrences(
            t.id, DateTime(2025, 4, 10, 12), DateTime(2025, 4, 11, 12));
        expect(occ.map((o) => o.dateTime),
            [DateTime(2025, 4, 10, 17), DateTime(2025, 4, 11, 9)],
            reason: 'the 01:00 dose replaces the deleted 00:00 one '
                '(${done.length} done)');
        expect((await load(t.id)).recurrenceExceptions,
            isNot(contains('2025-04-11T00:00')));
      }
    });

    test('a form opened before a co-owner moved the series moves nothing',
        () async {
      final t = await seedTemplate(completions: ['2025-04-10']);
      // The co-owner moves the series to 18:00 and ticks the 11th…
      await saveForm(t, t.copyWith(dateTime: DateTime(2025, 4, 10, 18)));
      await repo.markAsDone((await occurrences(
              t.id, DateTime(2025, 4, 11), DateTime(2025, 4, 11, 23)))
          .single);
      // …while this form still shows 9:00; only the title is changed.
      await saveForm(t, t.copyWith(title: 'Antibiotic'));

      final stored = await load(t.id);
      expect((stored.title, stored.dateTime),
          ('Antibiotic', DateTime(2025, 4, 10, 18)));
      expect(stored.recurrenceCompletions, ['2025-04-11'],
          reason: 'the tick stays on the series, not turned into history');
      expect(await history(t.id), [(DateTime(2025, 4, 10, 9), true)],
          reason: 'only the co-owner\'s move made history');
    });

    test('a form opened before a co-owner changed the rule keeps their ticks',
        () async {
      final t = await seedTemplate(
          start: DateTime(2025, 4, 10, 8), recurrence: fixedEvery8h);
      // The co-owner makes it daily and ticks the 11th…
      await saveForm(t, t.copyWith(recurrence: fixedDaily));
      await repo.markAsDone((await occurrences(
              t.id, DateTime(2025, 4, 11), DateTime(2025, 4, 11, 23)))
          .single);
      // …while this form still shows "every 8 h"; only the title is changed.
      await saveForm(t, t.copyWith(title: 'Antibiotic'));

      final stored = await load(t.id);
      expect((stored.title, stored.recurrence), ('Antibiotic', fixedDaily));
      expect(stored.recurrenceCompletions, ['2025-04-11']);
      expect(await history(t.id), isEmpty);
    });

    test('a series with nothing done just moves', () async {
      final t = await seedTemplate();
      await saveForm(t, t.copyWith(dateTime: DateTime(2025, 4, 10, 18)));

      expect(await docCount(), 1);
      final occ = await occurrences(
          t.id, DateTime(2025, 4, 10), DateTime(2025, 4, 10, 23));
      expect(occ.single.dateTime, DateTime(2025, 4, 10, 18));
    });

    test('a dose ticked by a co-owner while the form was open survives',
        () async {
      final t = await seedTemplate();
      // Co-owner ticks today's dose after the form loaded the template.
      await repo.markAsDone((await occurrences(
              t.id, DateTime(2025, 4, 10), DateTime(2025, 4, 10, 23)))
          .single);
      await saveForm(t, t.copyWith(recurrence: fixedWeekly));

      expect((await load(t.id)).recurrenceCompletions, ['2025-04-10']);
    });
  });

  // ── deleting a series ──────────────────────────────────────────────────────

  group('deleting a series with split-off doses', () {
    /// A daily series whose time was changed after the 10th and 11th were
    /// done – those two are now history events.
    Future<PetEvent> movedSeries() async {
      final t = await seedTemplate(completions: ['2025-04-10', '2025-04-11']);
      await saveForm(t, t.copyWith(dateTime: DateTime(2025, 4, 10, 18)));
      expect(await history(t.id), hasLength(2));
      return load(t.id);
    }

    test('the whole series takes its history with it', () async {
      final t = await movedSeries();
      await repo.deleteSeries(t.id);
      expect(await docCount(), 0);
    });

    test('"from here" removes the history from that moment on only',
        () async {
      final t = await movedSeries();
      await repo.deleteSeriesFromDate(t.id, DateTime(2025, 4, 11, 9));

      expect(await history(t.id), [(DateTime(2025, 4, 10, 9), true)]);
      expect(await raw(t.id), containsPair('seriesHistory', hasLength(1)));
    });

    test('a single occurrence leaves the history alone', () async {
      final t = await movedSeries();
      final next = (await occurrences(
              t.id, DateTime(2025, 4, 12), DateTime(2025, 4, 12, 23)))
          .single;
      await repo.deleteOccurrence(next);
      expect(await history(t.id), hasLength(2));
    });

    test('a history dose deleted on its own doesn\'t block it', () async {
      final t = await movedSeries();
      final dose = (await eventsCol().get()).docs.firstWhere((d) => d.id != t.id);
      await repo.deleteEvent(PetEvent.fromFirestore(dose));

      await repo.deleteSeries(t.id);
      expect(await docCount(), 0);
    });

    test('a series turned into a one-off forgets its history', () async {
      final t = await movedSeries();
      await saveForm(t, t.copyWith(recurrence: afterDone30d));
      expect(await raw(t.id), isNot(contains('seriesHistory')));
    });
  });

  // ── round trips ────────────────────────────────────────────────────────────

  group('round trips', () {
    test('fixed → afterDone → fixed generates a single clean series', () async {
      final t = await seedTemplate(completions: ['2025-04-10']);
      await saveForm(t, t.copyWith(recurrence: afterDone30d));
      final mid = await load(t.id);
      await saveForm(mid, mid.copyWith(recurrence: fixedDaily));

      final stored = await load(t.id);
      expect(stored.isTemplate, isTrue);
      // The series restarts after the done dose, which stays in the history.
      expect(await docCount(), 2);
      final occ = await occurrences(
          t.id, DateTime(2025, 4, 10), DateTime(2025, 4, 11, 23));
      expect(occ.map((o) => (o.dateTime, o.isDone)),
          [(DateTime(2025, 4, 11, 9), false)]);
    });

    test('one-off → fixed → one-off is a plain event again', () async {
      final e = await seed(oneOff());
      await saveForm(e, e.copyWith(recurrence: fixedDaily));
      final mid = await load(e.id);
      // A dose ticked while it was a series.
      await repo.markAsDone((await occurrences(
              e.id, DateTime(2025, 4, 11), DateTime(2025, 4, 11, 23)))
          .single);
      await saveForm(mid, mid.copyWith(recurrence: null));

      final stored = await load(e.id);
      expect(stored.isTemplate, isFalse);
      expect(stored.recurrence, isNull);
      expect(stored.recurrenceCompletions, isEmpty);
      expect(stored.dateTime, DateTime(2025, 4, 12, 9));
      expect(await docCount(), 2, reason: 'the dose done on the 11th is kept');
    });
  });

  // ── done time ──────────────────────────────────────────────────────────────

  group('done time', () {
    test('markAsDone stores the given time on a regular event', () async {
      final e = await seed(oneOff());
      await repo.markAsDone(e, doneAt: DateTime(2025, 4, 10, 12));
      expect((await load(e.id)).doneAt, DateTime(2025, 4, 10, 12));
    });

    test('afterDone: the next occurrence counts from the given time', () async {
      final e = await seed(oneOff(recurrence: afterDone30d));
      await repo.markAsDone(e, doneAt: DateTime(2025, 4, 10, 12));
      final next = await load((await raw(e.id))['nextOccurrenceId'] as String);
      expect(next.dateTime, DateTime(2025, 5, 10, 12));
    });

    test('setDoneAt changes the time and moves the pending next occurrence',
        () async {
      final e = await seed(oneOff(recurrence: afterDone30d));
      await repo.markAsDone(e, doneAt: DateTime(2025, 4, 10, 19));
      final nextId = (await raw(e.id))['nextOccurrenceId'] as String;

      await repo.setDoneAt(await load(e.id), DateTime(2025, 4, 10, 12));

      expect((await load(e.id)).doneAt, DateTime(2025, 4, 10, 12));
      expect((await load(nextId)).dateTime, DateTime(2025, 5, 10, 12));
    });

    test('setDoneAt leaves a next occurrence the user edited alone', () async {
      final e = await seed(oneOff(recurrence: afterDone30d));
      await repo.markAsDone(e, doneAt: DateTime(2025, 4, 10, 19));
      final nextId = (await raw(e.id))['nextOccurrenceId'] as String;
      final next = await load(nextId);
      await saveForm(next, next.copyWith(recurrence: fixedWeekly));
      final before = (await load(nextId)).dateTime;

      await repo.setDoneAt(await load(e.id), DateTime(2025, 4, 10, 12));
      expect((await load(nextId)).dateTime, before);
    });

    test('a series dose shows the time it was done', () async {
      final t = await seedTemplate();
      final dose = (await occurrences(
              t.id, DateTime(2025, 4, 10), DateTime(2025, 4, 10, 23)))
          .single;
      await repo.markAsDone(dose, doneAt: DateTime(2025, 4, 10, 12));
      var shown = (await occurrences(
              t.id, DateTime(2025, 4, 10), DateTime(2025, 4, 10, 23)))
          .single;
      expect((shown.isDone, shown.doneAt), (true, DateTime(2025, 4, 10, 12)));

      await repo.setDoneAt(shown, DateTime(2025, 4, 10, 11, 30));
      shown = (await occurrences(
              t.id, DateTime(2025, 4, 10), DateTime(2025, 4, 10, 23)))
          .single;
      expect(shown.doneAt, DateTime(2025, 4, 10, 11, 30));
    });

    test('un-ticking a series dose forgets its done time', () async {
      final t = await seedTemplate();
      final dose = (await occurrences(
              t.id, DateTime(2025, 4, 10), DateTime(2025, 4, 10, 23)))
          .single;
      await repo.markAsDone(dose, doneAt: DateTime(2025, 4, 10, 12));
      await repo.markAsUndone(dose.copyWith(isDone: true));

      final stored = await load(t.id);
      expect(stored.recurrenceCompletions, isEmpty);
      expect(stored.recurrenceDoneAt, isEmpty);
    });
  });
}
