import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:firebase_auth_mocks/firebase_auth_mocks.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:furry_diary/core/constants/app_constants.dart';
import 'package:furry_diary/core/providers/auth_provider.dart';
import 'package:furry_diary/core/services/notification_service.dart';
import 'package:furry_diary/features/events/data/calendar_providers.dart';
import 'package:furry_diary/features/events/data/event_repository.dart';
import 'package:furry_diary/features/events/domain/event_model.dart';
import 'package:furry_diary/features/events/domain/event_type.dart';
import 'package:furry_diary/features/events/domain/recurrence_config.dart';

// The calendar's selected-day list across the DST changes (Europe: 29 Mar
// 2026 has 23 h, 25 Oct 2026 has 25 h). Only meaningful in a time zone with
// these DST dates – skipped elsewhere (e.g. UTC CI).

class MockNotificationService extends Mock implements NotificationService {}

void main() {
  const uid = 'user-1';
  final hasEuDst = DateTime(2026, 3, 29).timeZoneOffset !=
          DateTime(2026, 3, 30).timeZoneOffset &&
      DateTime(2026, 10, 25).timeZoneOffset !=
          DateTime(2026, 10, 26).timeZoneOffset;
  final skip = hasEuDst ? false : 'needs a time zone with EU DST dates';

  const daily = RecurrenceConfig(
      type: RecurrenceType.fixed, interval: 1, unit: RecurrenceUnit.days);

  PetEvent event(String id, DateTime at,
          {bool isTemplate = false, RecurrenceConfig? recurrence}) =>
      PetEvent(
        id: id,
        userId: uid,
        title: id,
        type: EventType.other,
        dateTime: at,
        isTemplate: isTemplate,
        recurrence: recurrence,
        viewerIds: const [uid],
      );

  Future<List<PetEvent>> dayList(DateTime day,
      {List<PetEvent> regular = const [],
      List<PetEvent> templates = const []}) async {
    final firestore = FakeFirebaseFirestore();
    for (final e in regular) {
      await firestore
          .collection(AppConstants.eventsCollection)
          .doc(e.id)
          .set(e.toFirestore());
    }
    final repo = EventRepository(
      notificationService: MockNotificationService(),
      firestore: firestore,
      auth: MockFirebaseAuth(signedIn: true, mockUser: MockUser(uid: uid)),
    );
    final container = ProviderContainer(overrides: [
      authUserProvider.overrideWith((ref) => Stream.value(MockUser(uid: uid))),
      eventRepositoryProvider.overrideWithValue(repo),
      eventTemplatesProvider.overrideWithValue(templates),
    ]);
    addTearDown(container.dispose);
    final sub = container.listen(eventsForDayProvider(day), (_, __) {});
    addTearDown(sub.close);
    for (var i = 0; i < 20 && !sub.read().hasValue; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    // Let the month stream deliver.
    await Future<void>.delayed(const Duration(milliseconds: 50));
    return sub.read().value ?? const [];
  }

  // Regression (was a bug): day window is start + Duration(days: 1) = 24 h, but 25 Oct has 25 h.
  test('a regular event at 23:30 on the 25-hour day (25 Oct) is listed',
      () async {
    final list = await dayList(DateTime(2026, 10, 25),
        regular: [event('late', DateTime(2026, 10, 25, 23, 30))]);
    expect(list.map((e) => e.id), contains('late'));
  }, skip: skip);

  // Regression (was a bug): same 24 h window drops a series occurrence late on 25 Oct.
  test('a daily 23:30 series shows its 25 Oct occurrence on that day',
      () async {
    final list = await dayList(DateTime(2026, 10, 25), templates: [
      event('pill', DateTime(2026, 10, 1, 23, 30),
          isTemplate: true, recurrence: daily),
    ]);
    expect(list.map((e) => e.dateTime), [DateTime(2026, 10, 25, 23, 30)]);
  }, skip: skip);

  // Regression (was a bug): on the 23-hour day (29 Mar) the 24 h window reaches 00:59 next day,
  // so the next day's 00:30 dose is listed under 29 Mar as well.
  test('the 23-hour day (29 Mar) does not list the next day\'s 00:30 dose',
      () async {
    final list = await dayList(DateTime(2026, 3, 29), templates: [
      event('pill', DateTime(2026, 3, 1, 0, 30),
          isTemplate: true, recurrence: daily),
    ]);
    expect(list.map((e) => e.dateTime), [DateTime(2026, 3, 29, 0, 30)]);
  }, skip: skip);

  test('an ordinary day lists exactly its own events', () async {
    final list = await dayList(DateTime(2026, 11, 10),
        regular: [
          event('a', DateTime(2026, 11, 10, 0, 0)),
          event('b', DateTime(2026, 11, 10, 23, 59)),
          event('c', DateTime(2026, 11, 11, 0, 0)),
        ],
        templates: [
          event('pill', DateTime(2026, 11, 1, 23, 30),
              isTemplate: true, recurrence: daily),
        ]);
    expect(list.map((e) => e.id), ['a', 'pill', 'b']);
  });
}
