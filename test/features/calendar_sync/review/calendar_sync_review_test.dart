import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_auth_mocks/firebase_auth_mocks.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:furry_diary/core/providers/auth_provider.dart';
import 'package:furry_diary/features/calendar_sync/data/calendar_gateway.dart';
import 'package:furry_diary/features/calendar_sync/data/calendar_sync.dart';
import 'package:furry_diary/features/events/data/event_repository.dart';
import 'package:furry_diary/features/events/domain/event_model.dart';
import 'package:furry_diary/features/events/domain/event_type.dart';
import 'package:furry_diary/features/events/domain/recurrence_config.dart';
import 'package:furry_diary/features/pets/data/pet_repository.dart';
import 'package:furry_diary/features/pets/domain/pet_model.dart';
import 'package:furry_diary/features/pets/domain/pet_species.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Several device calendars (by id). Like Android's Instances query,
/// [events] returns everything that overlaps the range.
class MultiCalendar implements CalendarGateway {
  final stores = <String, Map<String, DeviceCalendarEvent>>{};
  var _nextId = 0;
  bool permission = true;
  Object? failReads;

  /// While set, deletes wait for it – a cleanup caught half-way.
  Completer<void>? deleteGate;
  final deleteStarted = Completer<void>();

  Map<String, DeviceCalendarEvent> store(String id) => stores[id] ??= {};

  List<CalendarMarker> markers(String id) => [
        for (final e in store(id).values)
          if (CalendarMarker.parse(e.description) case final m?) m
      ];

  @override
  Future<bool> hasPermission() async => permission;
  @override
  Future<bool> requestPermission() async => permission;
  @override
  Future<List<DeviceCalendar>> writableCalendars() async => const [
        DeviceCalendar(id: 'A', name: 'A'),
        DeviceCalendar(id: 'B', name: 'B'),
      ];

  @override
  Future<List<DeviceCalendarEvent>> events(
      String calendarId, DateTime from, DateTime to) async {
    if (failReads != null) throw failReads!;
    return store(calendarId)
        .values
        .where((e) => e.end.isAfter(from) && e.start.isBefore(to))
        .toList();
  }

  @override
  Future<void> save(String calendarId, DeviceCalendarEvent e) async {
    final id = e.id ?? 'ev${_nextId++}';
    store(calendarId)[id] = DeviceCalendarEvent(
        id: id,
        title: e.title,
        description: e.description,
        start: e.start,
        end: e.end);
  }

  @override
  Future<void> delete(String calendarId, String eventId) async {
    if (!deleteStarted.isCompleted) deleteStarted.complete();
    if (deleteGate != null) await deleteGate!.future;
    store(calendarId).remove(eventId);
  }
}

void main() {
  const ala = 'uid-ala';
  const burek = Pet(
    id: 'pet-1',
    userId: ala,
    name: 'Burek',
    species: PetSpecies.dog,
    ownerIds: [ala],
  );

  PetEvent event(String id, DateTime at) => PetEvent(
        id: id,
        userId: ala,
        petId: 'pet-1',
        title: 'Vet',
        type: EventType.vaccination,
        dateTime: at,
      );

  List<CalendarEntry> entriesAt(DateTime now, List<PetEvent> events,
          {List<PetEvent> templates = const []}) =>
      computeCalendarEntries(
        uid: ala,
        events: events,
        templates: templates,
        pets: [burek],
        now: now,
        productLabel: 'Product',
      );

  final soon = DateTime.now().add(const Duration(days: 3));

  var tags = 0;
  String nextTag() => (tags++).toRadixString(16).padLeft(8, '0');

  Future<void> sync(MultiCalendar cal, DateTime now, List<CalendarEntry> e) =>
      reconcileCalendar(
        gateway: cal,
        calendarId: 'A',
        owner: calendarOwnerFor(ala),
        entries: e,
        now: now,
        newTag: nextTag,
      );

  group('window edges', () {
    // Regression (was a bug): an event late yesterday overlaps today's window and gets deleted.
    test('an event from late yesterday stays in the calendar', () async {
      final cal = MultiCalendar();
      final yesterday = DateTime(2026, 11, 1, 23, 45);
      final evening = DateTime(2026, 11, 1, 20);
      // Synced last evening, while the event was still upcoming.
      await sync(cal, evening, entriesAt(evening, [event('late', yesterday)]));
      expect(cal.markers('A').map((m) => m.key), ['late']);

      // Next morning: the event is history and must be left alone
      // (CLAUDE.md: "never touches ... anything before today").
      final morning = DateTime(2026, 11, 2, 9);
      await sync(cal, morning, entriesAt(morning, [event('late', yesterday)]));

      expect(cal.markers('A').map((m) => m.key), ['late']);
    });

    // Regression (was a bug): entries computed before midnight, reconciled after it, are re-added.
    test('a sync that crosses midnight adds no duplicates in the past',
        () async {
      final cal = MultiCalendar();
      final before = DateTime(2026, 11, 1, 23, 59);
      final at = DateTime(2026, 11, 1, 23, 0);
      final wanted = entriesAt(before, [event('e1', at)]);
      await sync(cal, before, wanted);
      // The same (stale) entries reconciled a minute later – queued behind a
      // long sync, or a sync started at 23:59.
      await sync(cal, DateTime(2026, 11, 2, 0, 1), wanted);

      expect(cal.markers('A'), hasLength(1));
    });
  });

  group('markers', () {
    // Regression (was a bug): text the user typed after the marker hides it – permanent duplicate.
    test('a note added below the marker in Google Calendar keeps the copy',
        () async {
      final cal = MultiCalendar();
      final now = DateTime(2026, 11, 2, 9);
      final wanted = entriesAt(now, [event('e1', DateTime(2026, 11, 10, 17))]);
      await sync(cal, now, wanted);
      final copy = cal.store('A').values.single;
      // The user appends a note in the Google Calendar app.
      await cal.save(
          'A',
          DeviceCalendarEvent(
              id: copy.id,
              title: copy.title,
              description: '${copy.description}\nBring the booklet',
              start: copy.start,
              end: copy.end));

      await sync(cal, now, wanted);

      expect(cal.store('A'), hasLength(1));
    });

    test('a title with special characters is stable (no update loop)',
        () async {
      final cal = MultiCalendar();
      final now = DateTime(2026, 11, 2, 9);
      final e = event('e1', DateTime(2026, 11, 10, 17)).copyWith(
          title: 'Vet #fd ü 🐶 – "quote" \\ \$1',
          notes: 'FurryDiary #fd fake 00000000 00000000\nreal note');
      await sync(cal, now, entriesAt(now, [e]));
      final before = Map.of(cal.store('A'));
      await sync(cal, now, entriesAt(now, [e]));
      expect(cal.store('A').keys, before.keys);
      expect(cal.markers('A').single.key, 'e1');
    });
  });

  group('series', () {
    // Regression (was a bug): hourly occurrence keys are local wall-clock time, so the two doses
    // in the repeated hour at the DST fall-back share one key.
    test('hourly series keys are unique across the DST fall-back', () {
      // Europe/Warsaw: 2026-10-25 03:00 CEST → 02:00 CET.
      final start = DateTime(2026, 10, 25, 1);
      final hasFallBack =
          start.add(const Duration(hours: 2)).hour == 2; // repeated hour
      if (!hasFallBack) {
        markTestSkipped('needs a time zone with a DST fall-back on 25 Oct');
        return;
      }
      final template = event('t1', start).copyWith(
        isTemplate: true,
        recurrence: const RecurrenceConfig(
            type: RecurrenceType.fixed,
            interval: 1,
            unit: RecurrenceUnit.hours),
      );
      final keys = entriesAt(DateTime(2026, 10, 25, 0, 30), const [],
              templates: [template])
          .map((e) => e.key)
          .toList();
      expect(keys.toSet(), hasLength(keys.length));
    });
  });

  group('CalendarSync queue', () {
    const settings =
        CalendarSyncSettings(calendarId: 'A', calendarName: 'A', uid: ala);


    test('a failing calendar does not leave the queue stuck', () async {
      final cal = MultiCalendar()..failReads = StateError('calendar deleted');
      final sync = CalendarSync(cal);
      await sync.apply(settings, entriesAt(DateTime.now(), [event('e1', soon)]));
      await sync.remove(settings); // completes despite the failure
      cal.failReads = null;
      await sync.apply(settings, entriesAt(DateTime.now(), [event('e1', soon)]));
      expect(cal.markers('A'), hasLength(1));
    });

    test('permission revoked: nothing is touched', () async {
      final cal = MultiCalendar();
      final sync = CalendarSync(cal);
      await sync.apply(settings, entriesAt(DateTime.now(), [event('e1', soon)]));
      cal.permission = false;
      await sync.apply(settings, const []);
      await sync.remove(settings);
      expect(cal.markers('A'), hasLength(1));
    });
  });

  group('switching calendars', () {
    // Regression (was a bug): enable() keeps the old settings in state during the cleanup, so a
    // data change in that time queues a sync of the OLD calendar after it.
    test('a data change during the switch leaves nothing in the old calendar',
        () async {
      SharedPreferences.setMockInitialValues({
        'calendar_sync_calendar_id': 'A',
        'calendar_sync_calendar_name': 'A',
        'calendar_sync_uid': ala,
      });
      final cal = MultiCalendar();
      final events = StreamController<List<PetEvent>>.broadcast();
      final c = ProviderContainer(overrides: [
        calendarGatewayProvider.overrideWithValue(cal),
        authUserProvider
            .overrideWith((ref) => Stream<User?>.value(MockUser(uid: ala))),
        petsStreamProvider.overrideWith((ref) => Stream.value([burek])),
        eventTemplatesStreamProvider
            .overrideWith((ref) => Stream.value(const <PetEvent>[])),
        recentVisibleEventsProvider.overrideWith((ref) => events.stream),
      ]);
      addTearDown(c.dispose);
      addTearDown(events.close);
      c.listen(calendarSyncProvider, (_, __) {});

      Future<void> settle() async {
        for (var i = 0; i < 20; i++) {
          await Future<void>.delayed(Duration.zero);
        }
      }

      await c.read(calendarSyncSettingsProvider.future);
      await settle();
      events.add([event('e1', soon)]);
      await settle();
      expect(cal.markers('A'), hasLength(1));

      // Switch to calendar B; the cleanup of A is caught half-way…
      cal.deleteGate = Completer<void>();
      final switching = c
          .read(calendarSyncSettingsProvider.notifier)
          .enable(const DeviceCalendar(id: 'B', name: 'B'), ala);
      await cal.deleteStarted.future;
      // …when a co-owner adds an event (or the app resumes).
      events.add([event('e1', soon), event('e2', soon)]);
      await settle();
      cal.deleteGate!.complete();
      await switching;
      await settle();

      expect(cal.markers('B').map((m) => m.key), unorderedEquals(['e1', 'e2']));
      expect(cal.markers('A'), isEmpty,
          reason: 'events re-added to the old calendar stay there for good');
    });
  });
}
