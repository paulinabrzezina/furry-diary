import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _kThemeModeKey = 'app_theme_mode';

/// Light / dark / follow-the-system choice. The initial value is set in
/// main.dart from SharedPreferences.
final themeModeProvider =
    StateProvider<ThemeMode>((ref) => ThemeMode.system);

/// Reads the saved choice; unknown or missing values mean "system".
Future<ThemeMode> loadThemeMode() async {
  final prefs = await SharedPreferences.getInstance();
  final name = prefs.getString(_kThemeModeKey);
  return ThemeMode.values.firstWhere(
    (m) => m.name == name,
    orElse: () => ThemeMode.system,
  );
}

/// Updates the provider and saves the choice on the device.
Future<void> setThemeMode(WidgetRef ref, ThemeMode mode) async {
  ref.read(themeModeProvider.notifier).state = mode;
  final prefs = await SharedPreferences.getInstance();
  await prefs.setString(_kThemeModeKey, mode.name);
}
