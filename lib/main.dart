import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_app_check/firebase_app_check.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_crashlytics/firebase_crashlytics.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'app.dart';
import 'core/constants/app_constants.dart';
import 'core/providers/locale_provider.dart';
import 'core/providers/theme_mode_provider.dart';
import 'core/services/fcm_service.dart';
import 'core/services/notification_service.dart';
import 'firebase_options.dart';

/// Debug-only switch to run the app against the local Firebase emulators.
const _useEmulators =
    kDebugMode && bool.fromEnvironment('USE_EMULATORS');

/// Emulator host as seen from the Android emulator (10.0.2.2 = the dev
/// machine); override with `--dart-define=EMULATOR_HOST=...` for a phone.
Future<void> _connectEmulators() async {
  const host = String.fromEnvironment('EMULATOR_HOST', defaultValue: '10.0.2.2');
  await FirebaseAuth.instance.useAuthEmulator(host, 9099);
  FirebaseFirestore.instance.useFirestoreEmulator(host, 8080);
  await FirebaseStorage.instance.useStorageEmulator(host, 9199);
  FirebaseFunctions.instanceFor(region: AppConstants.functionsRegion)
      .useFunctionsEmulator(host, 5001);
}

/// Sends uncaught errors to Crashlytics (caught ones go through
/// `reportError`). Collection is off in debug and emulator runs, so only
/// release builds – i.e. testers and users – report.
Future<void> _setUpCrashlytics() async {
  final crashlytics = FirebaseCrashlytics.instance;
  await crashlytics.setCrashlyticsCollectionEnabled(!kDebugMode);
  if (kDebugMode) return;

  FlutterError.onError = crashlytics.recordFlutterFatalError;
  PlatformDispatcher.instance.onError = (error, stack) {
    crashlytics.recordError(error, stack, fatal: true);
    return true;
  };
  // Tie reports to the signed-in account (pseudonymous uid only), so a
  // tester's report can be matched to their issues in the console.
  FirebaseAuth.instance.authStateChanges().listen((user) {
    crashlytics.setUserIdentifier(user?.uid ?? '');
  });
}

/// Fonts are bundled in `assets/google_fonts/`. Runtime fetching is off – with
/// no connection on first launch the download threw an uncaught exception
/// (a fatal in Crashlytics) and the text fell back to the system font.
void _setUpFonts() {
  GoogleFonts.config.allowRuntimeFetching = false;
  LicenseRegistry.addLicense(() async* {
    for (final family in ['Pacifico', 'PlusJakartaSans']) {
      final license = await rootBundle.loadString(
        'assets/google_fonts/OFL-$family.txt',
      );
      yield LicenseEntryWithLineBreaks(['google_fonts'], license);
    }
  });
}

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  _setUpFonts();

  if (_useEmulators) {
    // Local Firebase emulators under a `demo-` project id – nothing can reach
    // the real project. Only in debug builds started with
    // `--dart-define=USE_EMULATORS=true` (see CLAUDE.md).
    await Firebase.initializeApp(
      options: DefaultFirebaseOptions.currentPlatform
          .copyWith(projectId: 'demo-furrydiary'),
    );
    await _connectEmulators();
  } else {
    await Firebase.initializeApp(
      options: DefaultFirebaseOptions.currentPlatform,
    );

    await FirebaseAppCheck.instance.activate(
      providerAndroid: kDebugMode
          ? const AndroidDebugProvider()
          : const AndroidPlayIntegrityProvider(),
    );
  }

  await _setUpCrashlytics();

  await NotificationService.instance.initialize();

  // Push notifications (FCM): the background message handler must be
  // registered before runApp; initialize() sets up the rest of the listeners.
  FirebaseMessaging.onBackgroundMessage(firebaseMessagingBackgroundHandler);
  await FcmService.instance.initialize();

  await initializeDateFormatting('pl');
  await initializeDateFormatting('en');

  // Load the saved language before starting the UI
  Locale savedLocale = const Locale('pl');
  ThemeMode savedThemeMode = ThemeMode.system;
  int currentVersionCode = 0;
  try {
    final prefs = await SharedPreferences.getInstance();
    savedLocale = Locale(prefs.getString('app_locale') ?? 'pl');
    savedThemeMode = await loadThemeMode();
  } catch (_) {}

  try {
    final info = await PackageInfo.fromPlatform();
    currentVersionCode = int.tryParse(info.buildNumber) ?? 0;
  } catch (_) {}

  runApp(
    ProviderScope(
      overrides: [
        localeProvider.overrideWith((ref) => savedLocale),
        themeModeProvider.overrideWith((ref) => savedThemeMode),
        currentVersionCodeProvider.overrideWithValue(currentVersionCode),
      ],
      child: const FurryDiaryApp(),
    ),
  );
}
