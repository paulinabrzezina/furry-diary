import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import 'core/providers/locale_provider.dart';
import 'core/router/app_router.dart';
import 'core/theme/app_theme.dart';
import 'features/admin/data/admin_providers.dart';
import 'l10n/app_localizations.dart';

/// Aktualny versionCode aplikacji — ustawiany w main() z PackageInfo.
final currentVersionCodeProvider = Provider<int>((ref) => 0);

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
                FilledButton.icon(
                  onPressed: () => launchUrl(
                    Uri.parse('market://details?id=com.example.furry_diary'),
                    mode: LaunchMode.externalApplication,
                  ),
                  icon: const Icon(Icons.open_in_new),
                  label: Text(l10n.updateRequiredButton),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class FurryDiaryApp extends ConsumerWidget {
  const FurryDiaryApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final router = ref.watch(appRouterProvider);
    final locale = ref.watch(localeProvider);

    return MaterialApp.router(
      title: 'FurryDiary',
      debugShowCheckedModeBanner: false,

      // Aktywny język
      locale: locale,

      // Lokalizacja
      localizationsDelegates: const [
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: AppLocalizations.supportedLocales,

      // Motyw
      theme: AppTheme.light,
      darkTheme: AppTheme.dark,
      themeMode: ThemeMode.system,

      builder: (context, child) => _GradientBackground(
        child: _UpdateGate(child: child!),
      ),

      // Router
      routerConfig: router,
    );
  }
}
