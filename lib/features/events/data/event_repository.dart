import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:uuid/uuid.dart';

import '../../../core/constants/app_constants.dart';
import '../../../core/providers/auth_provider.dart';
import '../../../core/providers/clock_provider.dart';
import '../../../core/services/error_reporter.dart';
import '../../../core/services/notification_service.dart';
import '../../../core/utils/same_value.dart';
import '../domain/assignment.dart';
import '../domain/event_model.dart';
import '../domain/event_type.dart';
import '../domain/i_event_repository.dart';
import '../domain/recurrence_config.dart'
    show RecurrenceConfig, RecurrenceType, RecurrenceUnit;

part 'event_repository.g.dart';

@riverpod
// ignore: deprecated_member_use_from_same_package
EventRepository eventRepository(EventRepositoryRef ref) =>
    EventRepository(notificationService: ref.watch(notificationServiceProvider));

/// Full stream of series templates visible to the user – a separate query
/// (isTemplate==true), independent of the time window, because templates generate
/// virtual occurrences for any month.
/// Reacts to auth changes – resets when the session changes/is lost.
final eventTemplatesStreamProvider = StreamProvider<List<PetEvent>>((ref) {
  final user = ref.watch(authUserProvider).valueOrNull;
  if (user == null) return const Stream.empty();
  return ref.watch(eventRepositoryProvider).watchTemplates();
});

/// Series templates (fixed) – the list used to compute virtual occurrences.
final eventTemplatesProvider = Provider<List<PetEvent>>((ref) =>
    ref.watch(eventTemplatesStreamProvider).valueOrNull ?? const []);

/// Window of recent visible events (regular + templates from the last ~90 days
/// and the future) – feeds the home screen and product suggestions. The calendar
/// (per-month) and the pet screen (per-pet) have their own queries, so the full
/// history is available despite this window's limit.
/// Reacts to auth changes – resets when the session changes/is lost.
final recentVisibleEventsProvider = StreamProvider<List<PetEvent>>((ref) {
  final user = ref.watch(authUserProvider).valueOrNull;
  if (user == null) return const Stream.empty();
  return ref.watch(eventRepositoryProvider).watchRecentVisible();
});

/// Regular (non-template) events from the recent-days window.
final _regularEventsProvider = Provider<List<PetEvent>>((ref) =>
    (ref.watch(recentVisibleEventsProvider).valueOrNull ?? const [])
        .where((e) => !e.isTemplate)
        .toList());

/// Virtual upcoming events – 14-day window (home screen).
final _virtualUpcomingEventsProvider = Provider<List<PetEvent>>((ref) {
  final now = ref.watch(clockProvider);
  final horizon = now.add(const Duration(days: 14));
  return generateVirtualEvents(
    templates: ref.watch(eventTemplatesProvider),
    from: now,
    to: horizon,
  ).where((e) => !e.isDone).toList();
});

/// All overdue events for the home screen:
/// - regular (one-time + afterDone) not done in the past – all of them,
/// - from fixed series – the latest overdue occurrence per series (so the list
///   isn't flooded with every missed dose from 90 days).
final overdueEventsProvider = Provider<List<PetEvent>>((ref) {
  final now = ref.watch(clockProvider);
  final from = now.subtract(const Duration(days: 90));

  final virtual = generateVirtualEvents(
    templates: ref.watch(eventTemplatesProvider),
    from: from,
    to: now,
  ).where((e) => !e.isDone).toList();

  // One (latest) overdue occurrence per fixed series
  final Map<String, PetEvent> latestPerSeries = {};
  for (final e in virtual) {
    final key = e.templateId ?? e.id;
    final existing = latestPerSeries[key];
    if (existing == null || e.dateTime.isAfter(existing.dateTime)) {
      latestPerSeries[key] = e;
    }
  }

  final regular = ref.watch(_regularEventsProvider).where((e) =>
      !e.isDone && e.dateTime.isBefore(now) && !e.dateTime.isBefore(from));

  final result = [...regular, ...latestPerSeries.values];
  result.sort((a, b) => a.dateTime.compareTo(b.dateTime));
  return result;
});

/// Global list of upcoming events (home screen) – regular + virtual.
final upcomingEventsProvider = Provider<List<PetEvent>>((ref) {
  final now = ref.watch(clockProvider);
  final horizon = now.add(const Duration(days: 14));

  final regular = ref.watch(_regularEventsProvider).where((e) =>
      !e.isDone && !e.dateTime.isBefore(now) && !e.dateTime.isAfter(horizon));
  // Only the nearest occurrence of each series – a daily medication filled
  // the list with 14 identical rows. The calendar still shows every day.
  final nextPerSeries = <String, PetEvent>{};
  for (final e in ref.watch(_virtualUpcomingEventsProvider)) {
    final prev = nextPerSeries[e.templateId!];
    if (prev == null || e.dateTime.isBefore(prev.dateTime)) {
      nextPerSeries[e.templateId!] = e;
    }
  }

  final all = [...regular, ...nextPerSeries.values];
  all.sort((a, b) => a.dateTime.compareTo(b.dateTime));
  return all.take(50).toList();
});

/// Pets that have at least one overdue event (rings / badges on pet cards).
final overduePetIdsProvider = Provider<Set<String>>((ref) => ref
    .watch(overdueEventsProvider)
    .map((e) => e.petId)
    .whereType<String>()
    .toSet());


/// Generates virtual occurrences from templates for the given time range.
/// A purely transformational function – zero calls to the database.
List<PetEvent> generateVirtualEvents({
  required List<PetEvent> templates,
  required DateTime from,
  required DateTime to,
}) {
  final virtual = <PetEvent>[];
  for (final tmpl in templates) {
    if (tmpl.recurrence == null) continue;
    final dates = tmpl.recurrence!.generateOccurrencesForRange(
      templateDateTime: tmpl.dateTime,
      from: from,
      to: to,
      exceptions: tmpl.recurrenceExceptions,
    );
    for (final dt in dates) {
      final isDone =
          tmpl.recurrence!.keyListContains(tmpl.recurrenceCompletions, dt);
      virtual.add(tmpl.copyWith(
        dateTime: dt,
        isDone: isDone,
        doneAt: isDone
            ? tmpl.recurrence!.doneAtFor(tmpl.recurrenceDoneAt, dt)
            : null,
        templateId: tmpl.id,
        isTemplate: false,
      ));
    }
  }
  return virtual;
}

class EventRepository implements IEventRepository {
  EventRepository({
    required this.notificationService,
    FirebaseFirestore? firestore,
    FirebaseAuth? auth,
  })  : _firestore = firestore ?? FirebaseFirestore.instance,
        _auth = auth ?? FirebaseAuth.instance;

  final NotificationService notificationService;
  final FirebaseFirestore _firestore;
  final FirebaseAuth _auth;
  final _uuid = const Uuid();

  String get _userId {
    final uid = _auth.currentUser?.uid;
    if (uid == null) throw StateError('User not authenticated');
    return uid;
  }

  /// Shared, top-level events collection.
  CollectionReference<Map<String, dynamic>> get _collection =>
      _firestore.collection(AppConstants.eventsCollection);

  CollectionReference<Map<String, dynamic>> get _petsCollection =>
      _firestore.collection(AppConstants.petsCollection);

  /// Computes viewerIds and the assignee for a new/updated event.
  /// viewerIds: for a pet event = the pet's ownerIds (all co-owners),
  /// for a personal one (no petId) = just the creator. The creator is always included.
  /// assigneeId: as it counts ([effectiveAssigneeAmong]) – one who has left
  /// the pet (or an event moved to another pet) falls back to everyone, which
  /// the rules require anyway, and so does one of a single-owner pet (a later
  /// co-owner would silently never be reminded).
  /// [ownersOf]: reads the pet's owners (default [_ownersOf]) – a save passes
  /// a caching one so the pet doc is read once.
  Future<({List<String> viewerIds, String? assigneeId})> _audienceFor(
      String? petId, String? assigneeId,
      {Future<List<String>> Function(String petId)? ownersOf}) async {
    if (petId == null) return (viewerIds: [_userId], assigneeId: null);
    final ownerIds = await (ownersOf ?? _ownersOf)(petId);
    return (
      viewerIds: ownerIds.isEmpty
          ? [_userId]
          : ownerIds.contains(_userId)
              ? ownerIds
              : [...ownerIds, _userId],
      assigneeId: effectiveAssigneeAmong(ownerIds, assigneeId),
    );
  }

  /// The pet's current owners (empty if it doesn't exist).
  Future<List<String>> _ownersOf(String petId) async {
    final doc = await _petsCollection.doc(petId).get();
    return (doc.data()?['ownerIds'] as List<dynamic>?)?.cast<String>() ??
        const [];
  }

  /// Whether the current user gets the reminder of an event with the
  /// [_audienceFor] assignee.
  bool _remindsMe(String? assigneeId) =>
      assigneeId == null || assigneeId == _userId;

  /// Window of recent visible events – feeds the home screen and suggestions.
  /// Limited to the last [window] (90 days by default) plus the future, so as
  /// not to load the entire history. Requires a composite index (viewerIds + dateTime).
  @override
  Stream<List<PetEvent>> watchRecentVisible(
      {Duration window = const Duration(days: 90)}) {
    final from = DateTime.now().subtract(window);
    return _collection
        .where('viewerIds', arrayContains: _userId)
        .where('dateTime', isGreaterThanOrEqualTo: Timestamp.fromDate(from))
        .snapshots()
        .map((snap) => snap.docs.map(PetEvent.fromFirestore).toList());
  }

  /// Series templates visible to the user – a separate, full query
  /// (independent of the time window), because they generate virtual occurrences
  /// for any month. Requires a composite index (viewerIds + isTemplate).
  @override
  Stream<List<PetEvent>> watchTemplates() => _collection
      .where('viewerIds', arrayContains: _userId)
      .where('isTemplate', isEqualTo: true)
      .snapshots()
      .map((snap) => snap.docs.map(PetEvent.fromFirestore).toList());

  /// Regular (non-template) events for a given month – an on-demand query
  /// for the calendar (any month, including historical). Requires a composite
  /// index (viewerIds + dateTime).
  @override
  Stream<List<PetEvent>> watchEventsForMonth(int year, int month) {
    final start = DateTime(year, month);
    final end = DateTime(year, month + 1);
    return _collection
        .where('viewerIds', arrayContains: _userId)
        .where('dateTime', isGreaterThanOrEqualTo: Timestamp.fromDate(start))
        .where('dateTime', isLessThan: Timestamp.fromDate(end))
        .snapshots()
        .map((snap) => snap.docs
            .map(PetEvent.fromFirestore)
            .where((e) => !e.isTemplate)
            .toList());
  }

  /// All events (regular + templates) of a single pet – the full history
  /// for the detail screen. Query by petId (authorized by the rule on the pet's
  /// ownerIds), naturally limited to one pet.
  @override
  Stream<List<PetEvent>> watchEventsForPet(String petId) => _collection
      .where('petId', isEqualTo: petId)
      .snapshots()
      .map((snap) => snap.docs.map(PetEvent.fromFirestore).toList());

  /// A single document by ID – needed e.g. for editing past events.
  @override
  Stream<PetEvent?> watchEvent(String id) => _collection
      .doc(id)
      .snapshots()
      .map((doc) => doc.exists ? PetEvent.fromFirestore(doc) : null);

  /// Profile field with the user's vet clinics (suggested in the form).
  static const _vetClinicsField = 'vetClinics';

  @override
  Stream<List<String>> watchVetClinics() => _firestore
      .collection(AppConstants.usersCollection)
      .doc(_userId)
      .snapshots()
      .map((doc) =>
          (doc.data()?[_vetClinicsField] as List<dynamic>?)
              ?.whereType<String>()
              .toList() ??
          const []);

  /// Adds [clinic] to the user's remembered clinics in the [batch] that saves
  /// the event – remembered only if the save goes through, and queued with
  /// it offline.
  void _rememberClinic(WriteBatch batch, String? clinic, EventType type) {
    if (clinic == null || clinic.isEmpty || type != EventType.vet) return;
    batch.set(
      _firestore.collection(AppConstants.usersCollection).doc(_userId),
      {_vetClinicsField: FieldValue.arrayUnion([clinic])},
      SetOptions(merge: true),
    );
  }

  @override
  Future<PetEvent> addEvent({
    String? petId,
    required String title,
    required EventType type,
    required DateTime dateTime,
    String? notes,
    int? reminderMinutes,
    RecurrenceConfig? recurrence,
    String? product,
    String? disease,
    String? clinic,
    String? visitReason,
    String? recommendations,
    String? medicationsGiven,
    String? proceduresPerformed,
    String? assigneeId,
    bool isDone = false,
    DateTime? doneAt,
    // Preset document id – markAsDone links the next occurrence before creating it.
    String? id,
    // markAsDone: the next occurrence keeps the assignee, nobody assigned it.
    bool inheritedAssignee = false,
    // False for occurrences the repository creates itself (ticking a
    // co-owner's visit must not add their clinic to my suggestions).
    bool rememberClinic = true,
  }) async {
    id ??= _uuid.v4();

    // For a fixed series: save as a template (isTemplate=true), don't create copies.
    final isTemplate =
        recurrence != null && recurrence.type == RecurrenceType.fixed;
    final audience = await _audienceFor(petId, assigneeId);
    final remindsMe = _remindsMe(audience.assigneeId);

    // Added already done: a one-off / afterDone event is done itself, a fixed
    // series has its first occurrence (the template's date) completed.
    final doneTime = isDone ? (doneAt ?? dateTime) : null;
    final firstKey = isTemplate && doneTime != null
        ? recurrence.occurrenceKey(dateTime)
        : null;
    // afterDone: the next occurrence counts from the completion, like ticking.
    final nextDateTime = !isTemplate &&
            doneTime != null &&
            recurrence?.type == RecurrenceType.afterDone
        ? recurrence!.nextDate(doneTime)
        : null;
    final nextId = nextDateTime != null && !recurrence!.isAfterEnd(nextDateTime)
        ? _uuid.v4()
        : null;

    int? notificationId;
    if (doneTime != null && !isTemplate) {
      // Done – nothing to remind of (ReminderSync skips done events too).
    } else if (isTemplate) {
      // Notification for the template → schedule for the first upcoming occurrence
      final firstOccurrence = recurrence.nextOccurrenceFrom(
        templateDateTime: dateTime,
        from: dateTime.isAfter(DateTime.now()) ? dateTime : DateTime.now(),
      );
      if (firstOccurrence != null) {
        notificationId = await _scheduleReminder(
          id: id,
          title: title,
          dateTime: firstOccurrence,
          reminderMinutes: reminderMinutes,
          askPermission: remindsMe,
        );
      }
    } else {
      notificationId = await _scheduleReminder(
        id: id,
        title: title,
        dateTime: dateTime,
        reminderMinutes: reminderMinutes,
        askPermission: remindsMe,
      );
    }

    final event = PetEvent(
      id: id,
      userId: _userId,
      petId: petId,
      title: title,
      type: type,
      dateTime: dateTime,
      notes: notes,
      reminderMinutes: reminderMinutes,
      notificationId: notificationId,
      recurrence: recurrence,
      product: product,
      disease: disease,
      clinic: clinic,
      visitReason: visitReason,
      recommendations: recommendations,
      medicationsGiven: medicationsGiven,
      proceduresPerformed: proceduresPerformed,
      isTemplate: isTemplate,
      isDone: doneTime != null && !isTemplate,
      doneAt: isTemplate ? null : doneTime,
      recurrenceCompletions: firstKey != null ? [firstKey] : const [],
      recurrenceDoneAt: firstKey != null ? {firstKey: doneTime!} : const {},
      viewerIds: audience.viewerIds,
      assigneeId: audience.assigneeId,
    );

    final batch = _firestore.batch()
      ..set(_collection.doc(id), {
        ...event.toFirestore(),
        // Someone picked the assignee – onEventCreated tells them "a task was
        // assigned to you". The next occurrence of an after-done series only
        // inherits it (no assignedBy) and is announced as a new event.
        if (event.assigneeId != null && !inheritedAssignee)
          'assignedBy': _userId,
        // Linked like a ticked one, so un-ticking removes the next occurrence.
        if (nextId != null) _nextOccurrenceField: nextId,
      });
    if (rememberClinic) _rememberClinic(batch, clinic, type);
    // Not awaited before the next occurrence's write: offline the server ack
    // never comes, and the next occurrence would never be queued. Marked as
    // handled at once – a rejection while the next occurrence is being
    // written must not surface as an uncaught error; it is awaited below.
    final write = batch.commit()..ignore();
    if (nextId != null) {
      try {
        await addEvent(
          id: nextId,
          petId: petId,
          title: title,
          type: type,
          dateTime: nextDateTime!,
          notes: notes,
          reminderMinutes: reminderMinutes,
          recurrence: recurrence,
          product: product,
          disease: disease,
          // Most likely the same clinic again; the visit details belong to
          // the visit that happened, not the next.
          clinic: clinic,
          assigneeId: audience.assigneeId,
          // The done event isn't announced (it's done), so the assignee
          // picked here hears about it from the next occurrence.
          inheritedAssignee: inheritedAssignee,
          rememberClinic: false,
        );
      } catch (e, st) {
        // Best-effort: the done event is saved either way. Failing the save
        // here made the user save again – a second done event. A link to a
        // next occurrence that was never created is dropped by markAsUndone
        // like one deleted since.
        reportError(e, st, 'creating the next occurrence failed');
      }
    }
    await write;
    return event;
  }

  @override
  Future<void> updateEvent(PetEvent event, {PetEvent? original}) async {
    // Recompute isTemplate based on the new recurrence configuration
    final rec = event.recurrence;
    final shouldBeTemplate = rec != null && rec.type == RecurrenceType.fixed;
    var updated = event.copyWith(isTemplate: shouldBeTemplate);
    final leavesSeries = event.isTemplate && !shouldBeTemplate;
    final becomesSeries = !event.isTemplate && shouldBeTemplate;
    // The pet doc is read once per save, for the event and its history.
    final owners = <String, Future<List<String>>>{};
    Future<List<String>> ownersOf(String petId) =>
        owners.putIfAbsent(petId, () => _ownersOf(petId));

    // The stored document, not the form's copy: a co-owner may have ticked
    // doses (or the event itself) since the form loaded it.
    final stored = leavesSeries || becomesSeries ||
            (shouldBeTemplate && event.isTemplate)
        ? await _storedEvent(event.id)
        : null;

    // Series bookkeeping written alongside the form fields. Removals go in a
    // separate update first – Firestore can't add to and remove from one
    // array in a single update.
    final seriesChanges = <String, dynamic>{};
    final seriesRemovals = <String, dynamic>{};
    var history = const <PetEvent>[];

    if (leavesSeries) {
      // fixed → afterDone / one-off: the done doses would vanish with the
      // series, so they stay as done one-off events (history). The event
      // itself moves past the last done dose unless the user picked a date.
      if (stored != null) {
        history = await _doneOccurrencesOf(stored, updated, ownersOf);
        if (updated.dateTime == stored.dateTime) {
          final pending = _firstPendingOccurrence(stored);
          if (pending != null) updated = updated.copyWith(dateTime: pending);
        }
      }
      updated = updated.copyWith(
        recurrenceExceptions: [],
        recurrenceCompletions: [],
        recurrenceDoneAt: {},
      );
      seriesChanges.addAll({
        'recurrenceExceptions': const <String>[],
        'recurrenceCompletions': const <String>[],
        'recurrenceDoneAt': const <String, dynamic>{},
        // No series any more – deleting the event leaves the history alone.
        _historyField: FieldValue.delete(),
      });
    } else if (becomesSeries &&
        stored != null &&
        stored.isDone &&
        updated.dateTime == stored.dateTime &&
        !_hasVisitOutcome(stored)) {
      // A done one-off / afterDone event turned into a fixed series: its
      // date is the first occurrence and must stay done, not overdue.
      final key = rec.occurrenceKey(stored.dateTime);
      seriesChanges.addAll({
        'recurrenceCompletions': FieldValue.arrayUnion([key]),
        '$_doneAtField.$key':
            Timestamp.fromDate(stored.doneAt ?? stored.dateTime),
        'isDone': false,
        'doneAt': null,
      });
    } else if (becomesSeries && stored != null && stored.isDone) {
      // …but starting on another date: the done visit is no occurrence of
      // the new series, so it would vanish from history – it stays as a done
      // one-off event that belongs to the series (deleted with it). So does a
      // visit with its outcome (reason, recommendations, medications,
      // procedures) on the
      // same date – a fixed series has no place for one visit's outcome;
      // that occurrence is then skipped, so the visit doesn't show twice.
      final audience = await _audienceFor(stored.petId, stored.assigneeId,
          ownersOf: ownersOf);
      final done = PetEvent(
        id: _uuid.v4(),
        // The editor creates the document (rules: author = caller).
        userId: _userId,
        petId: stored.petId,
        title: stored.title,
        type: stored.type,
        dateTime: stored.dateTime,
        notes: stored.notes,
        product: stored.product,
        disease: stored.disease,
        clinic: stored.clinic,
        visitReason: stored.visitReason,
        recommendations: stored.recommendations,
        medicationsGiven: stored.medicationsGiven,
        proceduresPerformed: stored.proceduresPerformed,
        isDone: true,
        doneAt: stored.doneAt ?? stored.dateTime,
        viewerIds: audience.viewerIds,
        assigneeId: audience.assigneeId,
      );
      history = [done];
      seriesChanges.addAll({
        'isDone': false,
        'doneAt': null,
        '$_historyField.${done.id}': Timestamp.fromDate(done.dateTime),
      });
      if (updated.dateTime == stored.dateTime) {
        seriesChanges['recurrenceExceptions'] =
            FieldValue.arrayUnion([rec.occurrenceKey(stored.dateTime)]);
      }
    } else if (shouldBeTemplate && stored != null && stored.isTemplate) {
      // Only a time or rule picked in the form changes the series. A form
      // opened before a co-owner changed it still holds the old values –
      // they must neither undo the change nor count as one.
      final moved = updated.dateTime != (original?.dateTime ?? stored.dateTime);
      final newRule = rec != (original?.recurrence ?? stored.recurrence);
      if (!moved) updated = updated.copyWith(dateTime: stored.dateTime);
      if (!newRule) updated = updated.copyWith(recurrence: stored.recurrence);
      if (moved || newRule) {
        final reshaped = _reshapedSeries(stored, updated, moved: moved);
        // The doses happened with the old details.
        history = await _doneOccurrencesOf(stored, stored, ownersOf,
            keys: reshaped.historyKeys);
        seriesRemovals.addAll(reshaped.removals);
        seriesChanges.addAll(reshaped.changes);
        // They still belong to the series: deleting it (whole, or from a
        // date on) deletes them too.
        for (final h in history) {
          seriesChanges['$_historyField.${h.id}'] =
              Timestamp.fromDate(h.dateTime);
        }
      }
    }

    // Refresh viewerIds from the pet's current owners (in case the set of
    // co-owners or the pet assignment changed).
    final audience = await _audienceFor(updated.petId, updated.assigneeId,
        ownersOf: ownersOf);
    final remindsMe = _remindsMe(audience.assigneeId);

    int? notificationId;
    if (shouldBeTemplate) {
      final nextDate = updated.recurrence!.nextOccurrenceFrom(
        templateDateTime: updated.dateTime,
        from: DateTime.now(),
        exceptions: updated.recurrenceExceptions,
      );
      if (nextDate != null) {
        notificationId = await _scheduleReminder(
          id: event.id,
          title: updated.title,
          dateTime: nextDate,
          reminderMinutes: updated.reminderMinutes,
          askPermission: remindsMe,
        );
      }
    } else {
      notificationId = await _scheduleReminder(
        id: event.id,
        title: updated.title,
        dateTime: updated.dateTime,
        reminderMinutes: updated.reminderMinutes,
        askPermission: remindsMe,
      );
    }
    final data = updated
        .copyWith(
          notificationId: notificationId,
          viewerIds: audience.viewerIds,
          assigneeId: audience.assigneeId,
        )
        .toFirestore();

    // Only the fields the form edits – writing the whole document undid
    // whatever a co-owner did while the form was open (ticked doses, deleted
    // occurrences, done state). With [original], unchanged fields are skipped
    // too, so e.g. a "delete from here" end date survives an unrelated edit.
    final before = original?.toFirestore();
    final changes = <String, dynamic>{
      for (final key in _formFields)
        if (before == null || !sameValue(before[key], data[key]))
          key: data[key],
      'isTemplate': data['isTemplate'],
      'notificationId': data['notificationId'],
      'viewerIds': data['viewerIds'],
      ...seriesChanges,
    };
    // Moved to another pet: the stored assignee (maybe set by a co-owner
    // while the form was open) may not own the new pet, and the rules check
    // it whenever petId changes – write the one valid for the new pet.
    if (changes.containsKey('petId')) {
      changes['assigneeId'] = data['assigneeId'];
    }
    // Who (re)assigned it – the onEventAssigned function doesn't notify
    // someone who assigned the event to themselves. Rules: always the caller.
    if (changes.containsKey('assigneeId')) changes['assignedBy'] = _userId;

    // History and the edit land together (≤450 writes per batch; a long
    // daily series can have hundreds of done doses).
    var batch = _firestore.batch();
    var count = 0;
    for (final h in history) {
      batch.set(_collection.doc(h.id), h.toFirestore());
      if (++count == 450) {
        await batch.commit();
        batch = _firestore.batch();
        count = 0;
      }
    }
    if (seriesRemovals.isNotEmpty) {
      batch.update(_collection.doc(event.id), seriesRemovals);
    }
    if (changes.containsKey('clinic') || changes.containsKey('type')) {
      _rememberClinic(batch, updated.clinic, updated.type);
    }
    batch.update(_collection.doc(event.id), changes);
    await batch.commit();
  }

  /// Field on a template: occurrence key → when that occurrence was done.
  static const _doneAtField = 'recurrenceDoneAt';

  /// Field on a template: id → time of the done doses split off from the
  /// series as one-off events (history) when it was moved or got another
  /// rule. Read only when the series is deleted.
  static const _historyField = 'seriesHistory';

  Future<PetEvent?> _storedEvent(String id) async {
    final doc = await _collection.doc(id).get();
    return doc.exists ? PetEvent.fromFirestore(doc) : null;
  }

  /// Done doses of a fixed series as done one-off events, with the details of
  /// [updated] – kept when the series stops being fixed, moves in time or
  /// gets a rule they no longer fit. [keys]: only these doses (default all).
  /// [ownersOf]: the save's caching owners read ([_audienceFor]).
  Future<List<PetEvent>> _doneOccurrencesOf(PetEvent template, PetEvent updated,
      Future<List<String>> Function(String petId) ownersOf,
      {List<String>? keys}) async {
    final rec = template.recurrence;
    keys ??= template.recurrenceCompletions;
    if (rec == null || keys.isEmpty) return const [];
    final audience = await _audienceFor(updated.petId, updated.assigneeId,
        ownersOf: ownersOf);
    final result = <PetEvent>[];
    for (final key in keys) {
      final dt = RecurrenceConfig.dateTimeFromKey(key, template.dateTime);
      if (dt == null) continue;
      result.add(PetEvent(
        id: _uuid.v4(),
        // The editor creates these documents (rules: author = caller).
        userId: _userId,
        petId: updated.petId,
        title: updated.title,
        type: updated.type,
        dateTime: dt,
        notes: updated.notes,
        product: updated.product,
        disease: updated.disease,
        clinic: updated.clinic,
        // One visit's outcome comes from the series (a fixed series has
        // none) – not from the edit, which describes the event from now on.
        visitReason: template.visitReason,
        recommendations: template.recommendations,
        medicationsGiven: template.medicationsGiven,
        proceduresPerformed: template.proceduresPerformed,
        isDone: true,
        doneAt: template.recurrenceDoneAt[key] ?? dt,
        viewerIds: audience.viewerIds,
        assigneeId: audience.assigneeId,
      ));
    }
    return result;
  }

  /// First occurrence of [template]'s series after its last done dose that
  /// isn't deleted, or null (nothing done yet, or the series has ended).
  DateTime? _firstPendingOccurrence(PetEvent template) {
    final rec = template.recurrence;
    if (rec == null) return null;
    DateTime? lastDone;
    for (final key in template.recurrenceCompletions) {
      final dt = RecurrenceConfig.dateTimeFromKey(key, template.dateTime);
      if (dt != null && (lastDone == null || dt.isAfter(lastDone))) {
        lastDone = dt;
      }
    }
    if (lastDone == null) return null;
    return rec.nextOccurrenceFrom(
      templateDateTime: template.dateTime,
      from: lastDone.add(const Duration(minutes: 1)),
      exceptions: template.recurrenceExceptions,
    );
  }

  /// How the done and deleted doses of [stored] carry over to the edited
  /// series [updated] (moved in time and/or with another rule):
  /// - a done dose that is still an occurrence of the new series stays
  ///   ticked (re-keyed when the key format changes, hourly ↔ day-based),
  /// - any other done dose becomes history ([historyKeys], see
  ///   [_doneOccurrencesOf]) – a moved series keeps none, as done doses take
  ///   their time from the template and would move with it,
  /// - a moved series skips the slots that take the place of its done doses
  ///   (otherwise the day shows the dose twice: done at the old time, pending
  ///   at the new one), and its deleted doses stay deleted at their new slot.
  /// Keys are added and removed one by one, never replaced: concurrent ticks
  /// by a co-owner survive.
  ({
    List<String> historyKeys,
    Map<String, dynamic> removals,
    Map<String, dynamic> changes,
  }) _reshapedSeries(PetEvent stored, PetEvent updated, {required bool moved}) {
    final rec = updated.recurrence!;
    bool isOccurrence(DateTime dt) => rec
        .generateOccurrencesForRange(
            templateDateTime: updated.dateTime, from: dt, to: dt)
        .isNotEmpty;

    final historyKeys = <String>[];
    final removedCompletions = <String>{};
    final completions = <String>{};
    final removedExceptions = <String>{};
    final exceptions = <String>{};
    final removals = <String, dynamic>{};
    final changes = <String, dynamic>{};

    for (final key in stored.recurrenceCompletions) {
      final dt = RecurrenceConfig.dateTimeFromKey(key, stored.dateTime);
      if (dt == null) continue;
      if (!moved && isOccurrence(dt)) {
        final newKey = rec.occurrenceKey(dt);
        if (newKey == key) continue;
        completions.add(newKey);
        final at = stored.recurrenceDoneAt[key];
        if (at != null) {
          changes['$_doneAtField.$newKey'] = Timestamp.fromDate(at);
        }
      } else {
        historyKeys.add(key);
        final slot = moved ? _slotFor(updated, dt) : null;
        if (slot != null) exceptions.add(slot);
      }
      removedCompletions.add(key);
      removals['$_doneAtField.$key'] = FieldValue.delete();
    }

    for (final key in stored.recurrenceExceptions) {
      final dt = RecurrenceConfig.dateTimeFromKey(key, stored.dateTime);
      if (dt == null) continue;
      final newKey = moved
          ? _slotFor(updated, dt)
          : isOccurrence(dt)
              ? rec.occurrenceKey(dt)
              : null;
      if (newKey == null || newKey == key) continue;
      exceptions.add(newKey);
      removedExceptions.add(key);
    }

    if (removedCompletions.isNotEmpty) {
      removals['recurrenceCompletions'] =
          FieldValue.arrayRemove(removedCompletions.toList());
    }
    if (removedExceptions.isNotEmpty) {
      removals['recurrenceExceptions'] =
          FieldValue.arrayRemove(removedExceptions.toList());
    }
    if (completions.isNotEmpty) {
      changes['recurrenceCompletions'] =
          FieldValue.arrayUnion(completions.toList());
    }
    if (exceptions.isNotEmpty) {
      changes['recurrenceExceptions'] =
          FieldValue.arrayUnion(exceptions.toList());
    }
    return (historyKeys: historyKeys, removals: removals, changes: changes);
  }

  /// Key of the occurrence of [updated]'s series that takes the place of a
  /// dose of the old series at [dt]: the one on the same day for a
  /// day-based series, the nearest one (within half an interval) for an
  /// hourly one; null if there is none.
  String? _slotFor(PetEvent updated, DateTime dt) {
    final rec = updated.recurrence!;
    if (rec.unit != RecurrenceUnit.hours) return rec.occurrenceKey(dt);
    final half = Duration(minutes: (rec.interval < 1 ? 1 : rec.interval) * 30);
    final near = rec.generateOccurrencesForRange(
      templateDateTime: updated.dateTime,
      from: dt.subtract(half),
      to: dt.add(half),
    );
    if (near.isEmpty) return null;
    final nearest = near.reduce(
        (a, b) => a.difference(dt).abs() <= b.difference(dt).abs() ? a : b);
    return rec.occurrenceKey(nearest);
  }

  /// Event fields edited in the event form.
  /// Whether [e] has one visit's outcome (reason, recommendations,
  /// medications given, procedures performed) – something a fixed series
  /// can't hold.
  static bool _hasVisitOutcome(PetEvent e) =>
      [
        e.visitReason,
        e.recommendations,
        e.medicationsGiven,
        e.proceduresPerformed,
      ]
          .any((v) => v != null && v.isNotEmpty);

  static const _formFields = [
    'petId', 'title', 'type', 'dateTime', 'notes', 'reminderMinutes',
    'recurrence',
    'product',
    'disease',
    'clinic',
    'visitReason',
    'recommendations',
    'medicationsGiven',
    'proceduresPerformed',
    'assigneeId',
  ];

  /// Marks an event as done.
  /// For virtual occurrences (from a template) – adds the date to recurrenceCompletions
  /// (ReminderSync then moves the reminder to the next occurrence – cancelling
  /// here after the write used to delete the reminder the sync had just set.)
  /// For regular afterDone events – creates the next occurrence.
  /// [doneAt] – when it was actually done (default: now). An afterDone
  /// series counts the next occurrence from it.
  @override
  Future<void> markAsDone(PetEvent event, {DateTime? doneAt}) async {
    final at = doneAt ?? DateTime.now();
    if (event.isVirtual) {
      final key = _occurrenceKey(event);
      await _collection.doc(event.templateId!).update({
        'recurrenceCompletions': FieldValue.arrayUnion([key]),
        '$_doneAtField.$key': Timestamp.fromDate(at),
      });
      return;
    }

    final rec = event.recurrence;
    // afterDone series: the next occurrence is planned from now. The series
    // has an end date – don't create occurrences past it.
    final nextDateTime = rec != null && rec.type == RecurrenceType.afterDone
        ? rec.nextDate(at)
        : null;
    final wantsNext = nextDateTime != null && !rec!.isAfterEnd(nextDateTime);

    final docRef = _collection.doc(event.id);
    if (!wantsNext) {
      // Nothing to create – a plain update is idempotent and, unlike a
      // transaction (which needs the server), is queued offline.
      try {
        await docRef.update({'isDone': true, 'doneAt': Timestamp.fromDate(at)});
      } on FirebaseException catch (e) {
        // Deleted meanwhile (e.g. by a co-owner) – nothing to mark.
        if (e.code != 'not-found') rethrow;
      }
      return;
    }

    // The transaction ensures idempotency: tapping "done" multiple times (e.g.
    // nervously) won't create several copies of the next afterDone occurrence.
    // The in-memory `event` object is stale on every tap (isDone=false),
    // so a plain `if (event.isDone)` guard wouldn't help – we read the state from the database.
    // Offline it fails (transactions need the server); the UI says so.
    // The next occurrence is linked through `nextOccurrenceId`, so that
    // un-ticking can remove it and ticking again doesn't add a second one.
    // The assignee as stored now – a co-owner may have reassigned the event
    // after this screen got its copy.
    String? assigneeId = event.assigneeId;
    final nextId = await _firestore.runTransaction<String?>((tx) async {
      final snap = await tx.get(docRef);
      if (!snap.exists) return null;
      final data = snap.data()!;
      if ((data['isDone'] as bool?) ?? false) return null;
      assigneeId = data['assigneeId'] as String?;
      String? nextId = _uuid.v4();
      final previousNext = data[_nextOccurrenceField] as String?;
      if (previousNext != null) {
        // Still there (un-ticking couldn't remove it, e.g. it was done) –
        // keep it instead of creating a duplicate.
        if ((await tx.get(_collection.doc(previousNext))).exists) nextId = null;
      }
      tx.update(docRef, {
        'isDone': true,
        'doneAt': Timestamp.fromDate(at),
        if (nextId != null) _nextOccurrenceField: nextId,
      });
      return nextId;
    });
    if (nextId == null) return;

    await addEvent(
      id: nextId,
      petId: event.petId,
      title: event.title,
      type: event.type,
      dateTime: nextDateTime,
      notes: event.notes,
      reminderMinutes: event.reminderMinutes,
      recurrence: rec,
      product: event.product,
      disease: event.disease,
      clinic: event.clinic,
      rememberClinic: false,
      assigneeId: assigneeId,
      inheritedAssignee: true,
    );
  }

  /// Field on a done afterDone event: id of the occurrence its completion created.
  static const _nextOccurrenceField = 'nextOccurrenceId';

  /// Whether the next occurrence a completion created is still just that –
  /// pending, afterDone, not turned into a series or a one-off in the form.
  /// Only such an occurrence may be removed or moved on behalf of its
  /// predecessor; an edited one belongs to the user.
  static bool _isUntouchedNext(Map<String, dynamic>? next) {
    if (next == null) return false;
    final rec = next['recurrence'] as Map<String, dynamic>?;
    return !((next['isDone'] as bool?) ?? false) &&
        !((next['isTemplate'] as bool?) ?? false) &&
        rec?['type'] == RecurrenceType.afterDone.name;
  }

  /// Changes when a done event was actually done (e.g. ticked in the
  /// evening for a dose given at noon). For an afterDone event the pending
  /// next occurrence it created moves with it.
  @override
  Future<void> setDoneAt(PetEvent event, DateTime doneAt) async {
    if (event.isVirtual) {
      await _collection.doc(event.templateId!).update({
        '$_doneAtField.${_occurrenceKey(event)}': Timestamp.fromDate(doneAt),
      });
      return;
    }
    final docRef = _collection.doc(event.id);
    final data = (await docRef.get()).data();
    if (data == null) return;
    final batch = _firestore.batch()
      ..update(docRef, {'doneAt': Timestamp.fromDate(doneAt)});
    final rec = data['recurrence'] != null
        ? RecurrenceConfig.fromMap(data['recurrence'] as Map<String, dynamic>)
        : null;
    final nextId = data[_nextOccurrenceField] as String?;
    if (rec?.type == RecurrenceType.afterDone && nextId != null) {
      final next = await _collection.doc(nextId).get();
      final nextDate = rec!.nextDate(doneAt);
      if (_isUntouchedNext(next.data()) && !rec.isAfterEnd(nextDate)) {
        batch.update(next.reference, {'dateTime': Timestamp.fromDate(nextDate)});
      }
    }
    await batch.commit();
  }

  @override
  Future<void> markAsUndone(PetEvent event) async {
    if (event.isVirtual) {
      await _collection.doc(event.templateId!).update({
        'recurrenceCompletions': FieldValue.arrayRemove(_allKeys(event)),
        for (final key in _allKeys(event))
          '$_doneAtField.$key': FieldValue.delete(),
      });
      return;
    }
    final docRef = _collection.doc(event.id);
    // Read without a transaction (works offline from the cache): un-ticking
    // must not need the server, unlike ticking.
    final snap = await docRef.get();
    final nextId = snap.data()?[_nextOccurrenceField] as String?;
    final batch = _firestore.batch();
    var keepLink = false;
    if (nextId != null) {
      // Remove the occurrence the completion created – otherwise ticking
      // again adds a second "next" one. Keep it if it is done itself (real
      // history) or was edited into something else (e.g. a fixed series);
      // markAsDone then reuses it instead of adding another.
      final next = await _collection.doc(nextId).get();
      if (_isUntouchedNext(next.data())) {
        batch.delete(next.reference);
      } else if (next.exists) {
        keepLink = true;
      }
    }
    batch.update(docRef, {
      'isDone': false,
      'doneAt': null,
      if (!keepLink) _nextOccurrenceField: FieldValue.delete(),
    });
    await batch.commit();
  }

  /// Key of a virtual occurrence in its template's completions/exceptions.
  static String _occurrenceKey(PetEvent virtualEvent) {
    final rec = virtualEvent.recurrence;
    return rec != null
        ? rec.occurrenceKey(virtualEvent.dateTime)
        : RecurrenceConfig.isoDateKey(virtualEvent.dateTime);
  }

  /// The occurrence key plus the legacy date-only key (hourly series written
  /// by older versions) – so removals also clear old-format entries.
  static List<String> _allKeys(PetEvent virtualEvent) => {
        _occurrenceKey(virtualEvent),
        RecurrenceConfig.isoDateKey(virtualEvent.dateTime),
      }.toList();

  /// Removes a single series occurrence (adds an exception to the template).
  @override
  Future<void> deleteOccurrence(PetEvent virtualEvent) async {
    assert(virtualEvent.isVirtual);
    await _collection.doc(virtualEvent.templateId!).update({
      'recurrenceExceptions':
          FieldValue.arrayUnion([_occurrenceKey(virtualEvent)]),
      // Exact key only – removing the legacy whole-day key here would un-tick
      // the other doses of that day (hourly series ticked by older versions).
      'recurrenceCompletions':
          FieldValue.arrayRemove([_occurrenceKey(virtualEvent)]),
      '$_doneAtField.${_occurrenceKey(virtualEvent)}': FieldValue.delete(),
    });
  }

  /// Removes the entire series (deletes the template), with the done doses
  /// split off from it (see [_historyField]).
  @override
  Future<void> deleteSeries(String templateId) async {
    final history = await _seriesHistory(templateId);
    await Future.wait([
      for (final id in history.keys) _deleteHistoryDose(id),
      _collection.doc(templateId).delete(),
    ]);
  }

  /// Removes the series from a given occurrence on – sets endDate on the
  /// template to the moment just before it (an exact cut-off, see
  /// [RecurrenceConfig.endDate]). It used to be "minus one day", which for an
  /// hourly series also removed the previous day's later doses.
  @override
  Future<void> deleteSeriesFromDate(
      String templateId, DateTime fromDate) async {
    final template = await _templateData(templateId);
    final DateTime newEnd;
    if (template?['recurrence']?['unit'] == RecurrenceUnit.hours.name ||
        template == null) {
      // Exact cut-off: an hourly series keeps the doses earlier that day.
      var end = fromDate.subtract(const Duration(seconds: 1));
      // A midnight value would mean "the whole day" – nudge it off midnight.
      if (end.hour == 0 && end.minute == 0 && end.second == 0) {
        end = end.subtract(const Duration(seconds: 1));
      }
      newEnd = end;
    } else {
      // At most one occurrence a day: "up to the whole previous day"
      // (midnight, like the date picker), so the form and the description
      // show the last remaining day – an exact cut-off showed the day of
      // the first removed dose, and re-picking it brought that dose back.
      newEnd = DateTime(fromDate.year, fromDate.month, fromDate.day - 1);
    }
    // Done doses split off from the series go from the same moment on, like
    // the ones still on it (hidden past the end date).
    final history = _historyOf(template);
    final later = [
      for (final MapEntry(key: id, value: at) in history.entries)
        if (!at.isBefore(fromDate)) id,
    ];
    await Future.wait([
      for (final id in later) _deleteHistoryDose(id),
      _collection.doc(templateId).update({
        'recurrence.endDate': Timestamp.fromDate(newEnd),
        for (final id in later) '$_historyField.$id': FieldValue.delete(),
      }),
    ]);
  }

  /// The series' split-off done doses (id → time); empty if the template
  /// can't be read (e.g. offline and not cached) – the series still goes.
  Future<Map<String, DateTime>> _seriesHistory(String templateId) async =>
      _historyOf(await _templateData(templateId));

  /// The template's data, or null if it can't be read (e.g. offline and not
  /// cached).
  Future<Map<String, dynamic>?> _templateData(String templateId) async {
    try {
      return (await _collection.doc(templateId).get()).data();
    } catch (e, st) {
      reportError(e, st, 'reading series history failed');
      return null;
    }
  }

  static Map<String, DateTime> _historyOf(Map<String, dynamic>? data) {
    final map = data?[_historyField];
    if (map is! Map) return const {};
    return {
      for (final MapEntry(:key, :value) in map.entries)
        if (value is Timestamp) key as String: value.toDate(),
    };
  }

  /// Deletes one split-off dose. It may be gone already (deleted on its own),
  /// which the rules reject – that must not fail deleting the series.
  Future<void> _deleteHistoryDose(String id) =>
      _collection.doc(id).delete().catchError((Object e, StackTrace st) {
        if (e is! FirebaseException || e.code != 'permission-denied') {
          reportError(e, st, 'deleting a series history dose failed');
        }
      });

  @override
  Future<void> deleteEvent(PetEvent event) async {
    if (event.isVirtual) {
      await deleteOccurrence(event);
      return;
    }
    if (event.notificationId != null) {
      await notificationService
          .cancelNotification(event.notificationId!);
    }
    await _collection.doc(event.id).delete();
  }

  Future<int?> _scheduleReminder({
    required String id,
    required String title,
    required DateTime dateTime,
    required int? reminderMinutes,
    // False when the event is assigned to another co-owner – only they are
    // reminded, so don't prompt this user for a permission they won't need.
    bool askPermission = true,
  }) async {
    if (reminderMinutes == null) return null;
    // hashCode of the whole UUID – deterministic, uses all 128 bits.
    // & 0x7FFFFFFF ensures a positive int as required by Android.
    final notificationId = id.hashCode & 0x7FFFFFFF;
    final reminderAt = dateTime.subtract(Duration(minutes: reminderMinutes));
    if (askPermission && reminderAt.isAfter(DateTime.now())) {
      // The reminder itself is scheduled by ReminderSync from the Firestore
      // snapshot of this write (on every device of every co-owner). Here we
      // only ask for permission, in context, when the user sets a reminder.
      // Scheduling here too used to overwrite the synced reminder with a
      // payload-less copy (tap did nothing) that the sync then skipped.
      await notificationService.ensurePermission();
    }
    return notificationId;
  }
}
