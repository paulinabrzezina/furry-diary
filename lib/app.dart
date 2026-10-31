import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:url_launcher/url_launcher.dart';

import 'core/providers/clock_provider.dart';
import 'core/services/migration_service.dart';
import 'core/providers/user_provider.dart';
import 'core/providers/locale_provider.dart';
import 'core/providers/theme_mode_provider.dart';
import 'core/router/app_router.dart';
import 'core/services/fcm_service.dart';
import 'core/services/notification_service.dart';
import 'core/theme/app_theme.dart';
import 'features/admin/data/admin_providers.dart';
import 'features/auth/data/user_repository.dart';
import 'features/calendar_sync/data/calendar_sync.dart';
import 'features/events/data/reminder_sync.dart';
import 'features/pets/data/pet_photo_queue.dart';
import 'l10n/app_localizations.dart';
import 'shared/widgets/gradient_button.dart';

/// The app's current versionCode – set in main() from PackageInfo.
final currentVersionCodeProvider = Provider<int>((ref) => 0);

/// Saves the language to the profile once after sign-in (per-uid guard, to
/// avoid writing on every rebuild). Language changes go through [setLocale].
String? _lastLocaleSyncedUid;
void _syncLocaleToProfile(WidgetRef ref, String uid, String languageCode) {
  if (_lastLocaleSyncedUid == uid) return;
  _lastLocaleSyncedUid = uid;
  ref.read(userRepositoryProvider).updateLocale(uid, languageCode).catchError(
        (_) {},
      );
}

/// Navigates to the screen indicated by a push notification.
/// The payload data is set by a Cloud Function (`type`, `petId`, `eventId`).
void _handlePushNavigation(GoRouter router, RemoteMessage message) {
  final route = FcmService.routeFor(message.data);
  if (route != null) _openFromNotification(router, route);
}

/// Opens [route] (a pet/event screen) from a tapped notification.
///
/// - Pushes instead of `go`: the screen lands on top of the current stack, so
///   Back returns to the app (with `go` it was the only page – Back closed the
///   app and `context.pop()` after a delete threw "nothing to pop").
/// - On a cold start waits until the splash is gone – navigating earlier was
///   redirected back to the splash and silently dropped. If the redirect chain
///   ends on login/onboarding/verification instead, the route is dropped.
void _openFromNotification(GoRouter router, String route) {
  String path() => router.routerDelegate.currentConfiguration.uri.path;
  const notReady = {
    AppRoutes.login,
    AppRoutes.register,
    AppRoutes.onboarding,
    AppRoutes.verifyEmail,
  };

  final current = path();
  if (current.isNotEmpty && current != AppRoutes.splash) {
    if (!notReady.contains(current)) router.push(route);
    return;
  }
  late final VoidCallback listener;
  listener = () {
    final p = path();
    if (p.isEmpty || p == AppRoutes.splash) return;
    router.routerDelegate.removeListener(listener);
    if (!notReady.contains(p)) router.push(route);
  };
  router.routerDelegate.addListener(listener);
}

class _GradientBackground extends StatelessWidget {
  const _GradientBackground({required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: isDark ? AppTheme.gradientDark : AppTheme.gradientLight,
      ),
      child: child,
    );
  }
}

class _UpdateGate extends ConsumerWidget {
  const _UpdateGate({required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final minVersion = ref.watch(minVersionCodeProvider).valueOrNull ?? 0;
    final currentVersion = ref.watch(currentVersionCodeProvider);

    if (minVersion > 0 && currentVersion > 0 && currentVersion < minVersion) {
      return _UpdateRequiredScreen();
    }
    return child;
  }
}

class _UpdateRequiredScreen extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return PopScope(
      canPop: false,
      child: Scaffold(
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(32),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.system_update_outlined,
                    size: 72,
                    color: Theme.of(context).colorScheme.primary),
                const SizedBox(height: 24),
                Text(
                  l10n.updateRequiredTitle,
                  style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 12),
                Text(
                  l10n.updateRequiredMessage,
                  style: Theme.of(context).textTheme.bodyMedium,
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 32),
                GradientButton(
                  onPressed: () => launchUrl(
                    Uri.parse('market://details?id=pl.furrydiary.app'),
                    mode: LaunchMode.externalApplication,
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      const Icon(Icons.open_in_new),
                      const SizedBox(width: 8),
                      Text(l10n.updateRequiredButton),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class FurryDiaryApp extends ConsumerStatefulWidget {
  const FurryDiaryApp({super.key});

  @override
  ConsumerState<FurryDiaryApp> createState() => _FurryDiaryAppState();
}

class _FurryDiaryAppState extends ConsumerState<FurryDiaryApp>
    with WidgetsBindingObserver {
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Re-sync reminders on resume: data changes trigger a sync, but time
    // passing doesn't – after a series reminder fires, the next occurrence
    // must be scheduled even if nothing changed in Firestore.
    if (state != AppLifecycleState.resumed) return;
    ref.invalidate(reminderSyncProvider);
    // The calendar window moves with time (new series occurrences come in).
    ref.invalidate(calendarSyncProvider);
    // Overdue / upcoming lists depend on the time of day.
    ref.invalidate(clockProvider);
    // The connection may be back – upload photos picked offline.
    ref.read(petPhotoQueueProvider.notifier).retryNow();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    // Side effects run ONCE (not on every build):
    // navigation on notification tap + handling open-from-killed.
    // The router is read at event time (ref.read) to use the current one.
    final fcm = ref.read(fcmServiceProvider);
    fcm.onMessageTap =
        (m) => _handlePushNavigation(ref.read(appRouterProvider), m);
    // Local reminder tap – the payload is the route of the event.
    final notifications = ref.read(notificationServiceProvider);
    notifications.onTap =
        (route) => _openFromNotification(ref.read(appRouterProvider), route);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final initial = fcm.consumePendingInitialMessage();
      if (initial != null) {
        _handlePushNavigation(ref.read(appRouterProvider), initial);
      }
      final launchRoute = notifications.consumeLaunchPayload();
      if (launchRoute != null) {
        _openFromNotification(ref.read(appRouterProvider), launchRoute);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final router = ref.watch(appRouterProvider);
    final locale = ref.watch(localeProvider);
    // Android lists the channel description in the app's notification
    // settings – keep it in the app language (no-op when unchanged).
    NotificationService.instance.setChannelDescription(
        lookupAppLocalizations(locale).notificationChannelDescription);

    // Push: register the FCM token and save the language once the PROFILE doc
    // exists – not on the auth change itself. Right after the first sign-in
    // the profile may not be created yet, and these merge-writes would then
    // be a "create" without `role`, which the rules reject (the token was
    // silently never saved: no pushes until the next app start). ref.listen
    // reacts only to changes; registration/sync are idempotent per-uid.
    // Token removal is done by signOut.
    ref.listen(currentUserProfileProvider, (prev, next) {
      final uid = next.valueOrNull?.id;
      if (uid != null) {
        ref.read(fcmServiceProvider).registerToken(uid);
        _syncLocaleToProfile(ref, uid, ref.read(localeProvider).languageCode);
      }
    });

    // Local reminders: keep this device's schedule in sync with the events of
    // all visible pets (own and co-owned); cleared on sign-out.
    ref.listen(reminderSyncProvider, (_, __) {});

    // Pet photos picked offline: uploaded in the background, also after a
    // restart (the queue is persisted).
    ref.listen(petPhotoQueueProvider, (_, __) {});

    // Events copied into the device calendar chosen in Settings (synced to
    // Google Calendar by Android) – off unless the user turned it on.
    ref.listen(calendarSyncProvider, (_, __) {});

    // One-time move of legacy data – also for a session that started signed
    // out (the splash, which used to be its only listener, shows once).
    ref.listen(dataMigrationProvider, (_, __) {});

    return MaterialApp.router(
      title: 'FurryDiary',
      debugShowCheckedModeBanner: false,

      // Active language
      locale: locale,

      // Localization
      localizationsDelegates: const [
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: AppLocalizations.supportedLocales,

      // Theme
      theme: AppTheme.light,
      darkTheme: AppTheme.dark,
      themeMode: ref.watch(themeModeProvider),

      builder: (context, child) => _GradientBackground(
        child: _UpdateGate(child: child!),
      ),

      // Router
      routerConfig: router,
    );
  }
}
