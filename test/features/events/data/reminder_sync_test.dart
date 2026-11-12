import 'package:flutter_test/flutter_test.dart';
import 'package:furry_diary/core/services/notification_service.dart';
import 'package:furry_diary/features/events/data/reminder_sync.dart';
import 'package:furry_diary/features/events/domain/event_model.dart';
import 'package:furry_diary/features/events/domain/event_type.dart';
import 'package:furry_diary/features/events/domain/recurrence_config.dart';
import 'package:furry_diary/features/pets/domain/pet_model.dart';
import 'package:furry_diary/features/pets/domain/pet_species.dart';
import 'package:mocktail/mocktail.dart';

class MockNotificationService extends Mock implements NotificationService {}

void main() {
  final now = DateTime(2026, 5, 10, 12, 0);
  const pet = Pet(
    id: 'pet-1',
    userId: 'alice',
    ownerIds: ['alice', 'bob'],
    name: 'Rex',
    species: PetSpecies.dog,
  );

  PetEvent event({
    String id = 'e1',
    String? petId = 'pet-1',
    DateTime? at,
    int? reminder = 30,
    bool isDone = false,
    bool isTemplate = false,
    RecurrenceConfig? recurrence,
    List<String> completions = const [],
    String? assigneeId,
  }) =>
      PetEvent(
        id: id,
        userId: 'bob', // created by the co-owner – must still remind alice
        petId: petId,
        title: 'Vaccine',
        type: EventType.values.first,
        dateTime: at ?? DateTime(2026, 5, 11, 9, 0),
        reminderMinutes: reminder,
        isDone: isDone,
        isTemplate: isTemplate,
        recurrence: recurrence,
        recurrenceCompletions: completions,
        assigneeId: assigneeId,
      );

  group('computeReminders', () {
    test('reminds only the assignee; unassigned events remind everyone', () {
      const daily = RecurrenceConfig(
          type: RecurrenceType.fixed, interval: 1, unit: RecurrenceUnit.days);
      final events = [
        event(id: 'all'),
        event(id: 'mine', assigneeId: 'alice'),
        event(id: 'bobs', assigneeId: 'bob'),
      ];
      final templates = [
        event(id: 'tAll', isTemplate: true, recurrence: daily),
        event(
            id: 'tBob', isTemplate: true, recurrence: daily, assigneeId: 'bob'),
      ];
      List<String> idsFor(String uid) => computeReminders(
            uid: uid,
            events: events,
            templates: templates,
            pets: [pet],
            now: now,
          ).map((r) => r.eventId).toSet().toList()
            ..sort();
      expect(idsFor('alice'), ['all', 'mine', 'tAll']);
      expect(idsFor('bob'), ['all', 'bobs', 'tAll', 'tBob']);
    });

    test('an assignee who left the pet falls back to everyone', () {
      // carol is no longer among the pet's owners
      final r = computeReminders(
        uid: 'alice',
        events: [event(assigneeId: 'carol')],
        templates: [],
        pets: [pet],
        now: now,
      );
      expect(r, hasLength(1));
    });

    test('an assignment on a single-owner pet doesn\'t count', () {
      // bob left; until the server resets assigneeId it still names him
      final solo = Pet(
          id: 'solo', userId: 'alice', name: 'Tom',
          species: pet.species, ownerIds: const ['alice']);
      final r = computeReminders(
        uid: 'alice',
        events: [event(petId: 'solo', assigneeId: 'bob')],
        templates: [],
        pets: [solo],
        now: now,
      );
      expect(r, hasLength(1));
    });

    test('schedules future events of any co-owner, with pet name and time', () {
      final r = computeReminders(
          uid: 'alice',
          events: [event()], templates: [], pets: [pet], now: now);
      expect(r, hasLength(1));
      expect(r.single.id, reminderIdFor('e1'));
      expect(r.single.at, DateTime(2026, 5, 11, 8, 30));
      expect(r.single.title, 'Vaccine');
      expect(r.single.body, 'Rex · 09:00');
      expect(r.single.route, '/events/e1');
    });

    test('skips done events, events without reminder and past reminders', () {
      final r = computeReminders(
        uid: 'alice',
        events: [
          event(id: 'done', isDone: true),
          event(id: 'none', reminder: null),
          event(id: 'past', at: DateTime(2026, 5, 10, 12, 10)), // reminder 11:40
        ],
        templates: [],
        pets: [pet],
        now: now,
      );
      expect(r, isEmpty);
    });

    test('personal event body is just the time', () {
      final r = computeReminders(
          uid: 'alice',
          events: [event(petId: null)], templates: [], pets: [], now: now);
      expect(r.single.body, '09:00');
    });

    test('fixed series: next occurrence whose reminder is still ahead', () {
      const daily = RecurrenceConfig(
          type: RecurrenceType.fixed, interval: 1, unit: RecurrenceUnit.days);
      final tmpl = event(
        id: 't1',
        isTemplate: true,
        recurrence: daily,
        at: DateTime(2026, 5, 1, 12, 15), // daily 12:15, reminder 11:45
        // tomorrow's dose already ticked off in advance
        completions: const ['2026-05-11'],
      );
      final r = computeReminders(
          uid: 'alice',
          events: [], templates: [tmpl], pets: [pet], now: now);
      // today 12:15 → reminder 11:45 already passed; 11.05 completed → 12.05
      expect(r.first.at, DateTime(2026, 5, 12, 11, 45));
      expect(r.first.id, reminderIdFor('t1'));
      // the tap opens that occurrence, not the bare template
      expect(r.first.route,
          '/events/t1?at=${Uri.encodeQueryComponent('2026-05-12T12:15:00.000')}');
    });

    test('templates in the events list are not scheduled twice', () {
      const daily = RecurrenceConfig(
          type: RecurrenceType.fixed, interval: 1, unit: RecurrenceUnit.days);
      final tmpl = event(id: 't1', isTemplate: true, recurrence: daily);
      final r = computeReminders(
          uid: 'alice',
          events: [tmpl], templates: [tmpl], pets: [pet], now: now);
      expect(r, hasLength(seriesRemindersAhead));
      expect(r.map((s) => s.id).toSet(), hasLength(r.length));
    });

    test('keeps only the nearest [limit] reminders, sorted', () {
      final events = [
        for (var i = 0; i < 5; i++)
          event(id: 'e$i', at: DateTime(2026, 6, 5 - i, 9)),
      ];
      final r = computeReminders(
          uid: 'alice',
          events: events, templates: [], pets: [pet], now: now, limit: 3);
      expect(r.map((e) => e.eventId), ['e4', 'e3', 'e2']);
    });

    test('a series gets reminders for its next doses, not only the first', () {
      // Dismissing the 07:45 reminder of an "every 8 h" series without
      // opening the app must not end the reminders.
      const every8h = RecurrenceConfig(
          type: RecurrenceType.fixed, interval: 8, unit: RecurrenceUnit.hours);
      final tmpl = event(
          id: 't8',
          isTemplate: true,
          recurrence: every8h,
          at: DateTime(2026, 5, 1, 8));
      final r = computeReminders(
          uid: 'alice', events: [], templates: [tmpl], pets: [pet], now: now);
      expect(r, hasLength(seriesRemindersAhead));
      expect(r.map((s) => s.id).toSet(), hasLength(seriesRemindersAhead));
      expect(r.first.id, reminderIdFor('t8'));
      for (var i = 1; i < r.length; i++) {
        expect(r[i].occurrence!.difference(r[i - 1].occurrence!),
            const Duration(hours: 8));
      }
    });

    test('a series gets no reminders beyond a week', () {
      const weekly = RecurrenceConfig(
          type: RecurrenceType.fixed, interval: 1, unit: RecurrenceUnit.weeks);
      final tmpl = event(id: 'tw', isTemplate: true, recurrence: weekly);
      final r = computeReminders(
          uid: 'alice', events: [], templates: [tmpl], pets: [pet], now: now);
      expect(r, hasLength(1));
    });

    test('a stored interval of 0 does not hang', () {
      const broken = RecurrenceConfig(
          type: RecurrenceType.fixed, interval: 0, unit: RecurrenceUnit.months);
      final tmpl = event(id: 't0', isTemplate: true, recurrence: broken);
      expect(
        computeReminders(uid: 'alice', events: [], templates: [tmpl], pets: [], now: now),
        hasLength(1),
      );
    });
  });

  group('ReminderSync', () {
    late MockNotificationService notifications;
    late ReminderSync sync;

    ReminderSpec spec(int id, {String title = 'T'}) => ReminderSpec(
          id: id,
          eventId: 'ev$id',
          title: title,
          body: 'b',
          at: DateTime(2030, 1, 1, 8),
        );

    setUp(() {
      notifications = MockNotificationService();
      sync = ReminderSync(notifications);
      when(() => notifications.pendingIds()).thenAnswer((_) async => <int>{});
      when(() => notifications.cancelNotification(any()))
          .thenAnswer((_) async {});
      when(() => notifications.cancelAll()).thenAnswer((_) async {});
      when(() => notifications.scheduleEventReminder(
            id: any(named: 'id'),
            title: any(named: 'title'),
            body: any(named: 'body'),
            scheduledAt: any(named: 'scheduledAt'),
            payload: any(named: 'payload'),
            promptForPermission: any(named: 'promptForPermission'),
          )).thenAnswer((_) async {});
    });

    test('schedules wanted reminders without prompting for permission',
        () async {
      await sync.apply([spec(1)]);
      verify(() => notifications.scheduleEventReminder(
            id: 1,
            title: 'T',
            body: 'b',
            scheduledAt: DateTime(2030, 1, 1, 8),
            payload: '/events/ev1',
            promptForPermission: false,
          )).called(1);
    });

    test('cancels pending reminders that are no longer wanted', () async {
      when(() => notifications.pendingIds())
          .thenAnswer((_) async => {1, 99});
      await sync.apply([spec(1)]);
      verify(() => notifications.cancelNotification(99)).called(1);
      verifyNever(() => notifications.cancelNotification(1));
    });

    test('does not reschedule an unchanged, still pending reminder', () async {
      await sync.apply([spec(1)]);
      when(() => notifications.pendingIds()).thenAnswer((_) async => {1});
      await sync.apply([spec(1)]);
      verify(() => notifications.scheduleEventReminder(
            id: 1,
            title: any(named: 'title'),
            body: any(named: 'body'),
            scheduledAt: any(named: 'scheduledAt'),
            payload: any(named: 'payload'),
            promptForPermission: any(named: 'promptForPermission'),
          )).called(1);
    });

    test('reschedules when the content changes', () async {
      await sync.apply([spec(1)]);
      when(() => notifications.pendingIds()).thenAnswer((_) async => {1});
      await sync.apply([spec(1, title: 'Renamed')]);
      verify(() => notifications.scheduleEventReminder(
            id: 1,
            title: 'Renamed',
            body: any(named: 'body'),
            scheduledAt: any(named: 'scheduledAt'),
            payload: any(named: 'payload'),
            promptForPermission: false,
          )).called(1);
    });

    test('one failing reminder does not abort the rest of the batch',
        () async {
      when(() => notifications.scheduleEventReminder(
            id: 1,
            title: any(named: 'title'),
            body: any(named: 'body'),
            scheduledAt: any(named: 'scheduledAt'),
            payload: any(named: 'payload'),
            promptForPermission: any(named: 'promptForPermission'),
          )).thenThrow(ArgumentError('boom'));
      await sync.apply([spec(1), spec(2)]);
      verify(() => notifications.scheduleEventReminder(
            id: 2,
            title: any(named: 'title'),
            body: any(named: 'body'),
            scheduledAt: any(named: 'scheduledAt'),
            payload: any(named: 'payload'),
            promptForPermission: any(named: 'promptForPermission'),
          )).called(1);
    });

    test('skips reminders whose moment has already passed', () async {
      final past = ReminderSpec(
        id: 7,
        eventId: 'ev7',
        title: 'T',
        body: 'b',
        at: DateTime.now().subtract(const Duration(minutes: 1)),
      );
      await sync.apply([past]);
      verifyNever(() => notifications.scheduleEventReminder(
            id: any(named: 'id'),
            title: any(named: 'title'),
            body: any(named: 'body'),
            scheduledAt: any(named: 'scheduledAt'),
            payload: any(named: 'payload'),
            promptForPermission: any(named: 'promptForPermission'),
          ));
    });

    test('clear() cancels everything (sign-out)', () async {
      await sync.apply([spec(1)]);
      await sync.clear();
      verify(() => notifications.cancelAll()).called(1);
    });
  });

  group('isDoneEventRoute', () {
    const daily = RecurrenceConfig(
        type: RecurrenceType.fixed, interval: 1, unit: RecurrenceUnit.days);
    final done = DateTime(2026, 5, 9, 9);
    final pending = DateTime(2026, 5, 11, 9);
    final events = [event(id: 'd', isDone: true), event(id: 'p')];
    final templates = [
      event(
        id: 't',
        isTemplate: true,
        recurrence: daily,
        at: DateTime(2026, 5, 1, 9),
        completions: [RecurrenceConfig.isoDateKey(done)],
      ),
    ];
    bool check(String route) =>
        isDoneEventRoute(route, events: events, templates: templates);
    String occ(DateTime at) => ReminderSpec(
            id: 0, eventId: 't', title: '', body: '', at: at, occurrence: at)
        .route;

    test('a done event is done, a pending one is not', () {
      expect(check('/events/d'), isTrue);
      expect(check('/events/p'), isFalse);
    });

    test('a completed series occurrence is done, the others are not', () {
      expect(check(occ(done)), isTrue);
      expect(check(occ(pending)), isFalse);
      expect(check('/events/t'), isFalse);
    });

    test('unknown events and other routes are left alone', () {
      expect(check('/events/missing'), isFalse);
      expect(check('/pets/d'), isFalse);
    });
  });

  group('ReminderSync – notifications already shown', () {
    late MockNotificationService notifications;
    late ReminderSync sync;

    setUp(() {
      notifications = MockNotificationService();
      sync = ReminderSync(notifications);
      when(() => notifications.pendingIds()).thenAnswer((_) async => {5});
      when(() => notifications.cancelNotification(any()))
          .thenAnswer((_) async {});
      when(() => notifications.scheduleEventReminder(
            id: any(named: 'id'),
            title: any(named: 'title'),
            body: any(named: 'body'),
            scheduledAt: any(named: 'scheduledAt'),
            payload: any(named: 'payload'),
            promptForPermission: any(named: 'promptForPermission'),
          )).thenAnswer((_) async {});
      when(() => notifications.activeNotifications()).thenAnswer((_) async => {
            3: '/events/done',
            4: '/events/open',
            5: '/events/tmpl?at=x', // shares the id of a pending reminder
          });
    });

    test('removes the ones about done events and reschedules a shared id',
        () async {
      final next = ReminderSpec(
          id: 5, eventId: 'tmpl', title: 'T', body: 'b', at: DateTime(2030));
      // The first sync records id 5 as scheduled; the second one, after the
      // occurrence shown in the tray was ticked off, must schedule it again.
      await sync.apply([next]);
      await sync.apply([next],
          isDone: (r) => r == '/events/done' || r.startsWith('/events/tmpl'));

      verify(() => notifications.cancelNotification(3)).called(1);
      verify(() => notifications.cancelNotification(5)).called(1);
      verifyNever(() => notifications.cancelNotification(4));
      verify(() => notifications.scheduleEventReminder(
            id: 5,
            title: any(named: 'title'),
            body: any(named: 'body'),
            scheduledAt: any(named: 'scheduledAt'),
            payload: any(named: 'payload'),
            promptForPermission: any(named: 'promptForPermission'),
          )).called(2);
    });
  });
}
