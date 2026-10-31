import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:firebase_auth_mocks/firebase_auth_mocks.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:furry_diary/core/constants/app_constants.dart';
import 'package:furry_diary/core/services/notification_service.dart';
import 'package:furry_diary/features/events/data/event_providers.dart';
import 'package:furry_diary/features/events/data/event_repository.dart';
import 'package:furry_diary/features/events/domain/event_model.dart';
import 'package:furry_diary/features/events/domain/event_type.dart';
import 'package:furry_diary/features/events/domain/recurrence_config.dart';
import 'package:furry_diary/features/events/presentation/event_form_screen.dart';
import 'package:furry_diary/features/products/data/product_repository.dart';
import 'package:furry_diary/features/products/domain/product_entry.dart';
import 'package:furry_diary/l10n/app_localizations.dart';
import 'package:go_router/go_router.dart';
import 'package:mocktail/mocktail.dart';

class MockNotificationService extends Mock implements NotificationService {}

// Deleting a series from its edit form offers the same choices as the
// occurrence's screen, when the form was opened from an occurrence.
void main() {
  late FakeFirebaseFirestore firestore;
  late EventRepository repo;

  final template = PetEvent(
    id: 'tmpl-1',
    userId: 'user-1',
    title: 'Pill',
    type: EventType.medication,
    dateTime: DateTime(2025, 4, 10, 9),
    isTemplate: true,
    recurrence: const RecurrenceConfig(
        type: RecurrenceType.fixed, interval: 1, unit: RecurrenceUnit.days),
  );
  final occurrence = DateTime(2025, 4, 12, 9);

  setUp(() async {
    firestore = FakeFirebaseFirestore();
    final notifications = MockNotificationService();
    when(() => notifications.cancelNotification(any()))
        .thenAnswer((_) async {});
    repo = EventRepository(
      notificationService: notifications,
      firestore: firestore,
      auth: MockFirebaseAuth(
          signedIn: true, mockUser: MockUser(uid: 'user-1')),
    );
    await firestore
        .collection(AppConstants.eventsCollection)
        .doc(template.id)
        .set(template.toFirestore());
  });

  Future<Map<String, dynamic>?> stored() async => (await firestore
          .collection(AppConstants.eventsCollection)
          .doc(template.id)
          .get())
      .data();

  /// Opens the series' form on top of a screen that records what the form
  /// returned (the occurrence's screen closes itself on `true`).
  Future<List<Object?>> openForm(WidgetTester tester, {DateTime? at}) async {
    final results = <Object?>[];
    final router = GoRouter(routes: [
      GoRoute(
        path: '/',
        builder: (context, _) => Scaffold(
          body: TextButton(
            onPressed: () async =>
                results.add(await context.push('/form', extra: template)),
            child: const Text('detail'),
          ),
        ),
      ),
      GoRoute(
        path: '/form',
        builder: (_, state) => EventFormScreen(
            initialEvent: state.extra as PetEvent?, occurrenceAt: at),
      ),
    ]);
    await tester.pumpWidget(ProviderScope(
      overrides: [
        eventRepositoryProvider.overrideWithValue(repo),
        petsForFormProvider.overrideWith((ref) => Stream.value(const [])),
        recentEventsProvider.overrideWith((ref) => const AsyncData([])),
        productsByTypeProvider
            .overrideWith((ref, type) => Stream.value(const <ProductEntry>[])),
        sharedMedicationProductsProvider
            .overrideWith((ref) => Stream.value(const <ProductEntry>[])),
      ],
      child: MaterialApp.router(
        routerConfig: router,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        locale: const Locale('en'),
      ),
    ));
    await tester.tap(find.text('detail'));
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.delete_outlined));
    await tester.pumpAndSettle();
    return results;
  }

  Future<void> choose(WidgetTester tester, String option) async {
    await tester.tap(find.text(option));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete')); // the confirmation
    await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pumpAndSettle();
    // saveWithTimeout's 10 s timer.
    await tester.pump(const Duration(seconds: 11));
  }

  testWidgets('opened from an occurrence: all three options', (tester) async {
    await openForm(tester, at: occurrence);
    expect(find.text('Delete this occurrence'), findsOneWidget);
    expect(find.text('Delete this and future occurrences'), findsOneWidget);
    expect(find.text('Delete entire series'), findsOneWidget);
  });

  testWidgets('without an occurrence: only the whole series', (tester) async {
    await openForm(tester);
    expect(find.text('Delete this occurrence'), findsNothing);
    expect(find.text('Delete this and future occurrences'), findsNothing);
    expect(find.text('Delete entire series'), findsOneWidget);
  });

  testWidgets('"this occurrence" skips just that one and closes',
      (tester) async {
    final results = await openForm(tester, at: occurrence);
    await choose(tester, 'Delete this occurrence');

    expect(results, [true], reason: 'the occurrence screen closes too');
    final data = (await tester.runAsync(stored))!;
    expect(data['recurrenceExceptions'], ['2025-04-12']);
    expect(data['recurrence']['endDate'], isNull);
  });

  testWidgets('"from here" ends the series before the occurrence',
      (tester) async {
    final results = await openForm(tester, at: occurrence);
    await choose(tester, 'Delete this and future occurrences');

    expect(results, [true]);
    final data = (await tester.runAsync(stored))!;
    final rec = RecurrenceConfig.fromMap(
        Map<String, dynamic>.from(data['recurrence'] as Map));
    expect(rec.isAfterEnd(occurrence), isTrue);
    expect(rec.isAfterEnd(DateTime(2025, 4, 11, 9)), isFalse);
  });

  testWidgets('"entire series" deletes it', (tester) async {
    final results = await openForm(tester, at: occurrence);
    await choose(tester, 'Delete entire series');

    expect(results, [true]);
    expect(await tester.runAsync(stored), isNull);
  });
}
