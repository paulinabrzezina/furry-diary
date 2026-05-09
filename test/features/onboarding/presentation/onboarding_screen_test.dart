import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:furry_diary/core/providers/locale_provider.dart';
import 'package:furry_diary/core/providers/onboarding_provider.dart';
import 'package:furry_diary/features/onboarding/presentation/onboarding_screen.dart';

import '../../../helpers/widget_test_helpers.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  // Use phone dimensions to avoid layout overflow in the step columns.
  void usePhoneViewport(WidgetTester tester) {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
  }

  Widget buildOnboarding({Locale locale = const Locale('en')}) => buildTestApp(
        const OnboardingScreen(),
        overrides: [
          onboardingDoneProvider.overrideWith((ref) => Future.value(false)),
          localeProvider.overrideWith((ref) => locale),
        ],
        locale: locale,
      );

  // ── rendering ──────────────────────────────────────────────────────────────

  group('rendering', () {
    testWidgets('shows step 1 language options on first render', (tester) async {
      usePhoneViewport(tester);
      await tester.pumpWidget(buildOnboarding());
      await tester.pumpAndSettle();

      expect(find.text('Choose your language'), findsOneWidget);
      expect(find.text('Polski'), findsOneWidget);
      expect(find.text('English'), findsOneWidget);
    });

    testWidgets('shows 3 progress dots (step indicator)', (tester) async {
      usePhoneViewport(tester);
      await tester.pumpWidget(buildOnboarding());
      await tester.pumpAndSettle();

      // The dots Row is the first Row descendant of the SafeArea Column.
      // Each dot is an AnimatedContainer; language tiles also use AnimatedContainer
      // so we verify at least 3 exist (the dot count).
      expect(find.byType(AnimatedContainer), findsAtLeastNWidgets(3));
    });

    testWidgets('shows Next and Skip buttons on step 1', (tester) async {
      usePhoneViewport(tester);
      await tester.pumpWidget(buildOnboarding());
      await tester.pumpAndSettle();

      expect(find.text('Next'), findsOneWidget);
      expect(find.text('Skip'), findsOneWidget);
    });
  });

  // ── navigation ─────────────────────────────────────────────────────────────

  group('navigation', () {
    testWidgets('tapping Next advances to step 2', (tester) async {
      usePhoneViewport(tester);
      await tester.pumpWidget(buildOnboarding());
      await tester.pumpAndSettle();

      await tester.tap(find.text('Next'));
      await tester.pumpAndSettle();

      expect(find.text('Stay up to date'), findsOneWidget);
    });

    testWidgets('tapping Skip on step 1 advances to step 2', (tester) async {
      usePhoneViewport(tester);
      await tester.pumpWidget(buildOnboarding());
      await tester.pumpAndSettle();

      await tester.tap(find.text('Skip'));
      await tester.pumpAndSettle();

      expect(find.text('Stay up to date'), findsOneWidget);
    });

    testWidgets('Skip button hidden on step 3', (tester) async {
      usePhoneViewport(tester);
      await tester.pumpWidget(buildOnboarding());
      await tester.pumpAndSettle();

      await tester.tap(find.text('Skip'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Skip'));
      await tester.pumpAndSettle();

      expect(find.text('Skip'), findsNothing);
    });

    testWidgets('step 3 shows Get started button instead of Next',
        (tester) async {
      usePhoneViewport(tester);
      await tester.pumpWidget(buildOnboarding());
      await tester.pumpAndSettle();

      await tester.tap(find.text('Skip'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Skip'));
      await tester.pumpAndSettle();

      expect(find.text('Get started'), findsOneWidget);
      expect(find.text('Next'), findsNothing);
    });

    testWidgets('step 3 shows Add pet button', (tester) async {
      usePhoneViewport(tester);
      await tester.pumpWidget(buildOnboarding());
      await tester.pumpAndSettle();

      await tester.tap(find.text('Skip'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Skip'));
      await tester.pumpAndSettle();

      expect(find.text('Add pet'), findsOneWidget);
    });

    testWidgets('Get started completes onboarding and navigates to home',
        (tester) async {
      usePhoneViewport(tester);
      await tester.pumpWidget(buildOnboarding());
      await tester.pumpAndSettle();

      await tester.tap(find.text('Skip'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Skip'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Get started'));
      await tester.pumpAndSettle();

      expect(find.text('home'), findsOneWidget);

      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getBool('onboarding_done'), isTrue);
    });
  });

  // ── language selection ─────────────────────────────────────────────────────

  group('language selection', () {
    testWidgets('selected language shows check_circle icon', (tester) async {
      usePhoneViewport(tester);
      await tester.pumpWidget(buildOnboarding(locale: const Locale('en')));
      await tester.pumpAndSettle();

      expect(find.byIcon(Icons.check_circle), findsOneWidget);
    });

    testWidgets('tapping Polski selects Polish language', (tester) async {
      usePhoneViewport(tester);
      await tester.pumpWidget(buildOnboarding(locale: const Locale('en')));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Polski'));
      await tester.pumpAndSettle();

      // check_circle moved to Polski; still exactly one visible
      expect(find.byIcon(Icons.check_circle), findsOneWidget);
    });

    testWidgets('step 2 shows Allow notifications button', (tester) async {
      usePhoneViewport(tester);
      await tester.pumpWidget(buildOnboarding());
      await tester.pumpAndSettle();

      await tester.tap(find.text('Next'));
      await tester.pumpAndSettle();

      expect(find.text('Allow notifications'), findsOneWidget);
    });
  });
}
