import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:furry_diary/features/auth/data/auth_repository.dart';
import 'package:furry_diary/features/auth/presentation/login_screen.dart';

import '../../../helpers/widget_test_helpers.dart';

void main() {
  late MockAuthRepository mockAuth;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    mockAuth = MockAuthRepository();
    stubAuthRepository(mockAuth);
  });

  Widget buildLogin() => buildTestApp(
        const LoginScreen(),
        overrides: [authRepositoryProvider.overrideWith((ref) => mockAuth)],
      );

  // ── rendering ──────────────────────────────────────────────────────────────

  group('rendering', () {
    testWidgets('shows email field, password field, and sign-in button',
        (tester) async {
      await tester.pumpWidget(buildLogin());
      await tester.pumpAndSettle();

      expect(find.text('E-mail address'), findsOneWidget);
      expect(find.text('Password'), findsOneWidget);
      expect(find.text('Sign In'), findsWidgets);
    });

    testWidgets('shows forgot password and register link', (tester) async {
      await tester.pumpWidget(buildLogin());
      await tester.pumpAndSettle();

      expect(find.text('Forgot password?'), findsOneWidget);
      expect(find.text('Sign up'), findsOneWidget);
    });
  });

  // ── form validation ────────────────────────────────────────────────────────

  group('form validation', () {
    testWidgets('shows email error on empty submit', (tester) async {
      await tester.pumpWidget(buildLogin());
      await tester.pumpAndSettle();

      await tester.tap(find.text('Sign In').first);
      await tester.pump();

      expect(find.text('Invalid e-mail address.'), findsOneWidget);
    });

    testWidgets('shows email error for invalid format', (tester) async {
      await tester.pumpWidget(buildLogin());
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextFormField).first, 'notanemail');
      await tester.tap(find.text('Sign In').first);
      await tester.pump();

      expect(find.text('Invalid e-mail address.'), findsOneWidget);
    });

    testWidgets('shows password error when password is empty', (tester) async {
      await tester.pumpWidget(buildLogin());
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextFormField).first, 'user@test.com');
      await tester.tap(find.text('Sign In').first);
      await tester.pump();

      expect(find.text('Password must be at least 6 characters.'), findsOneWidget);
    });
  });

  // ── password visibility ────────────────────────────────────────────────────

  group('password visibility', () {
    testWidgets('toggles password obscure text', (tester) async {
      await tester.pumpWidget(buildLogin());
      await tester.pumpAndSettle();

      // Password field starts obscured
      final passwordField = tester.widget<EditableText>(
        find.descendant(
          of: find.byType(TextFormField).at(1),
          matching: find.byType(EditableText),
        ),
      );
      expect(passwordField.obscureText, isTrue);

      // Tap the visibility toggle icon
      await tester.tap(find.byIcon(Icons.visibility_outlined));
      await tester.pump();

      final afterToggle = tester.widget<EditableText>(
        find.descendant(
          of: find.byType(TextFormField).at(1),
          matching: find.byType(EditableText),
        ),
      );
      expect(afterToggle.obscureText, isFalse);
    });
  });

  // ── signIn ─────────────────────────────────────────────────────────────────

  group('signIn', () {
    testWidgets('calls signIn with email and password on valid form',
        (tester) async {
      // Throw a caught exception so the screen handles it without crashing.
      when(() => mockAuth.signIn(
            email: 'user@test.com',
            password: 'secret',
          )).thenThrow(FirebaseAuthException(code: 'wrong-password'));

      await tester.pumpWidget(buildLogin());
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextFormField).first, 'user@test.com');
      await tester.enterText(find.byType(TextFormField).at(1), 'secret');
      await tester.tap(find.text('Sign In').first);
      await tester.pumpAndSettle();

      verify(() => mockAuth.signIn(email: 'user@test.com', password: 'secret'))
          .called(1);
    });

    testWidgets('shows invalid credentials error on FirebaseAuthException',
        (tester) async {
      when(() => mockAuth.signIn(
                email: any(named: 'email'),
                password: any(named: 'password'),
              ))
          .thenThrow(FirebaseAuthException(code: 'wrong-password'));

      await tester.pumpWidget(buildLogin());
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextFormField).first, 'user@test.com');
      await tester.enterText(find.byType(TextFormField).at(1), 'secret');
      await tester.tap(find.text('Sign In').first);
      await tester.pumpAndSettle();

      expect(find.text('Invalid e-mail or password.'), findsOneWidget);
    });

    testWidgets('shows generic error on unknown exception', (tester) async {
      when(() => mockAuth.signIn(
                email: any(named: 'email'),
                password: any(named: 'password'),
              ))
          .thenThrow(Exception('network failure'));

      await tester.pumpWidget(buildLogin());
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextFormField).first, 'user@test.com');
      await tester.enterText(find.byType(TextFormField).at(1), 'secret');
      await tester.tap(find.text('Sign In').first);
      await tester.pumpAndSettle();

      expect(find.text('Authentication error. Please try again.'), findsOneWidget);
    });
  });

  // ── password reset ─────────────────────────────────────────────────────────

  group('password reset', () {
    Future<void> sendReset(WidgetTester tester) async {
      await tester.pumpWidget(buildLogin());
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextFormField).first, 'user@test.com');
      await tester.tap(find.text('Forgot password?'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Send link'));
      await tester.pumpAndSettle();
    }

    testWidgets('closes the dialog and confirms on success', (tester) async {
      await sendReset(tester);

      verify(() => mockAuth.sendPasswordResetEmail('user@test.com')).called(1);
      expect(find.text('Send link'), findsNothing);
      expect(find.text('Password reset e-mail sent.'), findsOneWidget);
    });

    testWidgets('shows an error and keeps the dialog on an internal error',
        (tester) async {
      // Seen in Crashlytics: an uncaught internal error crashed the app.
      when(() => mockAuth.sendPasswordResetEmail(any())).thenThrow(
          FirebaseAuthException(
              code: 'unknown', message: 'An internal error has occurred.'));

      await sendReset(tester);

      expect(tester.takeException(), isNull);
      expect(find.text('An error occurred'), findsOneWidget);
      expect(find.text('Send link'), findsOneWidget);
    });

    testWidgets('shows "no connection" when offline', (tester) async {
      when(() => mockAuth.sendPasswordResetEmail(any())).thenThrow(
          FirebaseAuthException(code: 'network-request-failed'));

      await sendReset(tester);

      expect(find.text("No internet connection. Try again when you're online."),
          findsOneWidget);
    });

    testWidgets('treats an unknown account as sent', (tester) async {
      when(() => mockAuth.sendPasswordResetEmail(any()))
          .thenThrow(FirebaseAuthException(code: 'user-not-found'));

      await sendReset(tester);

      expect(find.text('Password reset e-mail sent.'), findsOneWidget);
    });
  });
}
