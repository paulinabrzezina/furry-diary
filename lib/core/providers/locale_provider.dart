import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../features/auth/data/user_repository.dart';

const _kLocaleKey = 'app_locale';

/// Provider holding the app's current language.
/// The initial value is set in main.dart from SharedPreferences.
final localeProvider = StateProvider<Locale>((ref) => const Locale('pl'));

/// Saves the chosen language to SharedPreferences, updates the provider, and
/// (if the user is signed in) saves it to the profile – Cloud Functions
/// use it to localize push notifications.
Future<void> setLocale(WidgetRef ref, Locale locale) async {
  ref.read(localeProvider.notifier).state = locale;
  final prefs = await SharedPreferences.getInstance();
  await prefs.setString(_kLocaleKey, locale.languageCode);

  // Best-effort: in an environment without Firebase (widget tests), accessing
  // FirebaseAuth/Firestore throws – the language is saved locally regardless.
  try {
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid != null) {
      await ref
          .read(userRepositoryProvider)
          .updateLocale(uid, locale.languageCode);
    }
  } catch (_) {}
}
