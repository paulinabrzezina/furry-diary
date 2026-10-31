import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:furry_diary/features/calendar_sync/data/calendar_gateway.dart';
import 'package:furry_diary/features/calendar_sync/data/calendar_sync.dart';
import 'package:furry_diary/features/events/domain/event_model.dart';
import 'package:furry_diary/features/events/domain/event_type.dart';
import 'package:furry_diary/features/events/domain/recurrence_config.dart';
import 'package:furry_diary/features/pets/domain/pet_model.dart';
import 'package:furry_diary/features/pets/domain/pet_species.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// One device calendar. Two co-owners' phones sharing a Google calendar each
/// have their own local copy of it – [syncWith] plays Google's part.
class FakeCalendar implements CalendarGateway {
  final store = <String, DeviceCalendarEvent>{};
  var _nextId = 0;
  var saves = 0;
  var deletes = 0;

  /// Events from other apps or added by hand – never touched by the sync.
  void addForeign(String title, DateTime start) => _put(DeviceCalendarEvent(
        title: title,
        description: 'Lunch with Ola',
        start: start,
        end: start.add(const Duration(hours: 1)),
      ));

  String _put(DeviceCalendarEvent e) {
    final id = e.id ?? 'ev${_nextId++}';
    store[id] = DeviceCalendarEvent(
        id: id,
        title: e.title,
        description: e.description,
        start: e.start,
        end: e.end);
    return id;
  }

  /// Google Calendar sync between two phones: afterwards both have the union
  /// of their events (under their own local ids).
  void syncWith(FakeCalendar other) {
    String sig(DeviceCalendarEvent e) => '${e.description}|${e.start}';
    final mine = store.values.map(sig).toSet();
    final theirs = other.store.values.map(sig).toSet();
    for (final e in other.store.values.toList()) {
      if (!mine.contains(sig(e))) _put(_copy(e));
    }
    for (final e in store.values.toList()) {
      if (!theirs.contains(sig(e))) other._put(_copy(e));
    }
  }

  static DeviceCalendarEvent _copy(DeviceCalendarEvent e) =>
      DeviceCalendarEvent(
          title: e.title,
          description: e.description,
          start: e.start,
          end: e.end);

  List<DeviceCalendarEvent> get synced => store.values
      .where((e) => CalendarMarker.parse(e.description) != null)
      .toList();

  List<CalendarMarker> get markers => [
        for (final e in store.values)
          if (CalendarMarker.parse(e.description) case final m?) m
      ];

  @override
  Future<bool> hasPermission() async => true;
  @override
  Future<bool> requestPermission() async => true;
  @override
  Future<List<DeviceCalendar>> writableCalendars() async =>
      const [DeviceCalendar(id: 'cal', name: 'Family')];

  @override
  Future<List<DeviceCalendarEvent>> events(
          String calendarId, DateTime from, DateTime to) async =>
      store.values
          .where((e) => e.end.isAfter(from) && e.start.isBefore(to))
          .toList();

  @override
  Future<void> save(String calendarId, DeviceCalendarEvent event) async {
    saves++;
    _put(event);
  }

  @override
  Future<void> delete(String calendarId, String eventId) async {
    deletes++;
    store.remove(eventId);
  }
}

/// A calendar whose saves wait for [release] – a sync caught half-way.
class SlowCalendar extends FakeCalendar {
  final firstSaveStarted = Completer<void>();
  final release = Completer<void>();

  @override
  Future<void> save(String calendarId, DeviceCalendarEvent event) async {
    if (!firstSaveStarted.isCompleted) firstSaveStarted.complete();
    await release.future;
    return super.save(calendarId, event);
  }
}

void main() {
  final now = DateTime(2026, 11, 2, 9);
  const ala = 'uid-ala';
  const bob = 'uid-bob';

  const burek = Pet(
    id: 'pet-1',
    userId: ala,
    name: 'Burek',
    species: PetSpecies.dog,
    ownerIds: [ala, bob],
  );

  PetEvent event(
    String id, {
    String userId = ala,
    String title = 'Vaccination',
    DateTime? at,
    String? product,
    String? notes,
    String? petId = 'pet-1',
    String? assigneeId,
  }) =>
      PetEvent(
        id: id,
        userId: userId,
        petId: petId,
        title: title,
        type: EventType.vaccination,
        dateTime: at ?? DateTime(2026, 11, 10, 17),
        product: product,
        notes: notes,
        assigneeId: assigneeId,
      );

  List<CalendarEntry> entries(List<PetEvent> events,
          {List<PetEvent> templates = const [], String uid = ala}) =>
      computeCalendarEntries(
        uid: uid,
        events: events,
        templates: templates,
        pets: [burek],
        now: now,
        productLabel: 'Product',
      );

  var tags = 0;
  String nextTag() => (tags++).toRadixString(16).padLeft(8, '0');

  Future<void> sync(FakeCalendar calendar, String uid, List<CalendarEntry> e) =>
      reconcileCalendar(
        gateway: calendar,
        calendarId: 'cal',
        owner: calendarOwnerFor(uid),
        entries: e,
        now: now,
        newTag: nextTag,
      );

  // ── computeCalendarEntries ─────────────────────────────────────────────────

  group('computeCalendarEntries', () {
    test('an assigned event goes only to the assignee\'s calendar', () {
      const daily = RecurrenceConfig(
          type: RecurrenceType.fixed, interval: 1, unit: RecurrenceUnit.days);
      final events = [
        event('all'),
        event('bobs', assigneeId: bob),
      ];
      final templates = [
        event('series', at: DateTime(2026, 11, 2, 18), assigneeId: bob)
            .copyWith(isTemplate: true, recurrence: daily),
      ];
      Set<String> keysFor(String uid) => entries(events,
              templates: templates, uid: uid)
          .map((e) => e.key.split('@').first)
          .toSet();
      expect(keysFor(ala), {'all'});
      expect(keysFor(bob), {'all', 'bobs', 'series'});
    });

    test('builds title and notes, and includes a co-owner\'s event', () {
      final result = entries([
        event('e1',
            userId: bob, product: 'Nobivac', notes: 'Bring the booklet'),
      ]);

      expect(result, hasLength(1));
      expect(result.single.key, 'e1');
      expect(result.single.title, '🐾 Burek – Vaccination');
      expect(result.single.notes, 'Product: Nobivac\nBring the booklet');
      expect(result.single.start, DateTime(2026, 11, 10, 17));
      expect(result.single.end, DateTime(2026, 11, 10, 17, 30));
    });

    test('a personal event (no pet) has no pet name', () {
      expect(
          entries([event('e1', petId: null)]).single.title, '🐾 Vaccination');
    });

    test('skips past events and events beyond the horizon', () {
      final result = entries([
        event('past', at: DateTime(2026, 11, 1, 17)),
        event('today', at: DateTime(2026, 11, 2, 8)),
        event('far', at: now.add(const Duration(days: 400))),
      ]);
      expect(result.map((e) => e.key), ['today']);
    });

    test('series: occurrences in the window, without skipped ones', () {
      final template = PetEvent(
        id: 't1',
        userId: ala,
        petId: 'pet-1',
        title: 'Pill',
        type: EventType.medication,
        dateTime: DateTime(2026, 10, 1, 8),
        isTemplate: true,
        recurrence: const RecurrenceConfig(
            type: RecurrenceType.fixed,
            interval: 1,
            unit: RecurrenceUnit.weeks),
        recurrenceExceptions: const ['2026-11-12'],
      );

      final keys = entries(const [], templates: [template]).map((e) => e.key);

      expect(keys.first, 't1@2026-11-05');
      expect(keys, isNot(contains('t1@2026-11-12')));
      expect(keys, contains('t1@2026-11-19'));
      // 60-day window: weekly → at most 9 occurrences.
      expect(keys.length, lessThanOrEqualTo(9));
    });

    test('a daily series is capped', () {
      final template = PetEvent(
        id: 't1',
        userId: ala,
        title: 'Pill',
        type: EventType.medication,
        dateTime: DateTime(2026, 10, 1, 8),
        isTemplate: true,
        recurrence: const RecurrenceConfig(
            type: RecurrenceType.fixed, interval: 1, unit: RecurrenceUnit.days),
      );
      expect(entries(const [], templates: [template]),
          hasLength(calendarSeriesLimit));
    });
  });

  // ── reconcileCalendar ──────────────────────────────────────────────────────

  group('reconcileCalendar', () {
    test('adds events with a marker, and a second sync changes nothing',
        () async {
      final cal = FakeCalendar();
      final wanted = entries([event('e1'), event('e2', title: 'Vet')]);

      await sync(cal, ala, wanted);
      expect(cal.synced, hasLength(2));
      expect(cal.markers.map((m) => m.key), unorderedEquals(['e1', 'e2']));
      expect(cal.markers.map((m) => m.owner).toSet(), {calendarOwnerFor(ala)});

      cal.saves = 0;
      await sync(cal, ala, wanted); // e.g. after an app reinstall
      expect(cal.saves, 0);
      expect(cal.synced, hasLength(2));
    });

    test('updates a changed event and removes a deleted one', () async {
      final cal = FakeCalendar();
      await sync(cal, ala, entries([event('e1'), event('e2')]));

      await sync(
          cal,
          ala,
          entries([
            event('e1', title: 'Rabies shot', at: DateTime(2026, 11, 11, 10)),
          ]));

      final only = cal.synced.single;
      expect(only.title, '🐾 Burek – Rabies shot');
      expect(only.start, DateTime(2026, 11, 11, 10));
    });

    test('leaves other events and past events alone', () async {
      final cal = FakeCalendar()
        ..addForeign('Lunch', DateTime(2026, 11, 10, 12));
      await sync(cal, ala, entries([event('e1')]));
      // An event that has already happened, added by an earlier sync.
      final past = DateTime(2026, 10, 20, 9);
      await cal.save(
        'cal',
        DeviceCalendarEvent(
          title: 'old',
          description: const CalendarMarker(
                  key: 'old', owner: 'aaaaaaaa', tag: '00000000')
              .describe(''),
          start: past,
          end: past.add(calendarEventDuration),
        ),
      );

      await sync(cal, ala, const []);

      expect(cal.store.values.map((e) => e.title),
          unorderedEquals(['Lunch', 'old']));
    });

    test('turning off removes only this user\'s events', () async {
      final shared = FakeCalendar();
      await sync(shared, ala, entries([event('e1')]));
      await sync(shared, bob, entries([event('e2', userId: bob)]));

      await sync(shared, bob, const []); // Bob turns the sync off

      expect(shared.markers.map((m) => m.key), ['e1']);
    });
  });

  // ── co-owners ──────────────────────────────────────────────────────────────

  group('co-owners', () {
    test('each co-owner gets the event in their own calendar', () async {
      final alaCalendar = FakeCalendar();
      final bobCalendar = FakeCalendar();
      // Ala added the event; both see it in the app (shared pet).
      final visible = entries([event('e1', userId: ala)]);

      await sync(alaCalendar, ala, visible);
      await sync(bobCalendar, bob, visible);

      expect(alaCalendar.synced.single.title, '🐾 Burek – Vaccination');
      expect(bobCalendar.synced.single.title, '🐾 Burek – Vaccination');
    });

    test('a shared calendar gets the event once (the other copy is seen)',
        () async {
      final alaPhone = FakeCalendar();
      final bobPhone = FakeCalendar();
      final visible = entries([event('e1')]);

      await sync(alaPhone, ala, visible);
      alaPhone.syncWith(bobPhone); // Google delivers Ala's copy to Bob
      await sync(bobPhone, bob, visible);

      expect(bobPhone.synced, hasLength(1));
      expect(bobPhone.saves, 0);
    });

    test('a shared calendar settles on one copy when both add it at once',
        () async {
      // The shared Google calendar, as both phones see it once synced.
      final shared = FakeCalendar();
      final visible = entries([event('e1'), event('e2', userId: bob)]);

      // Both phones add the events before Google has delivered the other's
      // copies: Bob decides against a calendar without Ala's events.
      await sync(shared, ala, visible);
      final bobBeforeSync = FakeCalendar();
      await sync(bobBeforeSync, bob, visible);
      bobBeforeSync.syncWith(shared); // Google delivers Bob's copies
      expect(shared.synced, hasLength(4)); // the duplicates

      // Next sync on each phone: each removes its own losing copies.
      await sync(shared, ala, visible);
      await sync(shared, bob, visible);

      expect(shared.markers.map((m) => m.key), unorderedEquals(['e1', 'e2']));

      // Stable: further syncs neither delete the survivors nor add copies –
      // whichever phone runs first.
      shared.saves = shared.deletes = 0;
      await sync(shared, bob, visible);
      await sync(shared, ala, visible);
      expect([shared.saves, shared.deletes], [0, 0]);
      expect(shared.synced, hasLength(2));
    });

    test('the same copy survives whichever phone syncs first', () async {
      Future<String> survivor({required bool bobFirst}) async {
        final shared = FakeCalendar();
        final visible = entries([event('e1')]);
        await sync(shared, ala, visible);
        final bobBeforeSync = FakeCalendar();
        await sync(bobBeforeSync, bob, visible);
        bobBeforeSync.syncWith(shared);

        for (final uid in bobFirst ? [bob, ala] : [ala, bob]) {
          await sync(shared, uid, visible);
        }
        expect(shared.synced, hasLength(1));
        return shared.markers.single.owner;
      }

      final expected = [calendarOwnerFor(ala), calendarOwnerFor(bob)]..sort();
      expect(await survivor(bobFirst: true), expected.first);
      expect(await survivor(bobFirst: false), expected.first);
    });

    test('reassigning keeps the event in a shared calendar, either order',
        () async {
      for (final bobFirst in [true, false]) {
        final shared = FakeCalendar();
        // For everyone: Ala's phone adds it, Bob's sees her copy and adds none.
        final forAll = [event('e1')];
        await sync(shared, ala, entries(forAll));
        await sync(shared, bob, entries(forAll, uid: bob));
        expect(shared.markers.single.owner, calendarOwnerFor(ala));

        // Ala assigns it to Bob: her phone no longer wants it, his must not
        // defer to her copy that is about to go.
        final toBob = [event('e1', assigneeId: bob)];
        for (final uid in bobFirst ? [bob, ala] : [ala, bob]) {
          await sync(shared, uid, entries(toBob, uid: uid));
        }
        expect(shared.markers.single.owner, calendarOwnerFor(bob),
            reason: 'bobFirst: $bobFirst');

        // Stable.
        shared.saves = shared.deletes = 0;
        await sync(shared, ala, entries(toBob));
        await sync(shared, bob, entries(toBob, uid: bob));
        expect([shared.saves, shared.deletes], [0, 0]);
      }
    });

    test('an event assigned to me replaces a co-owner\'s copy that nobody '
        'cleans up', () async {
      final shared = FakeCalendar();
      final forAll = [event('e1')];
      await sync(shared, ala, entries(forAll));
      expect(shared.markers.single.owner, calendarOwnerFor(ala));

      // Assigned to Bob, but Ala's phone never syncs again (app removed):
      // Bob's must not leave her copy next to his for good.
      final toBob = [event('e1', assigneeId: bob)];
      await sync(shared, bob, entries(toBob, uid: bob));
      expect(shared.markers.single.owner, calendarOwnerFor(bob));

      // Stable.
      shared.saves = shared.deletes = 0;
      await sync(shared, bob, entries(toBob, uid: bob));
      expect([shared.saves, shared.deletes], [0, 0]);
    });

    test('the copy kept in a shared calendar is updated by its writer',
        () async {
      final alaPhone = FakeCalendar();
      final bobPhone = FakeCalendar();
      await sync(alaPhone, ala, entries([event('e1')]));
      alaPhone.syncWith(bobPhone);

      // Bob edits the event in the app; both phones see the new time.
      final edited = entries([event('e1', at: DateTime(2026, 11, 12, 18))]);
      await sync(bobPhone, bob, edited); // not Bob's copy – left to Ala
      expect(bobPhone.saves, 0);
      await sync(alaPhone, ala, edited);

      expect(alaPhone.synced.single.start, DateTime(2026, 11, 12, 18));
    });

    test('one user\'s two phones on the same calendar share one copy',
        () async {
      final phone1 = FakeCalendar();
      final phone2 = FakeCalendar();
      await sync(phone1, ala, entries([event('e1')]));
      phone1.syncWith(phone2);

      // The second phone adopts the copy and keeps it up to date.
      final edited = entries([event('e1', title: 'Booster')]);
      await sync(phone2, ala, edited);

      expect(phone2.synced.single.title, '🐾 Burek – Booster');
      expect(phone2.synced, hasLength(1));
    });
  });

  // ── driver ─────────────────────────────────────────────────────────────────

  group('CalendarSync', () {
    const settings = CalendarSyncSettings(
        calendarId: 'cal', calendarName: 'Family', uid: ala);
    // CalendarSync works from the real clock, so these entries do too.
    final soon = DateTime.now().add(const Duration(days: 3));
    List<CalendarEntry> entries(List<PetEvent> events) =>
        computeCalendarEntries(
          uid: ala,
          events: events,
          templates: const [],
          pets: [burek],
          now: DateTime.now(),
          productLabel: 'Product',
        );

    test('turning off while a sync is running leaves no events behind',
        () async {
      final cal = SlowCalendar();
      final sync = CalendarSync(cal);
      final running = sync.apply(settings,
          entries([event('e1', at: soon), event('e2', at: soon)]));
      await cal.firstSaveStarted.future; // the sync is half-way through

      final removed = sync.remove(settings);
      cal.release.complete();
      await Future.wait([running, removed]);

      expect(cal.saves, 2); // the running sync did add them…
      expect(cal.synced, isEmpty); // …and the cleanup ran after it
    });

    test('a sync still waiting for the calendar is dropped by turning off',
        () async {
      final cal = SlowCalendar();
      final sync = CalendarSync(cal);
      final first = sync.apply(settings, entries([event('e1', at: soon)]));
      await cal.firstSaveStarted.future;
      // Queued behind the running one, then sync is turned off.
      final second = sync.apply(
          settings, entries([event('e1', at: soon), event('e2', at: soon)]));
      final removed = sync.remove(settings);
      cal.release.complete();
      await Future.wait([first, second, removed]);

      expect(cal.saves, 1); // e2 was never added
      expect(cal.synced, isEmpty);
    });
  });

  test('CalendarMarker survives notes and parses back', () {
    const marker = CalendarMarker(
        key: 't1@2026-11-05T08:00', owner: '0a1b2c3d', tag: 'ffff0000');
    final parsed = CalendarMarker.parse(marker.describe('Product: X\nnote'))!;
    expect(parsed.key, marker.key);
    expect(parsed.owner, marker.owner);
    expect(parsed.tag, marker.tag);
    expect(CalendarMarker.parse('Lunch with Ola'), isNull);
    expect(calendarOwnerFor(ala), isNot(calendarOwnerFor(bob)));
    expect(calendarOwnerFor(ala), hasLength(8));
  });

  group('one-time offer', () {
    const calendar = DeviceCalendar(id: 'cal-1', name: 'Ala');

    ProviderContainer container() {
      final c = ProviderContainer(overrides: [
        calendarGatewayProvider.overrideWithValue(FakeCalendar()),
      ]);
      addTearDown(c.dispose);
      return c;
    }

    setUp(() => SharedPreferences.setMockInitialValues({}));

    test('is offered on a fresh device, then never again', () async {
      final c = container();
      final settings = c.read(calendarSyncSettingsProvider.notifier);
      expect(await shouldOfferCalendarSync(await settings.future), isTrue);
      await markCalendarSyncOffered();
      expect(await shouldOfferCalendarSync(await settings.future), isFalse);
    });

    test('is not offered while sync is on', () async {
      final c = container();
      final settings = c.read(calendarSyncSettingsProvider.notifier);
      await settings.enable(calendar, ala);
      expect(await shouldOfferCalendarSync(await settings.future), isFalse);
    });

    test('does not come back after sync is turned off in Settings', () async {
      // Turned on in Settings before the offer was ever shown, then off.
      final c = container();
      final settings = c.read(calendarSyncSettingsProvider.notifier);
      await settings.enable(calendar, ala);
      await settings.disable();
      expect(await settings.future, isNull);
      expect(await shouldOfferCalendarSync(null), isFalse);
    });
  });
}
