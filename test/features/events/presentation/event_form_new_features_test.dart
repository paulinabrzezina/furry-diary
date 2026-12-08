import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:firebase_auth_mocks/firebase_auth_mocks.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:furry_diary/core/constants/app_constants.dart';
import 'package:furry_diary/core/providers/auth_provider.dart';
import 'package:furry_diary/core/router/app_router.dart';
import 'package:furry_diary/core/services/notification_service.dart';
import 'package:furry_diary/features/events/data/event_providers.dart';
import 'package:furry_diary/features/events/data/event_repository.dart';
import 'package:furry_diary/features/events/domain/event_model.dart';
import 'package:furry_diary/features/events/domain/event_type.dart';
import 'package:furry_diary/features/events/domain/recurrence_config.dart';
import 'package:furry_diary/features/events/presentation/event_detail_screen.dart';
import 'package:furry_diary/features/events/presentation/event_form_screen.dart';
import 'package:furry_diary/features/pets/data/pet_photo_queue.dart';
import 'package:furry_diary/features/pets/data/pet_providers.dart';
import 'package:furry_diary/features/pets/domain/pet_model.dart';
import 'package:furry_diary/features/pets/domain/pet_species.dart';
import 'package:furry_diary/features/clinics/data/clinic_repository.dart';
import 'package:furry_diary/features/clinics/domain/vet_clinic.dart';
import 'package:furry_diary/features/products/data/product_repository.dart';
import 'package:furry_diary/features/products/domain/product_entry.dart';
import 'package:furry_diary/l10n/app_localizations.dart';
import 'package:go_router/go_router.dart';
import 'package:mocktail/mocktail.dart';
import 'package:shared_preferences/shared_preferences.dart';

class MockNotificationService extends Mock implements NotificationService {}

/// No pending photos (the real queue reads files via path_provider).
class _NoPhotoQueue extends PetPhotoQueue {
  @override
  Map<String, String> build() => const {};
}

// The event form's "already done" switch, the vet visit fields, "copy event"
// and the one time picker shared by the form and the event screen.
void main() {
  const me = 'user-1';
  const pet = Pet(
    id: 'solo',
    userId: me,
    name: 'Tom',
    species: PetSpecies.cat,
    ownerIds: [me],
  );

  late FakeFirebaseFirestore firestore;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    firestore = FakeFirebaseFirestore();
    await firestore
        .collection(AppConstants.petsCollection)
        .doc(pet.id)
        .set({'ownerIds': pet.ownerIds, 'name': pet.name, 'userId': me});
  });

  CollectionReference<Map<String, dynamic>> events() =>
      firestore.collection(AppConstants.eventsCollection);

  /// Opens [screen] pushed over a blank home page (so it can pop).
  Future<void> open(WidgetTester tester, Widget Function() screen,
      {PetEvent? stored,
      List<VetClinic> clinics = const [],
      List<ProductEntry> medications = const []}) async {
    if (stored != null) {
      await events().doc(stored.id).set(stored.toFirestore());
    }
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
            onPressed: () => context.push('/screen'),
            child: const Text('home'),
          ),
        ),
      ),
      GoRoute(path: '/screen', builder: (_, __) => screen()),
      GoRoute(
        path: AppRoutes.eventAdd,
        builder: (_, state) =>
            EventFormScreen(copyFrom: state.extra as PetEvent?),
      ),
    ]);
    await tester.pumpWidget(ProviderScope(
      overrides: [
        authUserProvider.overrideWith((ref) => Stream.value(MockUser(uid: me))),
        eventRepositoryProvider.overrideWithValue(repo),
        petsForFormProvider.overrideWith((ref) => Stream.value(const [pet])),
        petPhotoQueueProvider.overrideWith(_NoPhotoQueue.new),
        petOwnerEmailsProvider(pet.id)
            .overrideWith((ref) => Stream.value(const <String, String>{})),
        eventPetProvider(pet.id).overrideWith((ref) => Stream.value(pet)),
        recentEventsProvider.overrideWith((ref) => const AsyncData([])),
        productsByTypeProvider
            .overrideWith((ref, type) => Stream.value(const <ProductEntry>[])),
        vetClinicsProvider.overrideWith((ref) => Stream.value(clinics)),
        sharedMedicationProductsProvider
            .overrideWith((ref) => Stream.value(medications)),
      ],
      child: MaterialApp.router(
        routerConfig: router,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        locale: const Locale('en'),
      ),
    ));
    await tester.tap(find.text('home'));
    await tester.pumpAndSettle();
  }

  Finder formList() => find
      .byWidgetPredicate(
          (w) => w is Scrollable && w.axisDirection == AxisDirection.down)
      .first;

  Future<void> scrollTo(WidgetTester tester, Finder finder) async {
    await tester.scrollUntilVisible(finder, 300, scrollable: formList());
    await tester.pumpAndSettle();
  }

  Future<void> save(WidgetTester tester) async {
    await scrollTo(tester, find.text('Save'));
    await tester.tap(find.text('Save'));
    await tester
        .runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pumpAndSettle();
    // saveWithTimeout's 10 s timer.
    await tester.pump(const Duration(seconds: 11));
  }

  Future<List<Map<String, dynamic>>> savedEvents() async =>
      (await events().get())
          .docs
          .map((d) => {'id': d.id, ...d.data()})
          .toList();

  group('already done', () {
    testWidgets('hides the reminder and saves the event done, now at latest',
        (tester) async {
      await open(tester, () => const EventFormScreen());
      await scrollTo(tester, find.text('Already done'));
      expect(find.text('Reminder'), findsOneWidget);

      await tester.tap(find.text('Already done'));
      await tester.pumpAndSettle();
      expect(find.text('Reminder'), findsNothing);
      expect(find.text('Saved as done at the date and time above.'),
          findsOneWidget);

      final before = DateTime.now();
      await save(tester);
      final saved = (await savedEvents()).single;
      expect(saved['isDone'], isTrue);
      expect(saved['reminderMinutes'], isNull);
      final dateTime = (saved['dateTime'] as Timestamp).toDate();
      // The default (a couple of hours ahead) moved to now.
      expect(dateTime.isAfter(before), isFalse);
      expect(before.difference(dateTime), lessThan(const Duration(minutes: 2)));
      expect((saved['doneAt'] as Timestamp).toDate(), dateTime);
    });

    testWidgets('off again: the reminder is back and the event is pending',
        (tester) async {
      await open(tester, () => const EventFormScreen());
      await scrollTo(tester, find.text('Already done'));
      await tester.tap(find.text('Already done'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Already done'));
      await tester.pumpAndSettle();
      expect(find.text('Reminder'), findsOneWidget);
      expect(find.text('1 hour before'), findsOneWidget);
    });

    testWidgets('not offered when editing', (tester) async {
      await open(
        tester,
        () => EventFormScreen(initialEvent: _event()),
        stored: _event(),
      );
      await scrollTo(tester, find.text('Save'));
      expect(find.text('Already done'), findsNothing);
    });
  });

  group('vet visit details', () {
    testWidgets('shown for a vet visit only', (tester) async {
      await open(tester, () => const EventFormScreen());
      expect(find.text('Reason for the visit'), findsOneWidget);
      expect(find.text('Recommendations'), findsOneWidget);
      await scrollTo(tester, find.text('Medications given'));
      expect(find.text('Medications given'), findsOneWidget);

      await tester.scrollUntilVisible(find.text('Grooming'), -300,
          scrollable: formList());
      await tester.pumpAndSettle();
      await tester.tap(find.text('Grooming'));
      await tester.pumpAndSettle();
      expect(find.text('Reason for the visit'), findsNothing);
      expect(find.text('Recommendations'), findsNothing);
      expect(find.text('Medications given'), findsNothing);
    });

    testWidgets('"medications given" suggests the medication database',
        (tester) async {
      await open(tester, () => const EventFormScreen(), medications: const [
        ProductEntry(id: 'm1', name: 'Bravecto', type: EventType.medication),
        ProductEntry(id: 'm2', name: 'Metacam', type: EventType.medication),
      ]);
      final field = find.widgetWithText(TextFormField, 'Medications given');
      await scrollTo(tester, field);
      await tester.tap(field);
      // A second medication after a dose with a decimal comma.
      await tester.enterText(field, 'Metacam 0,5 ml, bra');
      await tester.pumpAndSettle();
      await tester.tap(find.text('Bravecto'));
      await tester.pumpAndSettle();
      expect(find.text('Metacam 0,5 ml, Bravecto'), findsOneWidget);
    });

    testWidgets('saved with a new visit', (tester) async {
      await open(tester, () => const EventFormScreen());
      await tester.enterText(
          find.widgetWithText(TextFormField, 'Reason for the visit'),
          'Limping');
      await tester.enterText(
          find.widgetWithText(TextFormField, 'Recommendations'), 'Rest');
      await scrollTo(tester, find.text('Medications given'));
      await tester.enterText(
          find.widgetWithText(TextFormField, 'Medications given'), 'Metacam');
      await scrollTo(tester, find.text('Procedures performed'));
      await tester.enterText(
          find.widgetWithText(TextFormField, 'Procedures performed'),
          'Dental cleaning');
      // Done, so no reminder (and no permission check) on save.
      await scrollTo(tester, find.text('Already done'));
      await tester.tap(find.text('Already done'));
      await tester.pumpAndSettle();
      await save(tester);

      final saved = (await savedEvents()).single;
      expect(saved['visitReason'], 'Limping');
      expect(saved['recommendations'], 'Rest');
      expect(saved['medicationsGiven'], 'Metacam');
      expect(saved['proceduresPerformed'], 'Dental cleaning');
    });

    testWidgets('not saved once the type is no longer a vet visit',
        (tester) async {
      final stored = _event(visitReason: 'Limping');
      await open(tester, () => EventFormScreen(initialEvent: stored),
          stored: stored);
      await tester.tap(find.text('Grooming'));
      await tester.pumpAndSettle();
      await save(tester);
      final saved = (await savedEvents()).single;
      expect(saved['type'], 'grooming');
      expect(saved['visitReason'], isNull);
    });

    testWidgets('shown on the event screen with their labels', (tester) async {
      final stored = _event(
          visitReason: 'Limping',
          recommendations: 'Rest',
          medicationsGiven: 'Metacam',
          proceduresPerformed: 'Dental cleaning');
      await open(tester, () => const EventDetailScreen(eventId: 'e1'),
          stored: stored);
      expect(find.text('Reason for the visit'), findsOneWidget);
      expect(find.text('Limping'), findsOneWidget);
      expect(find.text('Recommendations'), findsOneWidget);
      expect(find.text('Rest'), findsOneWidget);
      expect(find.text('Medications given'), findsOneWidget);
      expect(find.text('Metacam'), findsOneWidget);
      expect(find.text('Procedures performed'), findsOneWidget);
      expect(find.text('Dental cleaning'), findsOneWidget);
    });
  });

  group('vet clinic', () {
    const database = [
      VetClinic(
        id: 'c1',
        name: 'Vet Clinic Kowalski',
        street: 'ul. Zwycięstwa 10',
        postalCode: '44-100',
        city: 'Gliwice',
        phone: '600 100 200',
      ),
    ];

    testWidgets('suggests database and remembered clinics, names only',
        (tester) async {
      await firestore.collection(AppConstants.usersCollection).doc(me).set({
        'vetClinics': ['Animal Care', 'vet clinic kowalski'],
      });
      await open(tester, () => const EventFormScreen(), clinics: database);
      await tester.tap(find.widgetWithText(TextFormField, 'Vet clinic'));
      await tester.pumpAndSettle();

      expect(find.text('Vet Clinic Kowalski'), findsOneWidget);
      expect(find.text('Animal Care'), findsOneWidget);
      // The same clinic in another case is listed once, without an address.
      expect(find.text('vet clinic kowalski'), findsNothing);
      expect(find.textContaining('Zwycięstwa'), findsNothing);
      expect(find.textContaining('600'), findsNothing);

      await tester.tap(find.text('Animal Care'));
      await tester.pumpAndSettle();
      await scrollTo(tester, find.text('Already done'));
      await tester.tap(find.text('Already done'));
      await tester.pumpAndSettle();
      await save(tester);
      expect((await savedEvents()).single['clinic'], 'Animal Care');
    });

    testWidgets('a new clinic is remembered for later visits', (tester) async {
      await open(tester, () => const EventFormScreen());
      await tester.enterText(
          find.widgetWithText(TextFormField, 'Vet clinic'), 'New Vet');
      await scrollTo(tester, find.text('Already done'));
      await tester.tap(find.text('Already done'));
      await tester.pumpAndSettle();
      await save(tester);
      final profile = await firestore
          .collection(AppConstants.usersCollection)
          .doc(me)
          .get();
      expect(profile.data()?['vetClinics'], ['New Vet']);
    });

    testWidgets('the event screen shows the address and phone with actions',
        (tester) async {
      final stored = _event().copyWith(clinic: 'Vet Clinic Kowalski');
      await open(tester, () => const EventDetailScreen(eventId: 'e1'),
          stored: stored, clinics: database);
      // No "Vet clinic" label – the name speaks for itself.
      expect(find.text('Vet clinic'), findsNothing);
      expect(find.text('Vet Clinic Kowalski'), findsOneWidget);
      expect(find.text('ul. Zwycięstwa 10, 44-100 Gliwice'), findsOneWidget);
      expect(find.text('600 100 200'), findsOneWidget);
      expect(find.text('Get directions'), findsOneWidget);
      expect(find.text('Call'), findsOneWidget);
    });

    testWidgets('a clinic not in the database has no directions link',
        (tester) async {
      final stored = _event().copyWith(clinic: 'Animal Care');
      await open(tester, () => const EventDetailScreen(eventId: 'e1'),
          stored: stored, clinics: database);
      expect(find.text('Animal Care'), findsOneWidget);
      expect(find.text('Get directions'), findsNothing);
      expect(find.text('Call'), findsNothing);
    });

    test('directions open Google Maps with the address as destination', () {
      final uri = directionsUri('Main St 1, Gliwice');
      expect(uri.host, 'www.google.com');
      expect(uri.path, '/maps/dir/');
      expect(uri.queryParameters,
          {'api': '1', 'destination': 'Main St 1, Gliwice'});
    });
  });

  group('fixed series', () {
    const daily = RecurrenceConfig(
      type: RecurrenceType.fixed,
      interval: 1,
      unit: RecurrenceUnit.days,
    );
    // A daily vet series that started long ago, with its clinic.
    final template = _event(dateTime: DateTime(2025, 1, 1, 8)).copyWith(
      recurrence: daily,
      isTemplate: true,
      clinic: 'Animal Care',
    );

    testWidgets('the form offers the clinic but not one visit\'s outcome',
        (tester) async {
      await open(tester, () => EventFormScreen(initialEvent: template),
          stored: template);
      expect(find.text('Vet clinic'), findsOneWidget);
      expect(find.text('Reason for the visit'), findsNothing);
      expect(find.text('Recommendations'), findsNothing);
      expect(find.text('Medications given'), findsNothing);
    });

    testWidgets('an occurrence shows the clinic but no visit outcome',
        (tester) async {
      final stored = template.copyWith(
          visitReason: 'Limping', medicationsGiven: 'Antibiotic');
      final occurrence = stored.copyWith(
          dateTime: DateTime(2030, 1, 1, 8),
          templateId: stored.id,
          isTemplate: false);
      await open(tester,
          () => EventDetailScreen(eventId: stored.id, event: occurrence),
          stored: stored);
      expect(find.text('Animal Care'), findsOneWidget);
      expect(find.text('Limping'), findsNothing);
      expect(find.text('Antibiotic'), findsNothing);
    });

    testWidgets('a copy with only the time changed starts at the occurrence',
        (tester) async {
      final at = DateTime(2030, 3, 5, 8);
      await open(tester,
          () => EventFormScreen(initialEvent: template, occurrenceAt: at),
          stored: template);
      await scrollTo(tester, find.byIcon(Icons.access_time_outlined));
      await tester.tap(find.byIcon(Icons.access_time_outlined));
      await tester.pumpAndSettle();
      // One hour later on the wheel: 08:00 → 09:00.
      tester
          .widget<CupertinoDatePicker>(find.byType(CupertinoDatePicker))
          .onDateTimeChanged(DateTime(2000, 1, 1, 9));
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();

      expect(find.textContaining('9:00'), findsOneWidget);
      await tester.tap(find.byTooltip('Copy event'));
      await tester.pumpAndSettle();
      // The occurrence's day, the edited time – not the series start.
      await scrollTo(tester, find.textContaining('9:00'));
      expect(find.text('5.03.2030'), findsOneWidget);
      expect(find.text('1.01.2025'), findsNothing);
    });
  });

  group('copy event', () {
    testWidgets('only in the edit form', (tester) async {
      await open(tester, () => const EventFormScreen());
      expect(find.byTooltip('Copy event'), findsNothing);
    });

    testWidgets('opens a prefilled new event and saves it separately',
        (tester) async {
      final stored =
          _event(visitReason: 'Limping', recommendations: 'Rest', notes: 'Calm')
              .copyWith(clinic: 'Animal Care');
      await open(tester, () => EventFormScreen(initialEvent: stored),
          stored: stored);
      expect(find.text('Edit Event'), findsOneWidget);

      await tester.tap(find.byTooltip('Copy event'));
      await tester.pumpAndSettle();
      expect(find.text('New Event'), findsOneWidget);
      expect(find.byTooltip('Copy event'), findsNothing);
      expect(find.text('Checkup'), findsOneWidget);
      expect(find.text('Animal Care'), findsOneWidget);
      // The original visit's outcome is not copied to the new event.
      expect(find.text('Limping'), findsNothing);
      expect(find.text('Rest'), findsNothing);

      await tester.enterText(
          find.widgetWithText(TextFormField, 'Checkup'), 'Follow-up');
      await save(tester);
      // Back on the page that opened the edit form – the copy replaced it.
      expect(find.text('home'), findsOneWidget);

      final saved = await savedEvents();
      expect(saved, hasLength(2));
      final original = saved.singleWhere((e) => e['id'] == 'e1');
      final copy = saved.singleWhere((e) => e['id'] != 'e1');
      expect(original['title'], 'Checkup');
      expect(copy['title'], 'Follow-up');
      expect(copy['petId'], 'solo');
      expect(copy['type'], 'vet');
      expect(copy['clinic'], 'Animal Care');
      expect(copy['visitReason'], isNull);
      expect(copy['recommendations'], isNull);
      expect(copy['notes'], 'Calm');
      expect((copy['dateTime'] as Timestamp).toDate(), stored.dateTime);
      expect(copy['isDone'], isFalse);
    });
  });

  group('time picker', () {
    testWidgets('the form uses the wheel', (tester) async {
      await open(tester, () => const EventFormScreen());
      await scrollTo(tester, find.text('Time'));
      await tester.tap(find.byIcon(Icons.access_time_outlined));
      await tester.pumpAndSettle();
      expect(find.byType(CupertinoDatePicker), findsOneWidget);
      expect(find.byType(TimePickerDialog), findsNothing);
    });

    testWidgets('"done earlier" uses the same wheel as the form',
        (tester) async {
      final stored = _event(dateTime: DateTime(2026, 1, 10, 9));
      await open(tester, () => const EventDetailScreen(eventId: 'e1'),
          stored: stored);
      await tester.tap(find.text('Done earlier – pick the date'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('OK')); // date picker
      await tester.pumpAndSettle();

      expect(find.byType(TimePickerDialog), findsNothing);
      expect(find.byType(CupertinoDatePicker), findsOneWidget);
      await tester.tap(find.text('OK')); // wheel
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 11));

      final saved = (await savedEvents()).single;
      expect(saved['isDone'], isTrue);
      expect((saved['doneAt'] as Timestamp).toDate(), DateTime(2026, 1, 10, 9));
    });

    testWidgets('correcting the completion time uses the wheel too',
        (tester) async {
      final stored = _event(dateTime: DateTime(2026, 1, 10, 9))
          .copyWith(isDone: true, doneAt: DateTime(2026, 1, 10, 12));
      await open(tester, () => const EventDetailScreen(eventId: 'e1'),
          stored: stored);
      await tester.tap(find.byIcon(Icons.check_circle_outline));
      await tester.pumpAndSettle();
      await tester.tap(find.text('OK')); // date picker
      await tester.pumpAndSettle();
      expect(find.byType(TimePickerDialog), findsNothing);
      expect(find.byType(CupertinoDatePicker), findsOneWidget);
    });
  });
}

PetEvent _event({
  DateTime? dateTime,
  String? visitReason,
  String? recommendations,
  String? medicationsGiven,
  String? proceduresPerformed,
  String? notes,
}) =>
    PetEvent(
      id: 'e1',
      userId: 'user-1',
      petId: 'solo',
      title: 'Checkup',
      type: EventType.vet,
      dateTime: dateTime ?? DateTime(2030, 1, 1, 9),
      notes: notes,
      visitReason: visitReason,
      recommendations: recommendations,
      medicationsGiven: medicationsGiven,
      proceduresPerformed: proceduresPerformed,
      viewerIds: const ['user-1'],
    );
