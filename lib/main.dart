import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_app_check/firebase_app_check.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:flutter/material.dart';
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

void main() async {
  WidgetsFlutterBinding.ensureInitialized();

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
      androidProvider: kDebugMode ? AndroidProvider.debug : AndroidProvider.playIntegrity,
    );
  }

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
