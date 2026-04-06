import 'package:firebase_auth/firebase_auth.dart';
import 'package:go_router/go_router.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../features/auth/presentation/login_screen.dart';
import '../../features/auth/presentation/register_screen.dart';
import '../../features/events/presentation/calendar_screen.dart';
import '../../features/events/domain/event_model.dart';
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
}

@riverpod
// ignore: deprecated_member_use_from_same_package
GoRouter appRouter(AppRouterRef ref) {
  final authState = ref.watch(_authStateProvider);

  return GoRouter(
    initialLocation: AppRoutes.home,
    redirect: (context, state) {
      final isLoggedIn = authState.valueOrNull != null;
      final isAuthRoute = state.matchedLocation == AppRoutes.login ||
          state.matchedLocation == AppRoutes.register;

      if (!isLoggedIn && !isAuthRoute) return AppRoutes.login;
      if (isLoggedIn && isAuthRoute) return AppRoutes.home;
      return null;
    },
    routes: [
      // Auth
      GoRoute(
        path: AppRoutes.login,
        builder: (_, __) => const LoginScreen(),
      ),
      GoRoute(
        path: AppRoutes.register,
        builder: (_, __) => const RegisterScreen(),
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

      // Zwierzęta (poza shellem)
      GoRoute(
        path: AppRoutes.petAdd,
        builder: (_, __) => const PetFormScreen(),
      ),
      GoRoute(
        path: AppRoutes.petDetail,
        builder: (_, state) =>
            PetDetailScreen(petId: state.pathParameters['petId']!),
      ),
      GoRoute(
        path: AppRoutes.petEdit,
        builder: (_, state) =>
            PetFormScreen(petId: state.pathParameters['petId']),
      ),
      GoRoute(
        path: AppRoutes.chipScanner,  // /chip-scanner
        builder: (_, __) => const ChipScannerScreen(),
      ),

      // Wydarzenia
      GoRoute(
        path: AppRoutes.eventDetail,
        builder: (_, state) => EventDetailScreen(
          event: state.extra as PetEvent,
        ),
      ),
      GoRoute(
        path: AppRoutes.eventAdd,
        builder: (_, state) => EventFormScreen(
          preselectedPetId: state.uri.queryParameters['petId'],
          preselectedDate: state.uri.queryParameters['date'] != null
              ? DateTime.tryParse(state.uri.queryParameters['date']!)
              : null,
        ),
      ),
      GoRoute(
        path: AppRoutes.eventEdit,
        builder: (_, state) => EventFormScreen(
          initialEvent: state.extra as PetEvent?,
        ),
      ),
    ],
  );
}

// Provider stanu auth dla routera
final _authStateProvider = StreamProvider<User?>(
  (ref) => FirebaseAuth.instance.authStateChanges(),
);
