// Review tests: edge cases of the auth screens (login / register / verify).
import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:furry_diary/features/auth/data/auth_repository.dart';
import 'package:furry_diary/features/auth/presentation/login_screen.dart';
import 'package:furry_diary/features/auth/presentation/register_screen.dart';
import 'package:furry_diary/features/auth/presentation/verify_email_screen.dart';
import 'package:furry_diary/shared/widgets/gradient_button.dart';

import '../helpers/widget_test_helpers.dart';

const _noConnection = "No internet connection. Try again when you're online.";
const _generic = 'Authentication error. Please try again.';

void main() {
  late MockAuthRepository mockAuth;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    mockAuth = MockAuthRepository();
    stubAuthRepository(mockAuth);
  });

  Widget app(Widget screen) => buildTestApp(
        screen,
        overrides: [authRepositoryProvider.overrideWith((ref) => mockAuth)],
      );

  group('login', () {
    // Passes: "done" unfocuses the field, so a second action can't re-submit
    // while the first sign-in is still running.
    testWidgets('submitting twice from the keyboard signs in only once',
        (tester) async {
      final pending = Completer<UserCredential>();
      when(() => mockAuth.signIn(
            email: any(named: 'email'),
            password: any(named: 'password'),
          )).thenAnswer((_) => pending.future);

      await tester.pumpWidget(app(const LoginScreen()));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextFormField).first, 'a@b.pl');
      await tester.enterText(find.byType(TextFormField).at(1), 'secret');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pump();
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pump();

      pending.completeError(FirebaseAuthException(code: 'wrong-password'));
      await tester.pumpAndSettle();
      verify(() => mockAuth.signIn(
            email: any(named: 'email'),
            password: any(named: 'password'),
          )).called(1);
    });

    // Regression (was a bug): nothing rebuilds the screen when the lockout ends – the button
    // stays disabled until something else calls setState
    testWidgets('the sign-in button re-enables when the lockout expires',
        (tester) async {
      SharedPreferences.setMockInitialValues({
        'auth_failed_attempts': 5,
        'auth_locked_until_ms': DateTime.now()
            .add(const Duration(seconds: 1))
            .millisecondsSinceEpoch,
      });
      await tester.pumpWidget(app(const LoginScreen()));
      await tester.pumpAndSettle();
      GradientButton button() =>
          tester.widget<GradientButton>(find.byType(GradientButton));
      expect(button().onPressed, isNull, reason: 'locked right now');

      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 1300)));
      await tester.pump(const Duration(seconds: 2));

      expect(button().onPressed, isNotNull);
    });

    // Regression (was a bug): Google sign-in errors show the raw "[code] message" / toString()
    // (non-localized, marked "TODO: remove after diagnosis")
    testWidgets('a Google sign-in failure shows a localized message',
        (tester) async {
      when(() => mockAuth.signInWithGoogle()).thenThrow(PlatformException(
          code: 'sign_in_failed', message: 'ApiException: 10'));

      await tester.pumpWidget(app(const LoginScreen()));
      await tester.pumpAndSettle();
      await tester.tap(find.byType(OutlinedButton));
      await tester.pumpAndSettle();

      expect(find.textContaining('ApiException'), findsNothing);
      expect(find.text(_generic), findsOneWidget);
    });
  });

  group('register', () {
    // Regression (was a bug): only FirebaseAuthException is caught – a Firestore failure while
    // creating the profile escapes as an unhandled error with no message
    testWidgets('a profile-write failure after sign-up shows an error',
        (tester) async {
      when(() => mockAuth.register(
            email: any(named: 'email'),
            password: any(named: 'password'),
          )).thenThrow(
          FirebaseException(plugin: 'cloud_firestore', code: 'unavailable'));

      await tester.pumpWidget(app(const RegisterScreen()));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextFormField).first, 'a@b.pl');
      await tester.enterText(find.byType(TextFormField).at(1), 'Password1');
      await tester.enterText(find.byType(TextFormField).at(2), 'Password1');
      await tester.tap(find.text('Create Account').first);
      await tester.pumpAndSettle();

      expect(find.text(_noConnection), findsOneWidget);
    });
  });

  group('verify e-mail', () {
    // Regression (was a bug): _check has try/finally only – a network error is unhandled and
    // the user gets no feedback
    testWidgets('a network error while checking shows "no connection"',
        (tester) async {
      when(() => mockAuth.reloadAndCheckVerified()).thenThrow(
          FirebaseAuthException(code: 'network-request-failed'));

      await tester.pumpWidget(app(const VerifyEmailScreen()));
      await tester.pumpAndSettle();
      await tester.tap(find.text("I've confirmed – continue"));
      await tester.pumpAndSettle();

      expect(find.text(_noConnection), findsOneWidget);
    });
  });
}
