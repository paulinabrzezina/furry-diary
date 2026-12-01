import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:furry_diary/core/constants/app_constants.dart';
import 'package:furry_diary/core/providers/user_provider.dart';
import 'package:furry_diary/features/auth/domain/user_model.dart';
import 'package:furry_diary/features/auth/domain/user_role.dart';
import 'package:furry_diary/features/clinics/data/clinic_repository.dart';
import 'package:furry_diary/features/clinics/domain/vet_clinic.dart';
import 'package:furry_diary/features/clinics/presentation/clinics_admin_screen.dart';
import 'package:furry_diary/l10n/app_localizations.dart';
import 'package:furry_diary/shared/widgets/error_view.dart';

// Admin panel → "Vet clinics": its own screen (not a products tab), a wide
// dialog with name, street, postal code, city and phone.
void main() {
  late FakeFirebaseFirestore firestore;

  setUp(() => firestore = FakeFirebaseFirestore());

  Future<void> open(WidgetTester tester,
      {UserRole role = UserRole.admin,
      Stream<List<VetClinic>>? clinics}) async {
    final repo = ClinicRepository(firestore: firestore);
    await tester.pumpWidget(ProviderScope(
      overrides: [
        currentUserProfileProvider.overrideWith((ref) => Stream.value(AppUser(
              id: 'admin',
              email: 'admin@x.pl',
              role: role,
              createdAt: DateTime(2026),
            ))),
        clinicRepositoryProvider.overrideWithValue(repo),
        vetClinicsProvider.overrideWith((ref) => clinics ?? repo.watchAll()),
      ],
      child: const MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        locale: Locale('en'),
        home: ClinicsAdminScreen(),
      ),
    ));
    await tester.pumpAndSettle();
  }

  Future<List<Map<String, dynamic>>> stored() async =>
      (await firestore.collection(AppConstants.clinicsCollection).get())
          .docs
          .map((d) => d.data())
          .toList();

  testWidgets('adds a clinic with its address and phone', (tester) async {
    await open(tester);
    expect(find.text('Vet clinics'), findsOneWidget);
    expect(find.text('No clinics'), findsOneWidget);

    await tester.tap(find.byType(FloatingActionButton));
    await tester.pumpAndSettle();
    expect(find.text('Add clinic'), findsOneWidget);
    await tester.enterText(
        find.widgetWithText(TextField, 'Clinic name'), 'Animal Care');
    await tester.enterText(
        find.widgetWithText(TextField, 'Street and house number'),
        'Zwycięstwa 10');
    await tester.enterText(find.widgetWithText(TextField, 'Postcode'), '44100');
    await tester.enterText(find.widgetWithText(TextField, 'City'), 'Gliwice');
    await tester.enterText(
        find.widgetWithText(TextField, 'Phone'), '600100200');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();

    final data = (await stored()).single;
    expect(data['name'], 'Animal Care');
    expect(data['street'], 'ul. Zwycięstwa 10');
    expect(data['postalCode'], '44-100');
    expect(data['city'], 'Gliwice');
    expect(data['phone'], '600 100 200');

    // Listed with the address and phone below the name.
    expect(find.text('Animal Care'), findsOneWidget);
    expect(find.text('ul. Zwycięstwa 10, 44-100 Gliwice\n600 100 200'),
        findsOneWidget);
    // saveWithTimeout's 10 s timer.
    await tester.pump(const Duration(seconds: 11));
  });

  testWidgets('the dialog uses almost the whole screen width', (tester) async {
    await open(tester);
    await tester.tap(find.byType(FloatingActionButton));
    await tester.pumpAndSettle();
    final screen = tester.getSize(find.byType(Scaffold).first).width;
    final city = tester.getSize(find.widgetWithText(TextField, 'City')).width;
    final name =
        tester.getSize(find.widgetWithText(TextField, 'Clinic name')).width;
    expect(name, greaterThan(screen - 100));
    // The postal code is just wide enough for 00-000; the city gets the rest.
    final postal =
        tester.getSize(find.widgetWithText(TextField, 'Postcode')).width;
    expect(postal, lessThan(110));
    expect(city, greaterThan(name - postal - 20));
  });

  testWidgets('a malformed postal code or phone blocks saving', (tester) async {
    await open(tester);
    await tester.tap(find.byType(FloatingActionButton));
    await tester.pumpAndSettle();
    await tester.enterText(
        find.widgetWithText(TextField, 'Clinic name'), 'Animal Care');
    await tester.enterText(find.widgetWithText(TextField, 'Postcode'), '4410');
    await tester.pumpAndSettle();
    expect(find.text('Format 00-000'), findsOneWidget);
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(find.text('Add clinic'), findsOneWidget); // still open

    await tester.enterText(
        find.widgetWithText(TextField, 'Postcode'), '44-100');
    await tester.enterText(find.widgetWithText(TextField, 'Phone'), '12345');
    await tester.pumpAndSettle();
    expect(find.text('Format 00-000'), findsNothing);
    expect(find.text('Invalid number'), findsOneWidget);
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(find.text('Add clinic'), findsOneWidget);
    expect(await stored(), isEmpty);
  });

  testWidgets('the postal code takes only digits and a dash, 6 at most',
      (tester) async {
    await open(tester);
    await tester.tap(find.byType(FloatingActionButton));
    await tester.pumpAndSettle();
    await tester.enterText(
        find.widgetWithText(TextField, 'Postcode'), 'a44-1000x');
    await tester.pumpAndSettle();
    expect(find.text('44-100'), findsOneWidget);
  });

  // The numeric keyboard often has no dash – it goes in by itself.
  group('PostalCodeInputFormatter', () {
    const formatter = PostalCodeInputFormatter();
    TextEditingValue type(String old, String text, [int? cursor]) =>
        formatter.formatEditUpdate(
          TextEditingValue(text: old),
          TextEditingValue(
            text: text,
            selection: TextSelection.collapsed(offset: cursor ?? text.length),
          ),
        );

    test('inserts the dash after the second digit', () {
      expect(type('', '4').text, '4');
      expect(type('4', '44').text, '44');
      expect(type('44', '441').text, '44-1');
      expect(type('44-10', '44-100').text, '44-100');
      expect(type('44-100', '44-1001').text, '44-100');
      expect(type('', '44100').text, '44-100');
    });

    test('deleting the digit after the dash drops the dash too', () {
      expect(type('44-1', '44-').text, '44');
    });

    test('keeps the cursor after the same digit', () {
      // "44-100" → digit inserted before "100": "449100" cursor after 9
      final v = type('44-100', '44-9100', 4);
      expect(v.text, '44-910');
      expect(v.selection.extentOffset, 4);
    });
  });

  testWidgets('the name keeps at most 100 characters', (tester) async {
    await open(tester);
    await tester.tap(find.byType(FloatingActionButton));
    await tester.pumpAndSettle();
    await tester.enterText(
        find.widgetWithText(TextField, 'Clinic name'), 'x' * 120);
    await tester.pumpAndSettle();
    expect(find.text('x' * 100), findsOneWidget);
  });

  testWidgets('a duplicate name is rejected', (tester) async {
    await ClinicRepository(firestore: firestore)
        .addClinic(const VetClinic(id: '', name: 'Animal Care'));
    await open(tester);
    await tester.tap(find.byType(FloatingActionButton));
    await tester.pumpAndSettle();
    await tester.enterText(
        find.widgetWithText(TextField, 'Clinic name'), ' animal  care');
    await tester.pumpAndSettle();
    expect(find.text('This clinic already exists'), findsOneWidget);
  });

  testWidgets('a failed read is an error, not an empty database',
      (tester) async {
    await open(tester, clinics: Stream.error(Exception('permission-denied')));
    expect(find.text('No clinics'), findsNothing);
    expect(find.byType(ErrorView), findsOneWidget);
  });

  testWidgets('deletes a clinic after confirming', (tester) async {
    await ClinicRepository(firestore: firestore)
        .addClinic(const VetClinic(id: '', name: 'Animal Care'));
    await open(tester);
    await tester.tap(find.byTooltip('Delete'));
    await tester.pumpAndSettle();
    expect(find.text('Delete clinic?'), findsOneWidget);
    expect(find.text('"Animal Care"'), findsOneWidget);
    await tester.tap(find.text('Delete').last); // the dialog's button
    await tester.pumpAndSettle();
    expect(await stored(), isEmpty);
    expect(find.text('No clinics'), findsOneWidget);
    await tester.pump(const Duration(seconds: 11));
  });

  testWidgets('not for a non-admin', (tester) async {
    await open(tester, role: UserRole.user);
    expect(find.byIcon(Icons.lock_outline), findsOneWidget);
    expect(find.byType(FloatingActionButton), findsNothing);
  });
}
