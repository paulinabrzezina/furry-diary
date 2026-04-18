import 'package:firebase_app_check/firebase_app_check.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'app.dart';
import 'core/providers/locale_provider.dart';
import 'core/services/notification_service.dart';
import 'firebase_options.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();

  await Firebase.initializeApp(
    options: DefaultFirebaseOptions.currentPlatform,
  );

  await FirebaseAppCheck.instance.activate(
    androidProvider: kDebugMode ? AndroidProvider.debug : AndroidProvider.playIntegrity,
  );

  await NotificationService.instance.initialize();
  await initializeDateFormatting('pl');
  await initializeDateFormatting('en');

  // Wczytaj zapisany język przed uruchomieniem UI
  Locale savedLocale = const Locale('pl');
  int currentVersionCode = 0;
  try {
    final prefs = await SharedPreferences.getInstance();
    savedLocale = Locale(prefs.getString('app_locale') ?? 'pl');
  } catch (_) {}

  try {
    final info = await PackageInfo.fromPlatform();
    currentVersionCode = int.tryParse(info.buildNumber) ?? 0;
  } catch (_) {}

  runApp(
    ProviderScope(
      overrides: [
        localeProvider.overrideWith((ref) => savedLocale),
        currentVersionCodeProvider.overrideWithValue(currentVersionCode),
      ],
      child: const FurryDiaryApp(),
    ),
  );
}
