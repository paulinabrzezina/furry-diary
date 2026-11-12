import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../../core/providers/auth_provider.dart';
import '../../../core/services/notification_service.dart';
import '../../pets/data/pet_repository.dart';
import '../../pets/domain/pet_model.dart';
import '../domain/assignment.dart';
import '../domain/event_model.dart';
import 'event_repository.dart';

/// A local reminder that should be scheduled on this device.
@immutable
class ReminderSpec {
  const ReminderSpec({
    required this.id,
    required this.eventId,
    required this.title,
    required this.body,
    required this.at,
    this.occurrence,
  });

  final int id;
  final String eventId;
  final String title;
  final String body;
  final DateTime at;

  /// The series occurrence this reminder is for (null for regular events) –
  /// the tap opens that occurrence, not the bare template.
  final DateTime? occurrence;

  /// Route opened by tapping the notification.
  String get route => occurrence == null
      ? '/events/$eventId'
      : '/events/$eventId?at=${Uri.encodeQueryComponent(occurrence!.toIso8601String())}';

  @override
  bool operator ==(Object other) =>
      other is ReminderSpec &&
      other.id == id &&
      other.eventId == eventId &&
      other.title == title &&
      other.body == body &&
      other.at == at &&
      other.occurrence == occurrence;

  @override
  int get hashCode => Object.hash(id, eventId, title, body, at, occurrence);
}

/// Notification ID for an event/template – the same formula the repository
/// uses, so a reminder scheduled there is replaced (not duplicated) here.
int reminderIdFor(String eventId) => eventId.hashCode & 0x7FFFFFFF;

/// How far ahead the occurrences of a series get their reminders.
const seriesReminderHorizon = Duration(days: 7);

/// At most this many reminders per series.
const seriesRemindersAhead = 7;

/// Computes the reminders this device should have scheduled, from the events
/// visible to the user (own AND co-owned pets).
///
/// - regular events: not done, with a reminder whose moment is still ahead,
/// - fixed-series templates: the occurrences of the next week whose reminder
///   is still ahead (skipping exceptions and completed dates).
///
/// Events assigned to another co-owner are skipped – only the person
/// responsible ([PetEvent.assigneeId]) is reminded.
///
/// Only the [limit] nearest reminders are returned (iOS caps pending
/// notifications at 64); later ones get scheduled by a future sync.
List<ReminderSpec> computeReminders({
  required String uid,
  required List<PetEvent> events,
  required List<PetEvent> templates,
  required List<Pet> pets,
  required DateTime now,
  int limit = 50,
}) {
  final petNames = {for (final p in pets) p.id: p.name};
  final mine = assignedTo(uid, pets);
  final timeFormat = DateFormat.Hm();

  ReminderSpec spec(PetEvent e, DateTime occurrence, DateTime at,
      {bool series = false}) {
    final time = timeFormat.format(occurrence);
    final petName = e.petId != null ? petNames[e.petId] : null;
    return ReminderSpec(
      id: reminderIdFor(e.id),
      eventId: e.id,
      title: e.title,
      body: petName != null ? '$petName · $time' : time,
      at: at,
      occurrence: series ? occurrence : null,
    );
  }

  final result = <ReminderSpec>[];

  for (final e in events) {
    if (e.isTemplate || e.isDone || e.reminderMinutes == null || !mine(e)) {
      continue;
    }
    final at = e.dateTime.subtract(Duration(minutes: e.reminderMinutes!));
    if (at.isAfter(now)) result.add(spec(e, e.dateTime, at));
  }

  for (final t in templates) {
    final rec = t.recurrence;
    if (rec == null || t.reminderMinutes == null || !mine(t)) continue;
    final lead = Duration(minutes: t.reminderMinutes!);
    final skip = [...t.recurrenceExceptions, ...t.recurrenceCompletions];
    // The occurrences whose reminder moment (occurrence - lead) is after now,
    // up to a week ahead: with only the next one, a dismissed reminder of an
    // "every 8 h" (or daily) series was the last one until the app was
    // opened again. The first keeps the template's id (the repository
    // schedules and cancels that one); the others get one per occurrence.
    final horizon = now.add(lead).add(seriesReminderHorizon);
    var from = now.add(lead).add(const Duration(microseconds: 1));
    for (var i = 0; i < seriesRemindersAhead; i++) {
      final next = rec.nextOccurrenceFrom(
          templateDateTime: t.dateTime, from: from, exceptions: skip);
      if (next == null || (i > 0 && next.isAfter(horizon))) break;
      final s = spec(t, next, next.subtract(lead), series: true);
      result.add(i == 0
          ? s
          : ReminderSpec(
              id: reminderIdFor('${t.id}@${rec.occurrenceKey(next)}'),
              eventId: s.eventId,
              title: s.title,
              body: s.body,
              at: s.at,
              occurrence: s.occurrence,
            ));
      from = next.add(const Duration(microseconds: 1));
    }
  }

  result.sort((a, b) => a.at.compareTo(b.at));
  return result.take(limit).toList();
}

/// Whether a notification opening [route] (`/events/<id>` or
/// `/events/<id>?at=<occurrence>`, see [ReminderSpec.route]) is about
/// something already done – a done event, or a completed (or removed)
/// occurrence of a series. Such a notification must not stay in the tray.
/// Unknown events count as not done (they may just be outside the loaded
/// window).
bool isDoneEventRoute(
  String route, {
  required List<PetEvent> events,
  required List<PetEvent> templates,
}) {
  final uri = Uri.tryParse(route);
  if (uri == null ||
      uri.pathSegments.length != 2 ||
      uri.pathSegments.first != 'events') {
    return false;
  }
  final id = uri.pathSegments[1];
  final atParam = uri.queryParameters['at'];
  final at = atParam != null ? DateTime.tryParse(atParam) : null;

  for (final t in templates) {
    if (t.id != id) continue;
    final rec = t.recurrence;
    if (rec == null || at == null) return false;
    return rec.keyListContains(t.recurrenceCompletions, at) ||
        rec.keyListContains(t.recurrenceExceptions, at);
  }
  for (final e in events) {
    if (e.id == id) return e.isDone;
  }
  return false;
}

/// Keeps the device's scheduled reminders in line with Firestore.
///
/// Reminders used to be scheduled only by the device that created/edited an
/// event, so co-owners, a second phone or a reinstalled app never got them,
/// and deleting a series or completing it on another device left stale ones.
/// This reconciles on every data change instead: schedules what is missing
/// or changed, cancels what is no longer wanted.
class ReminderSync {
  ReminderSync(this._notifications);

  final NotificationService _notifications;

  /// What this instance has scheduled (id → spec). Empty after app start, so
  /// the first sync (re)schedules everything – fixes reminders lost to a
  /// reinstall, an OS update or an app-data wipe.
  final Map<int, ReminderSpec> _scheduled = {};

  List<ReminderSpec>? _queued;
  bool Function(String route)? _queuedIsDone;
  bool _clearQueued = false;
  bool _running = false;

  /// Requests a sync to [desired]. Calls are serialized; while one runs only
  /// the latest request is kept.
  ///
  /// [isDone] tells, by its route, whether a notification already in the
  /// tray is about something done (see [isDoneEventRoute]) – such a reminder
  /// (fired before the event was ticked off) is removed.
  Future<void> apply(
    List<ReminderSpec> desired, {
    bool Function(String route)? isDone,
  }) {
    _queued = desired;
    _queuedIsDone = isDone;
    _clearQueued = false;
    return _drain();
  }

  /// Cancels every reminder – after sign-out, so the next user of the device
  /// doesn't get the previous account's reminders.
  Future<void> clear() {
    _queued = null;
    _clearQueued = true;
    return _drain();
  }

  Future<void> _drain() async {
    if (_running) return;
    _running = true;
    try {
      while (_queued != null || _clearQueued) {
        if (_clearQueued) {
          _clearQueued = false;
          _scheduled.clear();
          await _notifications.cancelAll();
          continue;
        }
        final desired = _queued!;
        final isDone = _queuedIsDone;
        _queued = null;
        _queuedIsDone = null;
        await _reconcile(desired, isDone);
      }
    } catch (e, st) {
      debugPrint('ReminderSync failed: $e\n$st');
    } finally {
      _running = false;
    }
  }

  Future<void> _reconcile(
      List<ReminderSpec> desired, bool Function(String route)? isDone) async {
    final wanted = {for (final r in desired) r.id: r};

    // Reminders already shown for something done since. Before reading the
    // pending ones: cancelling by id also cancels a pending reminder sharing
    // it (a series template's next occurrence), which must then be
    // rescheduled below.
    if (isDone != null) {
      final active = await _notifications.activeNotifications();
      for (final MapEntry(key: id, value: route) in active.entries) {
        if (route != null && isDone(route)) {
          await _notifications.cancelNotification(id);
          _scheduled.remove(id);
        }
      }
    }

    // Pending reminders on the device include ones scheduled directly by the
    // repository; anything not wanted any more is cancelled.
    final pending = await _notifications.pendingIds();
    for (final id in {...pending, ..._scheduled.keys}) {
      if (!wanted.containsKey(id)) {
        await _notifications.cancelNotification(id);
        _scheduled.remove(id);
      }
    }

    final now = DateTime.now();
    for (final r in desired) {
      if (_scheduled[r.id] == r && pending.contains(r.id)) continue;
      // `at` was computed when the request was made; it may have passed
      // since (the plugin throws for past dates).
      if (!r.at.isAfter(now)) continue;
      // One failure must not abort the rest of the batch.
      try {
        await _notifications.scheduleEventReminder(
          id: r.id,
          title: r.title,
          body: r.body,
          scheduledAt: r.at,
          payload: r.route,
          promptForPermission: false,
        );
        _scheduled[r.id] = r;
      } catch (e) {
        debugPrint('ReminderSync: scheduling ${r.id} failed: $e');
      }
    }
  }
}

final reminderSyncServiceProvider = Provider<ReminderSync>(
  (ref) => ReminderSync(ref.watch(notificationServiceProvider)),
);

/// Drives [ReminderSync] from the event streams. Keep it alive by listening to
/// it once at the app root.
final reminderSyncProvider = Provider<void>((ref) {
  final sync = ref.watch(reminderSyncServiceProvider);
  final auth = ref.watch(authUserProvider);
  if (auth.isLoading) return;
  final uid = auth.valueOrNull?.uid;
  if (uid == null) {
    sync.clear();
    return;
  }

  final templates = ref.watch(eventTemplatesStreamProvider);
  final events = ref.watch(recentVisibleEventsProvider);
  final pets = ref.watch(petsStreamProvider);
  // Wait for fresh, successful data. Syncing against an empty "still loading"
  // list would cancel every reminder; and after an account switch the
  // providers are loading/erroring while still carrying the PREVIOUS user's
  // data (hasValue == true), which must not be scheduled for the new user.
  // The pets decide who is reminded (an assignee who left counts as
  // everyone) – without them such an event would be nobody's.
  bool ready(AsyncValue<Object?> v) => v.hasValue && !v.isLoading && !v.hasError;
  if (!ready(templates) || !ready(events) || !ready(pets)) return;

  sync.apply(
    computeReminders(
      uid: uid,
      events: events.value!,
      templates: templates.value!,
      pets: pets.value!,
      now: DateTime.now(),
    ),
    isDone: (route) => isDoneEventRoute(
      route,
      events: events.value!,
      templates: templates.value!,
    ),
  );
});
