import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../providers/onboarding_provider.dart';
import '../providers/user_provider.dart';
import '../theme/app_theme.dart';
import '../utils/date_utils.dart';
import '../../features/events/data/event_repository.dart';
import '../../features/pets/data/pet_repository.dart';
import '../../features/admin/presentation/admin_screen.dart';
import '../../features/admin/presentation/products_admin_screen.dart';
import '../../features/clinics/presentation/clinics_admin_screen.dart';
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

// App routes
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
  static const adminClinics = '/admin/clinics';
  static const splash = '/splash';
}

/// Slide from the right – the new screen comes in with its own gradient
/// background, so the transparent Scaffold doesn't reveal the previous screen
/// during the animation.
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
        final isDark = Theme.of(context).brightness == Brightness.dark;
        return SlideTransition(
          position: slide,
          child: DecoratedBox(
            decoration: BoxDecoration(
              gradient: isDark ? AppTheme.gradientDark : AppTheme.gradientLight,
            ),
            child: child,
          ),
        );
      },
    );

/// Fade with the app gradient painted behind the page – used for the main
/// shell, which is entered from the splash/login/onboarding. The default
/// MaterialPage (zoom transition on Android) showed the transparent Scaffold
/// without any background for a moment when the splash went away.
Page<T> _fadePage<T>(LocalKey key, Widget child) => CustomTransitionPage<T>(
      key: key,
      child: child,
      transitionDuration: const Duration(milliseconds: 300),
      reverseTransitionDuration: const Duration(milliseconds: 220),
      transitionsBuilder: (context, animation, secondaryAnimation, child) {
        final isDark = Theme.of(context).brightness == Brightness.dark;
        return FadeTransition(
          opacity: CurvedAnimation(parent: animation, curve: Curves.easeOut),
          child: DecoratedBox(
            decoration: BoxDecoration(
              gradient: isDark ? AppTheme.gradientDark : AppTheme.gradientLight,
            ),
            child: child,
          ),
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
    // Right after sign-in the pets load a moment later: re-run the redirect
    // when the account turns out to have pets (skips onboarding for it).
    // Also when the stream first delivers (even an empty list): the redirect
    // holds the login screen until the pets are known.
    ref.listen(petsStreamProvider, (prev, next) {
      final hadPets = prev?.valueOrNull?.isNotEmpty ?? false;
      final hasPets = next.valueOrNull?.isNotEmpty ?? false;
      final wasKnown = prev != null && (prev.hasValue || prev.hasError);
      final isKnown = next.hasValue || next.hasError;
      if (hadPets != hasPets || wasKnown != isKnown) notifyListeners();
    });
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

      // The onboarding flag lives on the device; an account that already has
      // pets (new phone, reinstall) must not be told to "add your first pet".
      // The splash waits for the pets stream, so this is known here.
      final petsAsync = ref.read(petsStreamProvider);
      final hasPets = (petsAsync.valueOrNull ?? const []).isNotEmpty;
      final flagDone = ref.read(onboardingDoneProvider).valueOrNull ?? true;
      // Right after signing in (fresh install) the pets are not loaded yet;
      // deciding now showed the onboarding for a split second before jumping
      // to home. Stay on the login screen until they are known.
      final onboardingPending = isLoggedIn &&
          !flagDone &&
          !(petsAsync.hasValue || petsAsync.hasError);
      if (!flagDone && hasPets) {
        // persist AND refresh the in-memory flag – otherwise losing the last
        // pet later (leave/delete) bounced the user back to onboarding
        completeOnboarding()
            .then((_) => ref.invalidate(onboardingDoneProvider));
      }
      final onboardingDone = flagDone || hasPets;
      final isOnboardingRoute = state.matchedLocation == AppRoutes.onboarding;
      final isVerifyRoute = state.matchedLocation == AppRoutes.verifyEmail;

      // Email verification: we check currentUser directly (fresh after reload())
      // rather than the stream value, to react correctly after user.reload().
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
        if (onboardingPending) return null;
        return onboardingDone ? AppRoutes.home : AppRoutes.onboarding;
      }
      if (needsVerification && !isVerifyRoute) return AppRoutes.verifyEmail;
      if (!needsVerification && isVerifyRoute) {
        if (onboardingPending) return null;
        return onboardingDone ? AppRoutes.home : AppRoutes.onboarding;
      }
      if (isLoggedIn && !onboardingDone && !isOnboardingRoute && !isVerifyRoute) return AppRoutes.onboarding;
      if (isLoggedIn && onboardingDone && isOnboardingRoute) return AppRoutes.home;

      // Admin routes – accessible only to users with the admin role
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
        pageBuilder: (_, state) =>
            NoTransitionPage(key: state.pageKey, child: const SplashScreen()),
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

      // Email verification
      GoRoute(
        path: AppRoutes.verifyEmail,
        pageBuilder: (_, state) => _slidePage(state.pageKey, const VerifyEmailScreen()),
      ),

      // Shell with bottom nav bar. indexedStack keeps every tab alive: switching
      // tabs no longer rebuilds the screen from scratch (scroll position, calendar
      // month and loaded data survive, no loading flash). The plain ShellRoute
      // used to dispose and recreate the tab on every switch.
      StatefulShellRoute.indexedStack(
        // Constant key: the shell page must stay the same page across tab
        // switches, so the fade plays only when the shell is first entered.
        pageBuilder: (context, state, navigationShell) => _fadePage(
          const ValueKey('main-shell'),
          MainShell(navigationShell: navigationShell),
        ),
        branches: [
          StatefulShellBranch(routes: [
            GoRoute(
              path: AppRoutes.home,
              pageBuilder: (_, __) => const NoTransitionPage(child: HomeScreen()),
            ),
          ]),
          StatefulShellBranch(routes: [
            GoRoute(
              path: AppRoutes.petsList,
              pageBuilder: (_, __) => const NoTransitionPage(child: PetsListScreen()),
            ),
          ]),
          StatefulShellBranch(routes: [
            GoRoute(
              path: AppRoutes.calendar,
              pageBuilder: (_, __) => const NoTransitionPage(child: CalendarScreen()),
            ),
          ]),
          StatefulShellBranch(routes: [
            GoRoute(
              path: AppRoutes.settings,
              pageBuilder: (_, __) => const NoTransitionPage(child: SettingsScreen()),
            ),
          ]),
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
      GoRoute(
        path: AppRoutes.adminClinics,
        pageBuilder: (_, state) => _slidePage(state.pageKey, const ClinicsAdminScreen()),
      ),

      // Pets (outside the shell)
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

      // Events – eventAdd and eventEdit must come before eventDetail,
      // so /events/add isn't matched by /events/:eventId
      GoRoute(
        path: AppRoutes.eventAdd,
        pageBuilder: (_, state) => _slidePage(
          state.pageKey,
          EventFormScreen(
            // "Copy event" passes the event to copy.
            copyFrom: state.extra is PetEvent ? state.extra as PetEvent : null,
            preselectedPetId: state.uri.queryParameters['petId'],
            preselectedDate: AppDateUtils.parseUrlDate(state.uri.queryParameters['date']),
          ),
        ),
      ),
      GoRoute(
        path: AppRoutes.eventEdit,
        pageBuilder: (_, state) => _slidePage(
          state.pageKey,
          EventFormScreen(
            initialEvent: state.extra as PetEvent?,
            occurrenceAt:
                DateTime.tryParse(state.uri.queryParameters['at'] ?? ''),
          ),
        ),
      ),
      GoRoute(
        path: AppRoutes.eventDetail,
        pageBuilder: (_, state) => _slidePage(
          state.pageKey,
          EventDetailScreen(
            eventId: state.pathParameters['eventId']!,
            event: state.extra as PetEvent?,
            occurrenceAt:
                DateTime.tryParse(state.uri.queryParameters['at'] ?? ''),
          ),
        ),
      ),
    ],
  );
}

// Auth state provider for the router
final _authStateProvider = StreamProvider<User?>(
  (ref) => FirebaseAuth.instance.authStateChanges(),
);

// Minimum splash screen display time
final _splashTimerProvider = FutureProvider<void>(
  (ref) => Future.delayed(const Duration(seconds: 5)),
);

// Monotonic flag – once set to true, never goes back to false.
// Prevents the case where the provider briefly returns false after sign-in
// (e.g. the profile is null for a split second) and the router mistakenly
// sends the user back to the splash.
bool _splashEverDone = false;

final _splashDoneProvider = Provider<bool>((ref) {
  if (_splashEverDone) return true;

  final authState = ref.watch(_authStateProvider);
  final timerState = ref.watch(_splashTimerProvider);
  final isLoggedIn = authState.valueOrNull != null;
  final pets = ref.watch(petsStreamProvider);
  final events = ref.watch(recentVisibleEventsProvider);
  final onboarding = ref.watch(onboardingDoneProvider);
  final profile = ref.watch(currentUserProfileProvider);
  final petsReady = !isLoggedIn || pets.hasValue || pets.hasError;
  final eventsReady = !isLoggedIn || events.hasValue || events.hasError;
  final onboardingReady = onboarding.hasValue || onboarding.hasError;
  final profileLoaded = profile.hasValue && profile.valueOrNull != null;
  final profileReady = !isLoggedIn || profileLoaded || profile.hasError || timerState.hasValue;

  final done = !authState.isLoading && timerState.hasValue && petsReady && eventsReady && onboardingReady && profileReady;
  if (done) _splashEverDone = true;
  return done;
});
