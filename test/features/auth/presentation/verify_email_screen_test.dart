import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:furry_diary/features/auth/data/auth_repository.dart';
import 'package:furry_diary/features/auth/presentation/verify_email_screen.dart';

import '../../../helpers/widget_test_helpers.dart';

void main() {
  late MockAuthRepository mockAuth;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    mockAuth = MockAuthRepository();
    stubAuthRepository(mockAuth);
  });

  Widget buildVerify() => buildTestApp(
        const VerifyEmailScreen(),
        overrides: [authRepositoryProvider.overrideWith((ref) => mockAuth)],
      );

  // ── rendering ──────────────────────────────────────────────────────────────

  group('rendering', () {
    testWidgets('shows check, resend, and logout buttons', (tester) async {
      await tester.pumpWidget(buildVerify());
      await tester.pumpAndSettle();

      expect(find.text("I've confirmed – continue"), findsOneWidget);
      expect(find.text('Resend e-mail'), findsOneWidget);
      expect(find.text('Use a different account'), findsOneWidget);
    });

    testWidgets('shows verification body text', (tester) async {
      await tester.pumpWidget(buildVerify());
      await tester.pumpAndSettle();

      expect(find.textContaining('verification link'), findsOneWidget);
    });
  });

  // ── initState ──────────────────────────────────────────────────────────────

  group('initState', () {
    testWidgets('sends verification email on mount', (tester) async {
      await tester.pumpWidget(buildVerify());
      await tester.pumpAndSettle();

      verify(() => mockAuth.sendEmailVerification()).called(1);
    });

    testWidgets('does not send again when reopened within an hour',
        (tester) async {
      // Every cold start of an unverified user sent one – Firebase then
      // answered too-many-requests, also to "Send again".
      await tester.pumpWidget(buildVerify());
      await tester.pumpAndSettle();
      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(buildVerify());
      await tester.pumpAndSettle();

      verify(() => mockAuth.sendEmailVerification()).called(1);
    });
  });

  // ── check ──────────────────────────────────────────────────────────────────

  group('check', () {
    testWidgets('shows not-verified message when email is not confirmed',
        (tester) async {
      when(() => mockAuth.reloadAndCheckVerified()).thenAnswer((_) async => false);

      await tester.pumpWidget(buildVerify());
      await tester.pumpAndSettle();

      await tester.tap(find.text("I've confirmed – continue"));
      await tester.pumpAndSettle();

      expect(find.text('Your e-mail has not been confirmed yet.'), findsOneWidget);
    });

    testWidgets('navigates to home when email is confirmed', (tester) async {
      when(() => mockAuth.reloadAndCheckVerified()).thenAnswer((_) async => true);

      await tester.pumpWidget(buildVerify());
      await tester.pumpAndSettle();

      await tester.tap(find.text("I've confirmed – continue"));
      await tester.pumpAndSettle();

      expect(find.text('home'), findsOneWidget);
    });
  });

  // ── resend ─────────────────────────────────────────────────────────────────

  group('resend', () {
    testWidgets('calls sendEmailVerification and shows success message',
        (tester) async {
      await tester.pumpWidget(buildVerify());
      await tester.pumpAndSettle();

      // Clear initial invocation count
      clearInteractions(mockAuth);
      when(() => mockAuth.sendEmailVerification()).thenAnswer((_) async {});

      await tester.tap(find.text('Resend e-mail'));
      await tester.pumpAndSettle();

      verify(() => mockAuth.sendEmailVerification()).called(1);
      expect(find.text('E-mail sent!'), findsOneWidget);
    });
  });

  // ── logout ─────────────────────────────────────────────────────────────────

  group('logout', () {
    testWidgets('calls signOut and navigates to login', (tester) async {
      await tester.pumpWidget(buildVerify());
      await tester.pumpAndSettle();

      await tester.tap(find.text('Use a different account'));
      await tester.pumpAndSettle();

      verify(() => mockAuth.signOut()).called(1);
      expect(find.text('login'), findsOneWidget);
    });
  });
}
