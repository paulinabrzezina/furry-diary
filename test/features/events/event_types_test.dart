// Scenario tests for the three kinds of events: one-off, fixed series
// (template + virtual occurrences) and after-done series (the next occurrence
// is created when the previous one is completed). Domain math + repository
// writes, end to end on a fake Firestore.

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

const _daily = RecurrenceConfig(
    type: RecurrenceType.fixed, interval: 1, unit: RecurrenceUnit.days);

void main() {
  group('recurrence math', () {
    test('daily series keeps its wall-clock time across DST changes', () {
      // Spans the end of summer time in Europe (25 Oct 2026) and the start
      // (29 Mar 2026). With 24 h steps the dose moved to 07:00 / 09:00.
      for (final start in [DateTime(2026, 10, 20, 8), DateTime(2026, 3, 25, 8)]) {
        final dates = _daily.generateOccurrencesForRange(
          templateDateTime: start,
          from: start,
          to: start.add(const Duration(days: 10)),
        );
        expect(dates.length, greaterThanOrEqualTo(10));
        expect(dates.every((d) => d.hour == 8 && d.minute == 0), isTrue,
            reason: dates.toString());
      }
    });

    test('weekly series also keeps the time and the weekday across DST', () {
      const weekly = RecurrenceConfig(
          type: RecurrenceType.fixed, interval: 1, unit: RecurrenceUnit.weeks);
      final start = DateTime(2026, 10, 1, 19, 30);
      final dates = weekly.generateOccurrencesForRange(
          templateDateTime: start, from: start, to: DateTime(2026, 12, 1));
      expect(dates.every((d) => d.hour == 19 && d.weekday == start.weekday),
          isTrue);
    });

    test('monthly series from the 31st does not drift', () {
      const monthly = RecurrenceConfig(
          type: RecurrenceType.fixed, interval: 1, unit: RecurrenceUnit.months);
      final dates = monthly.generateOccurrencesForRange(
        templateDateTime: DateTime(2026, 1, 31, 9),
        from: DateTime(2026, 1, 1),
        to: DateTime(2026, 6, 1),
      );
      expect(dates.map((d) => d.day), [31, 28, 31, 30, 31]);
    });

    test('yearly series from 29 Feb lands on 28 Feb, then 29 Feb again', () {
      const yearly = RecurrenceConfig(
          type: RecurrenceType.fixed, interval: 1, unit: RecurrenceUnit.years);
      final dates = yearly.generateOccurrencesForRange(
        templateDateTime: DateTime(2024, 2, 29),
        from: DateTime(2024, 1, 1),
        to: DateTime(2028, 12, 31),
      );
      expect(dates, [
        DateTime(2024, 2, 29), DateTime(2025, 2, 28), DateTime(2026, 2, 28),
        DateTime(2027, 2, 28), DateTime(2028, 2, 29),
      ]);
    });

    test('a long-running series: shortcut start equals step-by-step', () {
      for (final unit in RecurrenceUnit.values) {
        final rec = RecurrenceConfig(
            type: RecurrenceType.fixed, interval: 3, unit: unit);
        final t = DateTime(2019, 5, 31, 7, 15);
        final from = DateTime(2026, 7, 4, 12);
        final to = unit == RecurrenceUnit.hours
            ? from.add(const Duration(days: 2))
            : DateTime(2032, 1, 1);
        final fast = rec.generateOccurrencesForRange(
            templateDateTime: t, from: from, to: to);
        final all = rec
            .generateOccurrencesForRange(
                templateDateTime: t, from: t, to: to)
            .where((d) => !d.isBefore(from))
            .toList();
        expect(fast, all, reason: unit.name);
        expect(fast, isNotEmpty, reason: unit.name);
      }
    });

    test('end date picked in the calendar includes that whole day', () {
      final rec = RecurrenceConfig(
        type: RecurrenceType.fixed,
        interval: 1,
        unit: RecurrenceUnit.days,
        endDate: DateTime(2026, 4, 19), // picker → local midnight
      );
      final dates = rec.generateOccurrencesForRange(
        templateDateTime: DateTime(2026, 4, 17, 8),
        from: DateTime(2026, 4, 1),
        to: DateTime(2026, 5, 1),
      );
      expect(dates.last, DateTime(2026, 4, 19, 8));
      expect(dates, hasLength(3));
    });

    test('hourly series: each dose has its own completion key', () {
      const every8h = RecurrenceConfig(
          type: RecurrenceType.fixed, interval: 8, unit: RecurrenceUnit.hours);
      final dose = DateTime(2026, 5, 10, 8);
      expect(every8h.occurrenceKey(dose), '2026-05-10T08:00');
      expect(_daily.occurrenceKey(dose), '2026-05-10');

      final tmpl = _template(recurrence: every8h, at: DateTime(2026, 5, 10));
      final occ = generateVirtualEvents(
        templates: [
          tmpl.copyWith(recurrenceCompletions: ['2026-05-10T08:00']),
        ],
        from: DateTime(2026, 5, 10),
        to: DateTime(2026, 5, 10, 23),
      );
      expect({for (final e in occ) e.dateTime.hour: e.isDone},
          {0: false, 8: true, 16: false});
    });

    test('hourly series: a legacy date-only key still marks the whole day',
        () {
      const every8h = RecurrenceConfig(
          type: RecurrenceType.fixed, interval: 8, unit: RecurrenceUnit.hours);
      final tmpl = _template(recurrence: every8h, at: DateTime(2026, 5, 10))
          .copyWith(recurrenceCompletions: ['2026-05-10']);
      final occ = generateVirtualEvents(
          templates: [tmpl],
          from: DateTime(2026, 5, 10),
          to: DateTime(2026, 5, 10, 23));
      expect(occ.every((e) => e.isDone), isTrue);
    });
  });
    test('nextOccurrenceFrom finds the last day of a picker end date', () {
      final rec = RecurrenceConfig(
        type: RecurrenceType.fixed,
        interval: 1,
        unit: RecurrenceUnit.days,
        endDate: DateTime(2026, 10, 30),
      );
      expect(
        rec.nextOccurrenceFrom(
            templateDateTime: DateTime(2026, 10, 1, 8),
            from: DateTime(2026, 10, 29, 9)),
        DateTime(2026, 10, 30, 8),
      );
    });

    test('nextOccurrenceFrom finds a series that starts weeks from now', () {
      final start = DateTime(2026, 12, 24, 8);
      expect(
        _daily.nextOccurrenceFrom(
            templateDateTime: start, from: DateTime(2026, 10, 24)),
        start,
      );
    });


  group('repository flows', () {
    late FakeFirebaseFirestore firestore;
    late EventRepository repo;
    late MockNotificationService notifications;

    setUp(() {
      firestore = FakeFirebaseFirestore();
      notifications = MockNotificationService();
      when(() => notifications.ensurePermission())
          .thenAnswer((_) async => true);
      when(() => notifications.cancelNotification(any()))
          .thenAnswer((_) async {});
      repo = EventRepository(
        notificationService: notifications,
        firestore: firestore,
        auth: MockFirebaseAuth(
            signedIn: true, mockUser: MockUser(uid: 'alice')),
      );
    });

    Future<List<PetEvent>> allDocs() async => (await firestore
            .collection(AppConstants.eventsCollection)
            .get())
        .docs
        .map(PetEvent.fromFirestore)
        .toList();

    test('one-off: add → done → undone, no extra documents', () async {
      final e = await repo.addEvent(
        title: 'Vet',
        type: EventType.vet,
        dateTime: DateTime.now().add(const Duration(days: 2)),
        reminderMinutes: 60,
      );
      expect(e.isTemplate, isFalse);
      expect(e.notificationId, isNotNull);
      verify(() => notifications.ensurePermission()).called(1);

      await repo.markAsDone(e);
      var docs = await allDocs();
      expect(docs.single.isDone, isTrue);

      await repo.markAsUndone(docs.single);
      docs = await allDocs();
      expect(docs, hasLength(1));
      expect(docs.single.isDone, isFalse);
    });

    test('fixed: one template doc, occurrences completed one by one',
        () async {
      final start = DateTime(2026, 10, 20, 8);
      final tmpl = await repo.addEvent(
        title: 'Pill',
        type: EventType.medication,
        dateTime: start,
        recurrence: _daily,
      );
      expect((await allDocs()).single.isTemplate, isTrue);

      List<PetEvent> occurrences(PetEvent t) => generateVirtualEvents(
          templates: [t], from: start, to: DateTime(2026, 10, 27, 23));

      var occ = occurrences(tmpl);
      expect(occ, hasLength(8));

      // complete the 26 Oct dose (first day after the DST change)
      await repo.markAsDone(occ[6]);
      var saved = (await allDocs()).single;
      expect(saved.recurrenceCompletions, ['2026-10-26']);
      occ = occurrences(saved);
      expect(occ.where((e) => e.isDone).map((e) => e.dateTime),
          [DateTime(2026, 10, 26, 8)]);

      // skip the 27 Oct dose, then undo the completion
      await repo.deleteOccurrence(occ[7]);
      await repo.markAsUndone(occ[6]);
      saved = (await allDocs()).single;
      occ = occurrences(saved);
      expect(occ, hasLength(7));
      expect(occ.any((e) => e.isDone), isFalse);

      // end the series from 24 Oct on
      await repo.deleteSeriesFromDate(tmpl.id, DateTime(2026, 10, 24, 8));
      saved = (await allDocs()).single;
      expect(occurrences(saved).last.dateTime, DateTime(2026, 10, 23, 8));
      expect(await allDocs(), hasLength(1));
    });

    test('fixed hourly: completing one dose leaves the others open', () async {
      const every8h = RecurrenceConfig(
          type: RecurrenceType.fixed, interval: 8, unit: RecurrenceUnit.hours);
      final tmpl = await repo.addEvent(
        title: 'Antibiotic',
        type: EventType.medication,
        dateTime: DateTime(2026, 5, 10),
        recurrence: every8h,
      );
      List<PetEvent> day(PetEvent t) => generateVirtualEvents(
          templates: [t],
          from: DateTime(2026, 5, 10),
          to: DateTime(2026, 5, 10, 23));

      await repo.markAsDone(day(tmpl)[1]); // 08:00
      final saved = (await allDocs()).single;
      expect(day(saved).map((e) => e.isDone), [false, true, false]);

      // deleting the series from 16:00 keeps 00:00 and 08:00 of that day
      await repo.deleteSeriesFromDate(tmpl.id, DateTime(2026, 5, 10, 16));
      final cut = (await allDocs()).single;
      expect(day(cut).map((e) => e.dateTime.hour), [0, 8]);
    });

    test('after-done: completing creates exactly one next occurrence',
        () async {
      const monthly = RecurrenceConfig(
          type: RecurrenceType.afterDone,
          interval: 1,
          unit: RecurrenceUnit.months);
      final first = await repo.addEvent(
        title: 'Flea drops',
        type: EventType.medication,
        dateTime: DateTime.now().subtract(const Duration(days: 3)),
        recurrence: monthly,
        reminderMinutes: 30,
      );
      expect(first.isTemplate, isFalse);

      // A second tap with the same stale object (isDone=false in memory) –
      // the transaction reads the stored state, so no second copy is made.
      // (Truly concurrent taps rely on Firestore transaction retries, which
      // the fake Firestore does not emulate.)
      await repo.markAsDone(first);
      await repo.markAsDone(first);

      final docs = await allDocs();
      expect(docs, hasLength(2));
      final done = docs.singleWhere((e) => e.id == first.id);
      final next = docs.singleWhere((e) => e.id != first.id);
      expect(done.isDone, isTrue);
      expect(next.isDone, isFalse);
      expect(next.title, 'Flea drops');
      expect(next.recurrence, monthly);
      expect(next.reminderMinutes, 30);
      // counted from the completion moment, not from the original date
      final expected = monthly.nextDate(DateTime.now());
      expect(next.dateTime.difference(expected).inMinutes.abs(),
          lessThanOrEqualTo(1));
    });

    test('completing a series occurrence does not cancel any reminder',
        () async {
      // ReminderSync owns scheduling; a cancel after the write used to delete
      // the reminder the sync had just set for the next occurrence.
      final tmpl = await repo.addEvent(
        title: 'Pill',
        type: EventType.medication,
        dateTime: DateTime.now().subtract(const Duration(days: 1)),
        recurrence: _daily,
        reminderMinutes: 15,
      );
      final occ = generateVirtualEvents(
          templates: [tmpl],
          from: DateTime.now().subtract(const Duration(days: 1, minutes: 1)),
          to: DateTime.now());
      await repo.markAsDone(occ.first);
      verifyNever(() => notifications.cancelNotification(any()));
    });

    test('after-done: no new occurrence past the series end date', () async {
      final rec = RecurrenceConfig(
        type: RecurrenceType.afterDone,
        interval: 1,
        unit: RecurrenceUnit.months,
        endDate: DateTime.now().add(const Duration(days: 5)),
      );
      final e = await repo.addEvent(
        title: 'Last dose',
        type: EventType.medication,
        dateTime: DateTime.now(),
        recurrence: rec,
      );
      await repo.markAsDone(e);
      expect(await allDocs(), hasLength(1));
    });
  });
}

PetEvent _template({required RecurrenceConfig recurrence, required DateTime at}) =>
    PetEvent(
      id: 'tmpl',
      userId: 'alice',
      title: 'Dose',
      type: EventType.medication,
      dateTime: at,
      isTemplate: true,
      recurrence: recurrence,
    );
