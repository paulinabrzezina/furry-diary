import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:firebase_auth_mocks/firebase_auth_mocks.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:furry_diary/core/constants/app_constants.dart';
import 'package:furry_diary/core/services/notification_service.dart';
import 'package:furry_diary/core/utils/date_utils.dart';
import 'package:furry_diary/features/events/data/event_repository.dart';
import 'package:furry_diary/features/events/domain/event_model.dart';
import 'package:furry_diary/features/events/domain/event_type.dart';
import 'package:furry_diary/features/events/domain/recurrence_config.dart';
import 'package:furry_diary/l10n/app_localizations.dart';

// Edge cases of recurrence / series editing found in review.

class MockNotificationService extends Mock implements NotificationService {}

void main() {
  late FakeFirebaseFirestore firestore;
  late EventRepository repo;
  const uid = 'user-1';

  const fixedDaily = RecurrenceConfig(
      type: RecurrenceType.fixed, interval: 1, unit: RecurrenceUnit.days);
  const fixedHourly = RecurrenceConfig(
      type: RecurrenceType.fixed, interval: 1, unit: RecurrenceUnit.hours);

  final hasEuDst = DateTime(2026, 10, 25).timeZoneOffset !=
      DateTime(2026, 10, 26).timeZoneOffset;
  final dstSkip = hasEuDst ? false : 'needs a time zone with EU DST dates';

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
          signedIn: true, mockUser: MockUser(uid: uid, email: 't@t.com')),
    );
  });

  CollectionReference<Map<String, dynamic>> col() =>
      firestore.collection(AppConstants.eventsCollection);

  Future<PetEvent> load(String id) async =>
      PetEvent.fromFirestore(await col().doc(id).get());

  // Regression (was a bug): a done one-off turned into a series with a new start date loses its
  // done record – the completion key is the old date, which the new series
  // never generates, and no history event is written.
  test('done one-off turned into a series starting later keeps its done visit',
      () async {
    final done = PetEvent(
      id: 'e1',
      userId: uid,
      title: 'Vet',
      type: EventType.vet,
      dateTime: DateTime(2025, 4, 10, 9),
      isDone: true,
      doneAt: DateTime(2025, 4, 10, 10),
    );
    await col().doc(done.id).set(done.toFirestore());

    await repo.updateEvent(
        done.copyWith(
            recurrence: fixedDaily, dateTime: DateTime(2025, 5, 1, 9)),
        original: done);

    // Everything the user can still see on 10 Apr: regular events + the
    // series' occurrences.
    final docs = (await col().get()).docs.map(PetEvent.fromFirestore).toList();
    final regularThatDay = docs.where((e) =>
        !e.isTemplate && AppDateUtils.isSameDay(e.dateTime, DateTime(2025, 4, 10)));
    final virtualThatDay = generateVirtualEvents(
      templates: docs.where((e) => e.isTemplate).toList(),
      from: DateTime(2025, 4, 10),
      to: DateTime(2025, 4, 10, 23, 59),
    );
    expect([...regularThatDay, ...virtualThatDay].where((e) => e.isDone),
        isNotEmpty,
        reason: 'the visit done on 10 Apr vanished from the history');
  });

  // Regression (was a bug): hourly keys are local wall-clock time; on the 25-hour day the
  // repeated 02:30 gets the same key, so ticking one ticks both.
  test('every 1 h across the DST fall-back: ticking 02:30 CEST leaves 02:30 CET',
      () async {
    final t = PetEvent(
      id: 'tmpl',
      userId: uid,
      title: 'Drops',
      type: EventType.medication,
      dateTime: DateTime(2026, 10, 25, 0, 30),
      isTemplate: true,
      recurrence: fixedHourly,
    );
    await col().doc(t.id).set(t.toFirestore());

    List<PetEvent> occ(PetEvent tmpl) => generateVirtualEvents(
        templates: [tmpl],
        from: DateTime(2026, 10, 25, 2),
        // 03:00 CET – after both 02:30s (CEST and CET).
        to: DateTime(2026, 10, 25, 3));
    final first = occ(t);
    expect(first, hasLength(2), reason: '02:30 exists twice on 25 Oct');

    await repo.markAsDone(first.first);
    final after = occ(await load(t.id));
    expect(after.where((e) => e.isDone), hasLength(1));
  }, skip: dstSkip);

  // Regression (was a bug): "delete from here" stores an exact cut-off on the day of the first
  // removed dose; describe() prints that day, one day after the last dose.
  testWidgets('"delete from here" on a daily 08:00 series describes the last day',
      (tester) async {
    final t = PetEvent(
      id: 'tmpl',
      userId: uid,
      title: 'Pill',
      type: EventType.medication,
      dateTime: DateTime(2026, 11, 1, 8),
      isTemplate: true,
      recurrence: fixedDaily,
    );
    await tester.runAsync(() async {
      await col().doc(t.id).set(t.toFirestore());
      await repo.deleteSeriesFromDate(t.id, DateTime(2026, 11, 5, 8));
    });
    final stored = (await tester.runAsync(() => load(t.id)))!;
    // Last remaining dose is 4 Nov.
    final occ = generateVirtualEvents(
        templates: [stored],
        from: DateTime(2026, 11, 1),
        to: DateTime(2026, 11, 30));
    expect(occ.last.dateTime, DateTime(2026, 11, 4, 8));

    late String text;
    await tester.pumpWidget(Localizations(
      locale: const Locale('en'),
      delegates: AppLocalizations.localizationsDelegates,
      child: Builder(builder: (context) {
        text = stored.recurrence!.describe(AppLocalizations.of(context));
        return const SizedBox();
      }),
    ));
    expect(text, contains('04.11.2026'),
        reason: 'shown end date is a day after the last occurrence');
  });

  // Control: picker end dates (midnight) include that whole day.
  test('a midnight end date includes that day', () {
    final rec = RecurrenceConfig(
        type: RecurrenceType.fixed,
        interval: 1,
        unit: RecurrenceUnit.days,
        endDate: DateTime(2026, 11, 4));
    final occ = rec.generateOccurrencesForRange(
        templateDateTime: DateTime(2026, 11, 1, 8),
        from: DateTime(2026, 11, 1),
        to: DateTime(2026, 11, 30));
    expect(occ.last, DateTime(2026, 11, 4, 8));
  });

  // Regression (was a bug) (pattern used by AppEventTile.overdueDays): local midnights across the
  // spring-forward night are 23 h apart, so `.inDays` is one day short – an
  // event due 29 Mar seen on 30 Mar counts as 0 days overdue (no badge).
  test('days between local dates across spring-forward', () {
    final days = AppDateUtils.daysBetween(
        DateTime(2026, 3, 29, 9), DateTime(2026, 3, 30, 12));
    expect(days, 1);
  }, skip: hasEuDst ? false : 'needs a time zone with EU DST dates');
}
