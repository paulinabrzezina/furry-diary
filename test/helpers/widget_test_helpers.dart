import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:mocktail/mocktail.dart';

import 'package:furry_diary/features/auth/data/auth_repository.dart';
import 'package:furry_diary/l10n/app_localizations.dart';

class MockAuthRepository extends Mock implements AuthRepository {}

GoRouter testRouter(Widget screen) => GoRouter(
      initialLocation: '/',
      routes: [
        GoRoute(path: '/', builder: (_, __) => screen),
        GoRoute(path: '/home', builder: (_, __) => const Scaffold(body: Text('home'))),
        GoRoute(path: '/login', builder: (_, __) => const Scaffold(body: Text('login'))),
        GoRoute(path: '/register', builder: (_, __) => const Scaffold(body: Text('register'))),
        GoRoute(path: '/onboarding', builder: (_, __) => const Scaffold(body: Text('onboarding'))),
        GoRoute(path: '/verify-email', builder: (_, __) => const Scaffold(body: Text('verify-email'))),
        GoRoute(path: '/pets/add', builder: (_, __) => const Scaffold(body: Text('pet-add'))),
      ],
    );

Widget buildTestApp(
  Widget screen, {
  List<Override> overrides = const [],
  Locale locale = const Locale('en'),
}) {
  return ProviderScope(
    overrides: overrides,
    child: MaterialApp.router(
      routerConfig: testRouter(screen),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      locale: locale,
    ),
  );
}

// Stubs shared across auth-screen tests.
void stubAuthRepository(MockAuthRepository mock, {User? currentUser}) {
  when(() => mock.currentUser).thenReturn(currentUser);
  when(() => mock.signIn(email: any(named: 'email'), password: any(named: 'password')))
      .thenAnswer((_) async => throw UnimplementedError('stub not set'));
  when(() => mock.register(email: any(named: 'email'), password: any(named: 'password')))
      .thenAnswer((_) async => throw UnimplementedError('stub not set'));
  when(() => mock.sendEmailVerification()).thenAnswer((_) async {});
  when(() => mock.reloadAndCheckVerified()).thenAnswer((_) async => false);
  when(() => mock.signOut()).thenAnswer((_) async {});
  when(() => mock.deleteAccount(password: any(named: 'password')))
      .thenAnswer((_) async {});
  when(() => mock.usesPassword).thenReturn(false);
  when(() => mock.sendPasswordResetEmail(any())).thenAnswer((_) async {});
  when(() => mock.signInWithGoogle()).thenAnswer((_) async => null);
}
