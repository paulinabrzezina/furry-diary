import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../providers/onboarding_provider.dart';
import '../providers/user_provider.dart';
import '../utils/date_utils.dart';
import '../../features/events/data/event_repository.dart';
import '../../features/pets/data/pet_repository.dart';
import '../../features/admin/presentation/admin_screen.dart';
import '../../features/admin/presentation/products_admin_screen.dart';
import '../../features/auth/presentation/login_screen.dart';
import '../../features/auth/presentation/verify_email_screen.dart';
import '../../features/onboarding/presentation/onboarding_screen.dart';
import '../../features/splash/presentation/splash_screen.dart';
import '../../features/auth/presentation/register_screen.dart';
import '../../features/events/domain/event_model.dart';
import '../../features/events/presentation/calendar_screen.dart';
import '../../features/events/presentation/event_detail_screen.dart';
import '../../features/events/presentation/event_form_screen.dart';
import '../../features/home/presentation/home_screen.dart';
import '../../features/pets/presentation/chip_scanner_screen.dart';
import '../../features/pets/presentation/pet_detail_screen.dart';
import '../../features/pets/presentation/pet_form_screen.dart';
import '../../features/pets/presentation/pets_list_screen.dart';
import '../../features/settings/presentation/settings_screen.dart';
import '../widgets/main_shell.dart';

part 'app_router.g.dart';

// Ścieżki aplikacji
abstract final class AppRoutes {
  static const home = '/home';
  static const login = '/login';
  static const register = '/register';
  static const onboarding = '/onboarding';
  static const verifyEmail = '/verify-email';
  static const petsList = '/pets';
  static const petAdd = '/pets/add';
  static const petDetail = '/pets/:petId';
  static const petEdit = '/pets/:petId/edit';
  static const chipScanner = '/chip-scanner';
  static const calendar = '/calendar';
  static const eventAdd = '/events/add';
  static const eventDetail = '/events/:eventId';
  static const eventEdit = '/events/:eventId/edit';
  static const settings = '/settings';
  static const admin = '/admin';
  static const adminProducts = '/admin/products';
  static const splash = '/splash';
}

/// Czysta animacja slide z prawej + fade — bez nakładania ekranów.
Page<T> _slidePage<T>(LocalKey key, Widget child) => CustomTransitionPage<T>(
      key: key,
      child: child,
      transitionDuration: const Duration(milliseconds: 280),
      reverseTransitionDuration: const Duration(milliseconds: 220),
      transitionsBuilder: (context, animation, secondaryAnimation, child) {
        final slide = Tween<Offset>(
          begin: const Offset(1.0, 0.0),
          end: Offset.zero,
        ).animate(CurvedAnimation(
          parent: animation,
          curve: Curves.easeOutCubic,
          reverseCurve: Curves.easeInCubic,
        ));

        final fade = Tween<double>(begin: 0.0, end: 1.0).animate(
          CurvedAnimation(
            parent: animation,
            curve: const Interval(0.0, 0.6, curve: Curves.easeOut),
          ),
        );

        return FadeTransition(
          opacity: fade,
          child: SlideTransition(position: slide, child: child),
        );
      },
    );

class _RouterNotifier extends ChangeNotifier {
  _RouterNotifier(Ref ref) {
    ref.listen(_authStateProvider, (_, __) => notifyListeners());
    ref.listen(_splashDoneProvider, (prev, next) {
      if (prev != next) notifyListeners();
    });
    ref.listen(currentUserProfileProvider, (_, __) => notifyListeners());
    ref.listen(onboardingDoneProvider, (_, __) => notifyListeners());
  }
}

@riverpod
// ignore: deprecated_member_use_from_same_package
GoRouter appRouter(AppRouterRef ref) {
  final notifier = _RouterNotifier(ref);
  ref.onDispose(notifier.dispose);

  return GoRouter(
    initialLocation: AppRoutes.splash,
    refreshListenable: notifier,
    redirect: (context, state) {
      final isSplash = state.matchedLocation == AppRoutes.splash;

      if (!ref.read(_splashDoneProvider)) return isSplash ? null : AppRoutes.splash;

      final authState = ref.read(_authStateProvider);
      final isLoggedIn = authState.valueOrNull != null;
      final isAuthRoute = state.matchedLocation == AppRoutes.login ||
          state.matchedLocation == AppRoutes.register;

      final onboardingDone = ref.read(onboardingDoneProvider).valueOrNull ?? true;
      final isOnboardingRoute = state.matchedLocation == AppRoutes.onboarding;
      final isVerifyRoute = state.matchedLocation == AppRoutes.verifyEmail;

      // Weryfikacja e-mail: sprawdzamy bezpośrednio currentUser (świeże po reload()),
      // a nie wartość ze streamu, żeby poprawnie reagować po user.reload().
      final currentUser = FirebaseAuth.instance.currentUser;
      final isEmailProvider =
          currentUser?.providerData.any((p) => p.providerId == 'password') ?? false;
      final emailVerified = currentUser?.emailVerified ?? true;
      final needsVerification = isLoggedIn && isEmailProvider && !emailVerified;

      if (isSplash) {
        if (!isLoggedIn) return AppRoutes.login;
        if (needsVerification) return AppRoutes.verifyEmail;
        return onboardingDone ? AppRoutes.home : AppRoutes.onboarding;
      }
      if (!isLoggedIn && !isAuthRoute) return AppRoutes.login;
      if (isLoggedIn && isAuthRoute) {
        if (needsVerification) return AppRoutes.verifyEmail;
        return onboardingDone ? AppRoutes.home : AppRoutes.onboarding;
      }
      if (needsVerification && !isVerifyRoute) return AppRoutes.verifyEmail;
      if (!needsVerification && isVerifyRoute) {
        return onboardingDone ? AppRoutes.home : AppRoutes.onboarding;
      }
      if (isLoggedIn && !onboardingDone && !isOnboardingRoute && !isVerifyRoute) return AppRoutes.onboarding;
      if (isLoggedIn && onboardingDone && isOnboardingRoute) return AppRoutes.home;

      // Trasy admina — dostępne tylko dla użytkowników z rolą admin
      final isAdminRoute = state.matchedLocation.startsWith(AppRoutes.admin);
      if (isAdminRoute) {
        final profile = ref.read(currentUserProfileProvider).valueOrNull;
        if (profile == null || !profile.isAdmin) return AppRoutes.home;
      }

      return null;
    },
    routes: [
      // Splash
      GoRoute(
        path: AppRoutes.splash,
        builder: (_, __) => const SplashScreen(),
      ),

      // Auth
      GoRoute(
        path: AppRoutes.login,
        pageBuilder: (_, state) => _slidePage(state.pageKey, const LoginScreen()),
      ),
      GoRoute(
        path: AppRoutes.register,
        pageBuilder: (_, state) => _slidePage(state.pageKey, const RegisterScreen()),
      ),

      // Onboarding
      GoRoute(
        path: AppRoutes.onboarding,
        pageBuilder: (_, state) => _slidePage(state.pageKey, const OnboardingScreen()),
      ),

      // Weryfikacja e-mail
      GoRoute(
        path: AppRoutes.verifyEmail,
        pageBuilder: (_, state) => _slidePage(state.pageKey, const VerifyEmailScreen()),
      ),

      // Shell z bottom nav bar
      ShellRoute(
        builder: (context, state, child) => MainShell(child: child),
        routes: [
          GoRoute(
            path: AppRoutes.home,
            builder: (_, __) => const HomeScreen(),
          ),
          GoRoute(
            path: AppRoutes.petsList,
            builder: (_, __) => const PetsListScreen(),
          ),
          GoRoute(
            path: AppRoutes.calendar,
            builder: (_, __) => const CalendarScreen(),
          ),
          GoRoute(
            path: AppRoutes.settings,
            builder: (_, __) => const SettingsScreen(),
          ),
        ],
      ),

      // Admin
      GoRoute(
        path: AppRoutes.admin,
        pageBuilder: (_, state) => _slidePage(state.pageKey, const AdminScreen()),
      ),
      GoRoute(
        path: AppRoutes.adminProducts,
        pageBuilder: (_, state) => _slidePage(state.pageKey, const ProductsAdminScreen()),
      ),

      // Zwierzęta (poza shellem)
      GoRoute(
        path: AppRoutes.petAdd,
        pageBuilder: (_, state) => _slidePage(state.pageKey, const PetFormScreen()),
      ),
      GoRoute(
        path: AppRoutes.petDetail,
        pageBuilder: (_, state) => _slidePage(
          state.pageKey,
          PetDetailScreen(petId: state.pathParameters['petId']!),
        ),
      ),
      GoRoute(
        path: AppRoutes.petEdit,
        pageBuilder: (_, state) => _slidePage(
          state.pageKey,
          PetFormScreen(petId: state.pathParameters['petId']),
        ),
      ),
      GoRoute(
        path: AppRoutes.chipScanner,
        pageBuilder: (_, state) => _slidePage(state.pageKey, const ChipScannerScreen()),
      ),

      // Wydarzenia — eventAdd i eventEdit muszą być przed eventDetail,
      // żeby /events/add nie był dopasowany przez /events/:eventId
      GoRoute(
        path: AppRoutes.eventAdd,
        pageBuilder: (_, state) => _slidePage(
          state.pageKey,
          EventFormScreen(
            preselectedPetId: state.uri.queryParameters['petId'],
            preselectedDate: AppDateUtils.parseUrlDate(state.uri.queryParameters['date']),
          ),
        ),
      ),
      GoRoute(
        path: AppRoutes.eventEdit,
        pageBuilder: (_, state) => _slidePage(
          state.pageKey,
          EventFormScreen(initialEvent: state.extra as PetEvent?),
        ),
      ),
      GoRoute(
        path: AppRoutes.eventDetail,
        pageBuilder: (_, state) => _slidePage(
          state.pageKey,
          EventDetailScreen(
            eventId: state.pathParameters['eventId']!,
            event: state.extra as PetEvent?,
          ),
        ),
      ),
    ],
  );
}

// Provider stanu auth dla routera
final _authStateProvider = StreamProvider<User?>(
  (ref) => FirebaseAuth.instance.authStateChanges(),
);

// Minimalny czas wyświetlania splash screena
final _splashTimerProvider = FutureProvider<void>(
  (ref) => Future.delayed(const Duration(seconds: 5)),
);

// Gotowość splash screena — bool zmienia się tylko raz (false→true),
// więc router nie reaguje na kolejne aktualizacje zwierząt/wydarzeń.
final _splashDoneProvider = Provider<bool>((ref) {
  final authState = ref.watch(_authStateProvider);
  final timerState = ref.watch(_splashTimerProvider);
  final isLoggedIn = authState.valueOrNull != null;
  final pets = ref.watch(petsStreamProvider);
  final events = ref.watch(upcomingEventsProvider);
  final onboarding = ref.watch(onboardingDoneProvider);
  final petsReady = !isLoggedIn || pets.hasValue || pets.hasError;
  final eventsReady = !isLoggedIn || events.hasValue || events.hasError;
  final onboardingReady = onboarding.hasValue || onboarding.hasError;
  return !authState.isLoading && timerState.hasValue && petsReady && eventsReady && onboardingReady;
});
