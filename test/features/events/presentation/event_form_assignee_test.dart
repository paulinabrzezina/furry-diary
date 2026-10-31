import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:firebase_auth_mocks/firebase_auth_mocks.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:furry_diary/core/constants/app_constants.dart';
import 'package:furry_diary/core/providers/auth_provider.dart';
import 'package:furry_diary/core/services/notification_service.dart';
import 'package:furry_diary/features/events/data/event_providers.dart';
import 'package:furry_diary/features/events/data/event_repository.dart';
import 'package:furry_diary/features/events/domain/event_model.dart';
import 'package:furry_diary/features/events/domain/event_type.dart';
import 'package:furry_diary/features/events/presentation/event_form_screen.dart';
import 'package:furry_diary/features/pets/data/pet_photo_queue.dart';
import 'package:furry_diary/features/pets/data/pet_providers.dart';
import 'package:furry_diary/features/pets/domain/pet_model.dart';
import 'package:furry_diary/features/pets/domain/pet_species.dart';
import 'package:furry_diary/features/products/data/product_repository.dart';
import 'package:furry_diary/features/products/domain/product_entry.dart';
import 'package:furry_diary/l10n/app_localizations.dart';
import 'package:go_router/go_router.dart';
import 'package:mocktail/mocktail.dart';

class MockNotificationService extends Mock implements NotificationService {}

/// No pending photos (the real queue reads files via path_provider).
class _NoPhotoQueue extends PetPhotoQueue {
  @override
  Map<String, String> build() => const {};
}

// The "assign to" field: shown only for a pet with several owners, listing
// "everyone", me and the co-owners by e-mail.
void main() {
  const me = 'user-1';
  const shared = Pet(
    id: 'shared',
    userId: me,
    name: 'Rex',
    species: PetSpecies.dog,
    ownerIds: [me, 'bob'],
  );
  const solo = Pet(
    id: 'solo',
    userId: me,
    name: 'Tom',
    species: PetSpecies.cat,
    ownerIds: [me],
  );
  // Shared too, but with someone other than bob.
  const other = Pet(
    id: 'other',
    userId: me,
    name: 'Max',
    species: PetSpecies.dog,
    ownerIds: [me, 'carol'],
  );

  late FakeFirebaseFirestore firestore;

  setUp(() async {
    firestore = FakeFirebaseFirestore();
    for (final pet in [shared, solo, other]) {
      await firestore
          .collection(AppConstants.petsCollection)
          .doc(pet.id)
          .set({'ownerIds': pet.ownerIds, 'name': pet.name, 'userId': me});
    }
  });

  Future<void> openForm(WidgetTester tester, PetEvent event,
      {Map<String, String> emails = const {me: 'me@x.pl', 'bob': 'bob@x.pl'}}) async {
    await firestore
        .collection(AppConstants.eventsCollection)
        .doc(event.id)
        .set(event.toFirestore());
    final repo = EventRepository(
      notificationService: MockNotificationService(),
      firestore: firestore,
      auth: MockFirebaseAuth(signedIn: true, mockUser: MockUser(uid: me)),
    );
    final router = GoRouter(routes: [
      GoRoute(
        path: '/',
        builder: (context, _) => Scaffold(
          body: TextButton(
            onPressed: () => context.push('/form'),
            child: const Text('detail'),
          ),
        ),
      ),
      GoRoute(
        path: '/form',
        builder: (_, __) => EventFormScreen(initialEvent: event),
      ),
    ]);
    await tester.pumpWidget(ProviderScope(
      overrides: [
        authUserProvider
            .overrideWith((ref) => Stream.value(MockUser(uid: me))),
        eventRepositoryProvider.overrideWithValue(repo),
        petsForFormProvider
            .overrideWith((ref) => Stream.value(const [shared, solo, other])),
        petPhotoQueueProvider.overrideWith(_NoPhotoQueue.new),
        for (final pet in [shared, solo, other])
          petOwnerEmailsProvider(pet.id)
              .overrideWith((ref) => Stream.value(emails)),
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
  }

  Future<Map<String, dynamic>?> save(WidgetTester tester) async {
    // The form is a lazy ListView – the button isn't built until scrolled to.
    await tester.scrollUntilVisible(find.text('Save'), 300,
        scrollable: find
            .byWidgetPredicate((w) =>
                w is Scrollable && w.axisDirection == AxisDirection.down)
            .first);
    await tester.ensureVisible(find.text('Save'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save'));
    await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pumpAndSettle();
    // saveWithTimeout's 10 s timer.
    await tester.pump(const Duration(seconds: 11));
    return (await firestore
            .collection(AppConstants.eventsCollection)
            .doc('e1')
            .get())
        .data();
  }

  PetEvent event({String? petId = 'shared', String? assigneeId}) => PetEvent(
        id: 'e1',
        userId: me,
        petId: petId,
        title: 'Vet',
        type: EventType.vet,
        dateTime: DateTime(2030, 1, 1, 9),
        assigneeId: assigneeId,
      );

  testWidgets('shared pet: the field defaults to everyone and lists owners',
      (tester) async {
    await openForm(tester, event());
    expect(find.text('Assign to'), findsOneWidget);
    expect(find.text('All co-owners'), findsOneWidget);

    await tester.tap(find.text('All co-owners'));
    await tester.pumpAndSettle();
    expect(find.text('Me'), findsWidgets);
    expect(find.text('bob@x.pl'), findsWidgets);
  });

  testWidgets('shows the stored assignee', (tester) async {
    await openForm(tester, event(assigneeId: 'bob'));
    expect(find.text('bob@x.pl'), findsOneWidget);
  });

  testWidgets('a co-owner without a known e-mail is "Co-owner"',
      (tester) async {
    await openForm(tester, event(assigneeId: 'bob'), emails: const {});
    expect(find.text('Co-owner'), findsOneWidget);
  });

  testWidgets('an assignee who left the pet shows as everyone',
      (tester) async {
    await openForm(tester, event(assigneeId: 'carol'));
    expect(find.text('All co-owners'), findsOneWidget);
  });

  testWidgets('single-owner pet: no field', (tester) async {
    await openForm(tester, event(petId: 'solo'));
    expect(find.text('Assign to'), findsNothing);
  });

  testWidgets('personal event: no field', (tester) async {
    await openForm(tester, event(petId: null));
    expect(find.text('Assign to'), findsNothing);
  });

  testWidgets('switching to a single-owner pet hides the field',
      (tester) async {
    await openForm(tester, event(assigneeId: 'bob'));
    await tester.tap(find.text('Tom'));
    await tester.pumpAndSettle();
    expect(find.text('Assign to'), findsNothing);
  });

  testWidgets(
      'switching to a shared pet the assignee does not own resets to everyone',
      (tester) async {
    await openForm(tester, event(assigneeId: 'bob'),
        emails: const {me: 'me@x.pl', 'bob': 'bob@x.pl', 'carol': 'carol@x.pl'});
    expect(find.text('bob@x.pl'), findsOneWidget);

    await tester.tap(find.text('Max'));
    await tester.pumpAndSettle();
    // The field stays (Max is shared) but bob isn't Max's owner.
    expect(find.text('Assign to'), findsOneWidget);
    expect(find.text('All co-owners'), findsOneWidget);
    expect(find.text('bob@x.pl'), findsNothing);

    final data = await save(tester);
    expect(data!['petId'], 'other');
    expect(data['assigneeId'], isNull);
  });

  testWidgets('a hidden assignment is saved as everyone', (tester) async {
    // Assigned to me while the pet was shared; the co-owner has left since.
    // The field is hidden, so the assignment must not survive the save – a
    // future co-owner would silently never be reminded.
    await openForm(tester, event(petId: 'solo', assigneeId: me));
    final data = await save(tester);
    expect(data!['assigneeId'], isNull);
  });

  testWidgets('a picked assignee is saved', (tester) async {
    await openForm(tester, event());
    await tester.tap(find.text('All co-owners'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('bob@x.pl').last);
    await tester.pumpAndSettle();
    final data = await save(tester);
    expect(data!['assigneeId'], 'bob');
    expect(data['assignedBy'], me);
  });
}
