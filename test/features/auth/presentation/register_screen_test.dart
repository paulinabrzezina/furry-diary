import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:furry_diary/features/auth/data/auth_repository.dart';
import 'package:furry_diary/features/auth/presentation/register_screen.dart';

import '../../../helpers/widget_test_helpers.dart';

void main() {
  late MockAuthRepository mockAuth;

  setUp(() {
    mockAuth = MockAuthRepository();
    stubAuthRepository(mockAuth);
  });

  Widget buildRegister() => buildTestApp(
        const RegisterScreen(),
        overrides: [authRepositoryProvider.overrideWith((ref) => mockAuth)],
      );

  // ── rendering ──────────────────────────────────────────────────────────────

  group('rendering', () {
    testWidgets('shows email, password, and confirm password fields',
        (tester) async {
      await tester.pumpWidget(buildRegister());
      await tester.pumpAndSettle();

      expect(find.text('E-mail address'), findsOneWidget);
      expect(find.text('Password'), findsOneWidget);
      expect(find.text('Confirm password'), findsOneWidget);
      expect(find.text('Create Account'), findsWidgets);
    });
  });

  // ── form validation ────────────────────────────────────────────────────────

  group('form validation', () {
    testWidgets('shows email error on empty submit', (tester) async {
      await tester.pumpWidget(buildRegister());
      await tester.pumpAndSettle();

      await tester.tap(find.text('Create Account').first);
      await tester.pump();

      expect(find.text('Invalid e-mail address.'), findsOneWidget);
    });

    testWidgets('shows email error for invalid format', (tester) async {
      await tester.pumpWidget(buildRegister());
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextFormField).first, 'bademail');
      await tester.tap(find.text('Create Account').first);
      await tester.pump();

      expect(find.text('Invalid e-mail address.'), findsOneWidget);
    });

    testWidgets('shows weak password error when password is too short',
        (tester) async {
      await tester.pumpWidget(buildRegister());
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextFormField).first, 'user@test.com');
      await tester.enterText(find.byType(TextFormField).at(1), 'abc1');
      await tester.tap(find.text('Create Account').first);
      await tester.pump();

      expect(find.text('Password must be at least 6 characters.'), findsOneWidget);
    });

    testWidgets('shows weak password error when password has no digit',
        (tester) async {
      await tester.pumpWidget(buildRegister());
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextFormField).first, 'user@test.com');
      await tester.enterText(find.byType(TextFormField).at(1), 'nodigitspassword');
      await tester.tap(find.text('Create Account').first);
      await tester.pump();

      expect(find.text('Password must be at least 6 characters.'), findsOneWidget);
    });

    testWidgets('shows password mismatch error when passwords differ',
        (tester) async {
      await tester.pumpWidget(buildRegister());
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextFormField).first, 'user@test.com');
      await tester.enterText(find.byType(TextFormField).at(1), 'Password1');
      await tester.enterText(find.byType(TextFormField).at(2), 'Different1');
      await tester.tap(find.text('Create Account').first);
      await tester.pump();

      expect(find.text('Passwords do not match.'), findsOneWidget);
    });
  });

  // ── register ───────────────────────────────────────────────────────────────

  group('register', () {
    testWidgets('calls register with email and password on valid form',
        (tester) async {
      // Throw a caught exception so the screen handles it without crashing.
      when(() => mockAuth.register(
                email: 'user@test.com',
                password: 'Password1',
              ))
          .thenThrow(FirebaseAuthException(code: 'unknown'));

      await tester.pumpWidget(buildRegister());
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextFormField).first, 'user@test.com');
      await tester.enterText(find.byType(TextFormField).at(1), 'Password1');
      await tester.enterText(find.byType(TextFormField).at(2), 'Password1');
      await tester.tap(find.text('Create Account').first);
      await tester.pumpAndSettle();

      verify(() => mockAuth.register(
            email: 'user@test.com',
            password: 'Password1',
          )).called(1);
    });

    testWidgets('shows firebase error message on exception', (tester) async {
      when(() => mockAuth.register(
                email: any(named: 'email'),
                password: any(named: 'password'),
              ))
          .thenThrow(FirebaseAuthException(code: 'weak-password'));

      await tester.pumpWidget(buildRegister());
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextFormField).first, 'user@test.com');
      await tester.enterText(find.byType(TextFormField).at(1), 'Password1');
      await tester.enterText(find.byType(TextFormField).at(2), 'Password1');
      await tester.tap(find.text('Create Account').first);
      await tester.pumpAndSettle();

      expect(find.text('Password must be at least 6 characters.'), findsOneWidget);
    });

    testWidgets('shows generic error for unknown firebase code', (tester) async {
      when(() => mockAuth.register(
                email: any(named: 'email'),
                password: any(named: 'password'),
              ))
          .thenThrow(FirebaseAuthException(code: 'unknown'));

      await tester.pumpWidget(buildRegister());
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextFormField).first, 'user@test.com');
      await tester.enterText(find.byType(TextFormField).at(1), 'Password1');
      await tester.enterText(find.byType(TextFormField).at(2), 'Password1');
      await tester.tap(find.text('Create Account').first);
      await tester.pumpAndSettle();

      expect(find.text('Authentication error. Please try again.'), findsOneWidget);
    });
  });
}
