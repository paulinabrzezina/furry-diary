import 'package:firebase_core/firebase_core.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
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

  await NotificationService.instance.initialize();
  await initializeDateFormatting('pl');
  await initializeDateFormatting('en');

  // Wczytaj zapisany język przed uruchomieniem UI
  Locale savedLocale = const Locale('pl');
  try {
    final prefs = await SharedPreferences.getInstance();
    savedLocale = Locale(prefs.getString('app_locale') ?? 'pl');
  } catch (_) {
    // Fallback do domyślnego języka gdy kanał platformy niedostępny
  }

  runApp(
    ProviderScope(
      overrides: [
        localeProvider.overrideWith((ref) => savedLocale),
      ],
      child: const FurryDiaryApp(),
    ),
  );
}
