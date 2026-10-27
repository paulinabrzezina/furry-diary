import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:mocktail/mocktail.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:furry_diary/features/admin/data/admin_providers.dart';
import 'package:furry_diary/features/auth/data/auth_repository.dart';
import 'package:furry_diary/features/auth/domain/user_model.dart';
import 'package:furry_diary/features/auth/domain/user_role.dart';
import 'package:furry_diary/features/settings/presentation/settings_screen.dart';
import 'package:furry_diary/core/providers/user_provider.dart';
import 'package:furry_diary/core/router/app_router.dart';
import 'package:furry_diary/l10n/app_localizations.dart';

import '../../../helpers/widget_test_helpers.dart';

// ── Helpers ───────────────────────────────────────────────────────────────────

const _adminUser = AppUser(id: 'uid', email: 'admin@test.com', role: UserRole.admin);
const _regularUser = AppUser(id: 'uid', email: 'user@test.com', role: UserRole.user);

Widget buildSettings({required AppUser? profile}) {
  SharedPreferences.setMockInitialValues({});
  final mockAuth = MockAuthRepository();
  stubAuthRepository(mockAuth);

  return ProviderScope(
    overrides: [
      authRepositoryProvider.overrideWith((ref) => mockAuth),
      currentUserProfileProvider.overrideWith(
        (ref) => Stream.value(profile),
      ),
      privacyPolicyUrlProvider.overrideWith(
        (ref) => Stream.value(null),
      ),
    ],
    child: const MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      locale: Locale('en'),
      home: SettingsScreen(),
    ),
  );
}

// ── Tests ─────────────────────────────────────────────────────────────────────

void main() {
  group('SettingsScreen – admin panel visibility', () {
    testWidgets('shows admin panel tile when user is admin', (tester) async {
      await tester.pumpWidget(buildSettings(profile: _adminUser));
      await tester.pumpAndSettle();

      expect(find.text('Admin Panel'), findsOneWidget);
    });

    testWidgets('hides admin panel tile when user is not admin', (tester) async {
      await tester.pumpWidget(buildSettings(profile: _regularUser));
      await tester.pumpAndSettle();

      expect(find.text('Admin Panel'), findsNothing);
    });

    testWidgets('shows admin panel tile after profile loads (not during loading)',
        (tester) async {
      // Simulate a delayed profile load
      final profileStream = Stream.fromFuture(
        Future.delayed(
          const Duration(milliseconds: 50),
          () => _adminUser,
        ),
      );

      final mockAuth = MockAuthRepository();
      SharedPreferences.setMockInitialValues({});
      stubAuthRepository(mockAuth);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authRepositoryProvider.overrideWith((ref) => mockAuth),
            currentUserProfileProvider.overrideWith((ref) => profileStream),
            privacyPolicyUrlProvider.overrideWith((ref) => Stream.value(null)),
          ],
          child: const MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            locale: Locale('en'),
            home: SettingsScreen(),
          ),
        ),
      );

      // Before profile loads – admin tile must not show
      await tester.pump();
      expect(find.text('Admin Panel'), findsNothing);

      // After profile loads – admin tile must appear
      await tester.pumpAndSettle();
      expect(find.text('Admin Panel'), findsOneWidget);
    });
  });

  group('SettingsScreen – core elements always present', () {
    testWidgets('shows language section for every user', (tester) async {
      await tester.pumpWidget(buildSettings(profile: _regularUser));
      await tester.pumpAndSettle();

      expect(find.text('Language'), findsOneWidget);
      expect(find.text('Polski'), findsOneWidget);
      expect(find.text('English'), findsOneWidget);
    });

    testWidgets('shows logout button for every user', (tester) async {
      await tester.pumpWidget(buildSettings(profile: _regularUser));
      await tester.pumpAndSettle();

      expect(find.text('Sign Out'), findsOneWidget);
    });
  });

  group('SettingsScreen – optional rows', () {
    testWidgets('no empty "More" card when optional rows are hidden',
        (tester) async {
      // Regular user (no admin rows) + no privacy-policy URL configured: the
      // hidden rows used to leave stray separators behind.
      await tester.pumpWidget(buildSettings(profile: _regularUser));
      await tester.pumpAndSettle();

      expect(find.text('More'), findsNothing);
      // Preferences holds the language, theme and Google Calendar rows (no
      // notification plugin in tests) – two separators, no "More" card.
      expect(find.byType(Divider), findsNWidgets(2));
      expect(find.text('Google Calendar'), findsOneWidget);
      expect(find.text('Delete account'), findsOneWidget);
    });

    testWidgets('admin rows appear in the "More" card', (tester) async {
      await tester.pumpWidget(buildSettings(profile: _adminUser));
      await tester.pumpAndSettle();

      expect(find.text('More'), findsOneWidget);
      // Language | Theme | Google Calendar, and Admin Panel | Reset onboarding
      expect(find.byType(Divider), findsNWidgets(3));
    });
  });

  group('SettingsScreen – delete account', () {
    late MockAuthRepository mockAuth;

    Widget buildWithRouter() {
      SharedPreferences.setMockInitialValues({});
      mockAuth = MockAuthRepository();
      stubAuthRepository(mockAuth);
      final router = GoRouter(routes: [
        GoRoute(path: '/', builder: (_, __) => const SettingsScreen()),
        GoRoute(
            path: AppRoutes.login,
            builder: (_, __) => const Scaffold(body: Text('LOGIN'))),
      ]);
      return ProviderScope(
        overrides: [
          authRepositoryProvider.overrideWith((ref) => mockAuth),
          currentUserProfileProvider
              .overrideWith((ref) => Stream.value(_regularUser)),
          privacyPolicyUrlProvider.overrideWith((ref) => Stream.value(null)),
        ],
        child: MaterialApp.router(
          routerConfig: router,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          locale: const Locale('en'),
        ),
      );
    }

    testWidgets('confirming deletes the account and goes to login',
        (tester) async {
      await tester.pumpWidget(buildWithRouter());
      await tester.pumpAndSettle();

      await tester.tap(find.text('Delete account'));
      await tester.pumpAndSettle();
      expect(find.text('Delete your account?'), findsOneWidget);

      await tester.tap(find.text('Delete forever'));
      await tester.pumpAndSettle();

      verify(() => mockAuth.deleteAccount(password: null)).called(1);
      expect(find.text('LOGIN'), findsOneWidget);
      expect(find.text('Your account has been deleted.'), findsOneWidget);
    });

    testWidgets('password accounts confirm with their password',
        (tester) async {
      await tester.pumpWidget(buildWithRouter());
      when(() => mockAuth.usesPassword).thenReturn(true);
      await tester.pumpAndSettle();

      await tester.tap(find.text('Delete account'));
      await tester.pumpAndSettle();
      expect(find.text('Enter your password to confirm.'), findsOneWidget);
      await tester.enterText(find.byType(TextField), 'secret123');
      await tester.tap(find.text('Delete forever'));
      await tester.pumpAndSettle();

      verify(() => mockAuth.deleteAccount(password: 'secret123')).called(1);
    });

    testWidgets('cancelling does nothing', (tester) async {
      await tester.pumpWidget(buildWithRouter());
      await tester.pumpAndSettle();

      await tester.tap(find.text('Delete account'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();

      verifyNever(() => mockAuth.deleteAccount(password: any(named: 'password')));
      expect(find.text('Delete account'), findsOneWidget);
    });

    testWidgets('a failure shows an error and keeps the user on settings',
        (tester) async {
      await tester.pumpWidget(buildWithRouter());
      when(() => mockAuth.deleteAccount(password: any(named: 'password')))
          .thenAnswer((_) async => throw Exception('unavailable'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Delete account'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Delete forever'));
      await tester.pumpAndSettle();

      expect(find.text('LOGIN'), findsNothing);
      expect(find.text('An error occurred'), findsOneWidget);
    });
  });
}
