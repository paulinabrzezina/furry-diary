import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../core/providers/auth_provider.dart';
import '../../../core/providers/locale_provider.dart';
import '../../../core/services/error_reporter.dart';
import '../../../l10n/app_localizations.dart';
import '../../events/data/event_repository.dart';
import '../../events/domain/assignment.dart';
import '../../events/domain/event_model.dart';
import '../../pets/data/pet_repository.dart';
import '../../pets/domain/pet_model.dart';
import 'calendar_gateway.dart';

/// How long a calendar event lasts – events in the app have a start only.
const calendarEventDuration = Duration(minutes: 30);

/// How far ahead regular events are added.
const calendarHorizon = Duration(days: 366);

/// How far ahead occurrences of a series are added (and at most how many per
/// series) – they are generated, so a daily series would flood the calendar.
/// The window moves forward with every sync.
const calendarSeriesHorizon = Duration(days: 60);
const calendarSeriesLimit = 30;

/// One event the user's calendar should contain.
@immutable
class CalendarEntry {
  const CalendarEntry({
    required this.key,
    required this.title,
    required this.notes,
    required this.start,
    this.exclusive = false,
  });

  /// Identifies the event across devices: the event id, plus the occurrence
  /// key for a series occurrence (`<templateId>@<occurrenceKey>`).
  final String key;
  final String title;

  /// The description without the [CalendarMarker] line.
  final String notes;
  final DateTime start;

  /// Assigned to this user alone – no other owner wants the entry, so in a
  /// shared calendar another owner's copy is removed instead of standing in
  /// for ours.
  final bool exclusive;

  DateTime get end => start.add(calendarEventDuration);

  @override
  bool operator ==(Object other) =>
      other is CalendarEntry &&
      other.key == key &&
      other.title == title &&
      other.notes == notes &&
      other.start == start &&
      other.exclusive == exclusive;

  @override
  int get hashCode => Object.hash(key, title, notes, start, exclusive);
}

/// The last line of a calendar event's description, tying it to an app event
/// and to whoever wrote it:
/// `FurryDiary #fd <key> <owner> <tag>`.
///
/// It lives in the description because that is what Google Calendar syncs –
/// every device that sees the calendar (also a co-owner's phone sharing it)
/// can recognise the event. [owner] is derived from the uid (the same on all
/// of the user's devices), [tag] is random per written copy. When two copies
/// of one key end up in the same calendar (two co-owners sync into a shared
/// calendar, or one user's two phones), every device keeps the copy that
/// sorts first by `owner tag` – the same choice everywhere – and deletes its
/// own other copies, so the calendar settles on exactly one.
@immutable
class CalendarMarker implements Comparable<CalendarMarker> {
  const CalendarMarker({
    required this.key,
    required this.owner,
    required this.tag,
  });

  final String key;
  final String owner;
  final String tag;

  // A line of its own, not necessarily the last one: a note the user types
  // below it in Google Calendar must not turn our copy into a stranger's
  // event (and make the next sync add a duplicate).
  static final _pattern = RegExp(
      r'^FurryDiary #fd (\S+) ([0-9a-f]{8}) ([0-9a-f]{8})[ \t\r]*$',
      multiLine: true);

  String get line => 'FurryDiary #fd $key $owner $tag';

  static CalendarMarker? parse(String description) {
    // The last one: notes may quote a marker, ours is appended after them.
    final m = _pattern.allMatches(description).lastOrNull;
    if (m == null) return null;
    return CalendarMarker(key: m.group(1)!, owner: m.group(2)!, tag: m.group(3)!);
  }

  /// [notes] followed by the marker line.
  String describe(String notes) => notes.isEmpty ? line : '$notes\n\n$line';

  @override
  int compareTo(CalendarMarker other) {
    final byOwner = owner.compareTo(other.owner);
    return byOwner != 0 ? byOwner : tag.compareTo(other.tag);
  }
}

/// The [CalendarMarker.owner] of [uid]: 8 hex digits (FNV-1a), so the uid
/// itself doesn't end up in calendars shared with other people.
String calendarOwnerFor(String uid) {
  var hash = 0x811c9dc5;
  for (final unit in uid.codeUnits) {
    hash = ((hash ^ unit) * 0x01000193) & 0xFFFFFFFF;
  }
  return hash.toRadixString(16).padLeft(8, '0');
}

String _randomTag() =>
    Random.secure().nextInt(1 << 32).toRadixString(16).padLeft(8, '0');

/// Start of the sync window: past events are left alone in the calendar.
DateTime calendarWindowStart(DateTime now) =>
    DateTime(now.year, now.month, now.day);

/// The entries the user's calendar should contain, from the events visible
/// to them – own AND co-owned pets, so every co-owner's calendar gets them:
///
/// - regular events from today up to [calendarHorizon] (done ones too –
///   they still happened then),
/// - occurrences of series templates up to [calendarSeriesHorizon], without
///   skipped ones.
///
/// Events assigned to another co-owner ([PetEvent.assigneeId]) go only to
/// that person's calendar.
List<CalendarEntry> computeCalendarEntries({
  required String uid,
  required List<PetEvent> events,
  required List<PetEvent> templates,
  required List<Pet> pets,
  required DateTime now,
  required String productLabel,
}) {
  final petNames = {for (final p in pets) p.id: p.name};
  final petsById = {for (final p in pets) p.id: p};
  final mine = assignedTo(uid, pets);
  bool onlyMine(PetEvent e) {
    final pet = petsById[e.petId];
    return pet != null && effectiveAssignee(pet, e.assigneeId) == uid;
  }
  final from = calendarWindowStart(now);
  final to = from.add(calendarHorizon);

  CalendarEntry entry(PetEvent e, String key, DateTime start) {
    final petName = e.petId != null ? petNames[e.petId] : null;
    final notes = [
      if (e.product != null && e.product!.isNotEmpty)
        '$productLabel: ${e.product}',
      if (e.notes != null && e.notes!.isNotEmpty) e.notes!,
    ].join('\n');
    return CalendarEntry(
      key: key,
      title: petName != null ? '🐾 $petName – ${e.title}' : '🐾 ${e.title}',
      notes: notes,
      start: start,
      exclusive: onlyMine(e),
    );
  }

  final result = <CalendarEntry>[
    for (final e in events)
      if (!e.isTemplate &&
          mine(e) &&
          !e.dateTime.isBefore(from) &&
          !e.dateTime.isAfter(to))
        entry(e, e.id, e.dateTime),
  ];

  for (final t in templates) {
    final rec = t.recurrence;
    if (rec == null || !mine(t)) continue;
    final dates = rec.generateOccurrencesForRange(
      templateDateTime: t.dateTime,
      from: from,
      to: from.add(calendarSeriesHorizon),
      exceptions: t.recurrenceExceptions,
    );
    for (final dt in dates.take(calendarSeriesLimit)) {
      result.add(entry(t, '${t.id}@${rec.occurrenceKey(dt)}', dt));
    }
  }
  return result;
}

/// Brings [calendarId] in line with [entries], for the user whose marker
/// owner is [owner]. Works from what the calendar contains (found by the
/// markers), not from local state – a reinstalled app or a second phone picks
/// up the existing events instead of adding them again.
///
/// Only events of the window ([calendarWindowStart] onwards) are touched, and
/// another user's copies only of an entry assigned to us alone
/// ([CalendarEntry.exclusive]). See [CalendarMarker] for duplicates.
Future<void> reconcileCalendar({
  required CalendarGateway gateway,
  required String calendarId,
  required String owner,
  required List<CalendarEntry> entries,
  required DateTime now,
  String Function() newTag = _randomTag,
}) async {
  final from = calendarWindowStart(now);
  final existing = await gateway.events(
      calendarId, from, from.add(calendarHorizon).add(const Duration(days: 1)));

  final copies = <String, List<(DeviceCalendarEvent, CalendarMarker)>>{};
  for (final e in existing) {
    // The query returns events overlapping the window – one late yesterday
    // ending after midnight is history, not ours to delete.
    if (e.start.isBefore(from)) continue;
    final marker = CalendarMarker.parse(e.description);
    if (marker != null) (copies[marker.key] ??= []).add((e, marker));
  }
  final wanted = {for (final e in entries) e.key: e};

  // One failure (e.g. an event deleted in the calendar app meanwhile) must
  // not stop the rest; the next sync retries.
  Future<void> attempt(String what, Future<void> Function() action) async {
    try {
      await action();
    } catch (e, st) {
      reportError(e, st, 'calendar sync: $what failed');
    }
  }

  // Keys that keep a copy – the rest of the wanted entries get created.
  final kept = <String>{};
  for (final MapEntry(key: key, value: all) in copies.entries) {
    all.sort((a, b) => a.$2.compareTo(b.$2));
    final entry = wanted[key];
    // An entry assigned to us alone: nobody else wants it, so other owners'
    // copies are removed – their devices are deleting them anyway, and one
    // whose device no longer syncs (app removed, an older version) would
    // otherwise stay as a duplicate for good. Deferring to such a copy could
    // leave the shared calendar without the event, so only ours count.
    final exclusive = entry != null && entry.exclusive;
    final list =
        exclusive ? [for (final c in all) if (c.$2.owner == owner) c] : all;
    if (exclusive) {
      for (final (event, marker) in all) {
        if (marker.owner == owner) continue;
        await attempt('delete', () => gateway.delete(calendarId, event.id!));
      }
    }
    for (final (i, (event, marker)) in list.indexed) {
      // Not wanted any more (deleted, moved, pet left), or a duplicate of
      // the copy everybody keeps – remove it if it is ours.
      if (marker.owner == owner && (entry == null || i > 0)) {
        await attempt('delete', () => gateway.delete(calendarId, event.id!));
      }
    }
    if (entry == null || list.isEmpty) continue;
    kept.add(key);
    final (winner, marker) = list.first;
    // Another user's copy is kept – their device keeps it up to date.
    if (marker.owner != owner) continue;
    final description = marker.describe(entry.notes);
    if (winner.title != entry.title ||
        winner.description != description ||
        !_sameMinute(winner.start, entry.start) ||
        !_sameMinute(winner.end, entry.end)) {
      await attempt(
        'update',
        () => gateway.save(
          calendarId,
          DeviceCalendarEvent(
            id: winner.id,
            title: entry.title,
            description: description,
            start: entry.start,
            end: entry.end,
          ),
        ),
      );
    }
  }

  for (final entry in entries) {
    if (kept.contains(entry.key)) continue;
    // Computed before midnight, reconciled after it: its copy (if any) is
    // outside the window just read, so it would be added again.
    if (entry.start.isBefore(from)) continue;
    final marker = CalendarMarker(key: entry.key, owner: owner, tag: newTag());
    await attempt(
      'create',
      () => gateway.save(
        calendarId,
        DeviceCalendarEvent(
          title: entry.title,
          description: marker.describe(entry.notes),
          start: entry.start,
          end: entry.end,
        ),
      ),
    );
  }
}

bool _sameMinute(DateTime a, DateTime b) =>
    a.difference(b).inMinutes.abs() < 1;

// ── settings ─────────────────────────────────────────────────────────────────

/// The calendar this device syncs into, chosen in Settings. Per device (each
/// phone may use a different calendar) and tied to the user who chose it.
@immutable
class CalendarSyncSettings {
  const CalendarSyncSettings({
    required this.calendarId,
    required this.calendarName,
    required this.uid,
  });

  final String calendarId;
  final String calendarName;
  final String uid;
}

/// Null = syncing is off.
final calendarSyncSettingsProvider =
    AsyncNotifierProvider<CalendarSyncSettingsNotifier, CalendarSyncSettings?>(
        CalendarSyncSettingsNotifier.new);

class CalendarSyncSettingsNotifier
    extends AsyncNotifier<CalendarSyncSettings?> {
  static const _idKey = 'calendar_sync_calendar_id';
  static const _nameKey = 'calendar_sync_calendar_name';
  static const _uidKey = 'calendar_sync_uid';

  @override
  Future<CalendarSyncSettings?> build() async {
    final prefs = await SharedPreferences.getInstance();
    final id = prefs.getString(_idKey);
    final uid = prefs.getString(_uidKey);
    if (id == null || uid == null) return null;
    return CalendarSyncSettings(
      calendarId: id,
      calendarName: prefs.getString(_nameKey) ?? '',
      uid: uid,
    );
  }

  /// Starts syncing [calendar] for [uid]. Switching calendars first removes
  /// this user's events from the previous one.
  Future<void> enable(DeviceCalendar calendar, String uid) async {
    final previous = await future;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_idKey, calendar.id);
    await prefs.setString(_nameKey, calendar.name);
    await prefs.setString(_uidKey, uid);
    // Turned on (here or in Settings) – the one-time offer is done; it must
    // not come back after the user turns sync off on purpose.
    await prefs.setBool(_offeredKey, true);
    state = AsyncData(CalendarSyncSettings(
        calendarId: calendar.id, calendarName: calendar.name, uid: uid));
    // After the switch, like disable(): while the old settings were still
    // current, any data change during the (slow) cleanup queued a sync of the
    // old calendar that ran after it and put every event back.
    if (previous != null && previous.calendarId != calendar.id) {
      await _removeEvents(previous);
    }
  }

  /// Stops syncing and removes the upcoming events this user's devices added
  /// (other users' copies in a shared calendar stay).
  Future<void> disable() async {
    final previous = await future;
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_idKey);
    await prefs.remove(_nameKey);
    await prefs.remove(_uidKey);
    state = const AsyncData(null);
    if (previous != null) await _removeEvents(previous);
  }

  /// Queued behind a sync that may still be running – otherwise that sync
  /// could add events after the cleanup, and nothing would remove them.
  Future<void> _removeEvents(CalendarSyncSettings settings) =>
      ref.read(calendarSyncServiceProvider).remove(settings);
}

/// Whether this device has already offered calendar sync after sign-in.
const _offeredKey = 'calendar_sync_offered';

/// Whether to offer calendar sync: once per device, unless it is already on.
/// Sync is meant to be on by default, but it needs the calendar permission
/// and a chosen calendar, so it can't be switched on silently – the app asks
/// once and the user can still change it in Settings.
Future<bool> shouldOfferCalendarSync(CalendarSyncSettings? settings) async {
  if (settings != null) return false;
  final prefs = await SharedPreferences.getInstance();
  return !(prefs.getBool(_offeredKey) ?? false);
}

Future<void> markCalendarSyncOffered() async {
  final prefs = await SharedPreferences.getInstance();
  await prefs.setBool(_offeredKey, true);
}

// ── driver ───────────────────────────────────────────────────────────────────

/// Runs calendar reconciliations one at a time; while one runs only the
/// latest sync request is kept (like ReminderSync). Cleanups (sync turned
/// off, calendar switched) are all kept and run before the next sync.
class CalendarSync {
  CalendarSync(this._gateway);

  final CalendarGateway _gateway;
  ({CalendarSyncSettings settings, List<CalendarEntry> entries})? _queued;
  final _cleanups = <(CalendarSyncSettings, Completer<void>)>[];
  bool _running = false;

  Future<void> apply(
      CalendarSyncSettings settings, List<CalendarEntry> entries) async {
    _queued = (settings: settings, entries: entries);
    await _drain();
  }

  /// Removes the upcoming events [settings]' user added to its calendar,
  /// after the sync in progress (if any). Completes once they are removed.
  Future<void> remove(CalendarSyncSettings settings) {
    // A sync of that calendar still waiting would add them back.
    if (_queued?.settings.calendarId == settings.calendarId) _queued = null;
    final done = Completer<void>();
    _cleanups.add((settings, done));
    _drain();
    return done.future;
  }

  Future<void> _drain() async {
    if (_running) return;
    _running = true;
    try {
      while (_cleanups.isNotEmpty || _queued != null) {
        if (_cleanups.isNotEmpty) {
          final (settings, done) = _cleanups.removeAt(0);
          await _reconcile(settings, const [], 'calendar sync: cleanup failed');
          done.complete();
          continue;
        }
        final request = _queued!;
        _queued = null;
        await _reconcile(
            request.settings, request.entries, 'calendar sync failed');
      }
    } finally {
      _running = false;
    }
  }

  Future<void> _reconcile(CalendarSyncSettings settings,
      List<CalendarEntry> entries, String reason) async {
    try {
      // Revoked in the system settings – nothing to do until granted.
      if (!await _gateway.hasPermission()) return;
      await reconcileCalendar(
        gateway: _gateway,
        calendarId: settings.calendarId,
        owner: calendarOwnerFor(settings.uid),
        entries: entries,
        now: DateTime.now(),
      );
    } catch (e, st) {
      reportError(e, st, reason);
    }
  }
}

final calendarSyncServiceProvider = Provider<CalendarSync>(
    (ref) => CalendarSync(ref.watch(calendarGatewayProvider)));

/// Drives [CalendarSync] from the event streams. Keep it alive by listening
/// to it once at the app root; invalidate it on app resume (the window moves
/// with time, not only with data changes).
final calendarSyncProvider = Provider<void>((ref) {
  final settings = ref.watch(calendarSyncSettingsProvider).valueOrNull;
  if (settings == null) return;
  final auth = ref.watch(authUserProvider);
  if (auth.isLoading) return;

  final uid = auth.valueOrNull?.uid;
  if (uid != settings.uid) {
    // Signed out, or another account on this device: the calendar belongs to
    // the user who chose it – remove their events and stop.
    Future(() => ref.read(calendarSyncSettingsProvider.notifier).disable());
    return;
  }

  final templates = ref.watch(eventTemplatesStreamProvider);
  final events = ref.watch(recentVisibleEventsProvider);
  final pets = ref.watch(petsStreamProvider);
  // Same guard as ReminderSync: syncing against a still-loading (empty) or
  // previous account's list would delete or misplace events. Pets too – the
  // titles carry the pet's name, so every event would be rewritten once
  // the pets arrive.
  bool ready(AsyncValue<Object?> v) => v.hasValue && !v.isLoading && !v.hasError;
  if (!ready(templates) || !ready(events) || !ready(pets)) return;

  final AppLocalizations l10n = lookupAppLocalizations(ref.watch(localeProvider));
  ref.read(calendarSyncServiceProvider).apply(
        settings,
        computeCalendarEntries(
          uid: uid!,
          events: events.value!,
          templates: templates.value!,
          pets: pets.value!,
          now: DateTime.now(),
          productLabel: l10n.eventFieldProduct,
        ),
      );
});
