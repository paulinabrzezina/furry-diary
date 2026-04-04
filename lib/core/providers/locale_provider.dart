import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _kLocaleKey = 'app_locale';

/// Provider przechowujący aktualny język aplikacji.
/// Wartość inicjalna ustawiana jest w main.dart na podstawie SharedPreferences.
final localeProvider = StateProvider<Locale>((ref) => const Locale('pl'));

/// Zapisuje wybrany język do SharedPreferences i aktualizuje provider.
Future<void> setLocale(WidgetRef ref, Locale locale) async {
  ref.read(localeProvider.notifier).state = locale;
  final prefs = await SharedPreferences.getInstance();
  await prefs.setString(_kLocaleKey, locale.languageCode);
}
