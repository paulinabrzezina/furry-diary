import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/providers/locale_provider.dart';
import '../../../core/providers/onboarding_provider.dart';
import '../../../core/router/app_router.dart';
import '../../../l10n/app_localizations.dart';
import '../../admin/data/admin_providers.dart';
import '../../auth/data/auth_repository.dart';
import '../../../core/providers/user_provider.dart';
import '../../../shared/widgets/gradient_app_bar.dart';

class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final auth = ref.read(authRepositoryProvider);
    final email = auth.currentUser?.email ?? '';

    return Scaffold(
      appBar: GradientAppBar(title: Text(l10n.settingsTitle)),
      body: ListView(
        children: [
          // Konto
          ListTile(
            leading: const Icon(Icons.person_outlined),
            title: Text(l10n.settingsAccount),
            subtitle: Text(email),
          ),
          const Divider(),

          // Język
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
            child: Text(
              l10n.settingsLanguage,
              style: Theme.of(context).textTheme.labelLarge?.copyWith(
                    color: Theme.of(context).colorScheme.primary,
                  ),
            ),
          ),
          const _LanguageTile(label: 'Polski', languageCode: 'pl'),
          const _LanguageTile(label: 'English', languageCode: 'en'),
          const Divider(),

          // Panel admina
          const _AdminTile(),

          // Polityka prywatności
          const _PrivacyTile(),
          const Divider(),

          // Reset onboardingu — tylko w trybie debug
          if (kDebugMode)
            ListTile(
              leading: const Icon(Icons.replay, color: Colors.orange),
              title: const Text('Reset onboardingu [DEBUG]',
                  style: TextStyle(color: Colors.orange)),
              onTap: () async {
                await resetOnboarding();
                ref.invalidate(onboardingDoneProvider);
                if (context.mounted) context.go(AppRoutes.onboarding);
              },
            ),

          // Wyloguj
          ListTile(
            leading: const Icon(Icons.logout),
            title: Text(l10n.authLogout),
            onTap: () async {
              await auth.signOut();
              if (context.mounted) context.go(AppRoutes.login);
            },
          ),
        ],
      ),
    );
  }
}

class _AdminTile extends ConsumerWidget {
  const _AdminTile();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final isAdmin = ref.watch(
      currentUserProfileProvider.select((a) => a.valueOrNull?.isAdmin == true),
    );
    if (!isAdmin) return const SizedBox.shrink();
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        ListTile(
          leading: Icon(Icons.admin_panel_settings,
              color: Theme.of(context).colorScheme.primary),
          title: Text(l10n.adminTitle),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => context.push(AppRoutes.admin),
        ),
        const Divider(),
      ],
    );
  }
}

class _PrivacyTile extends ConsumerWidget {
  const _PrivacyTile();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final privacyUrl = ref.watch(
      privacyPolicyUrlProvider.select((a) => a.valueOrNull),
    );
    if (privacyUrl == null || privacyUrl.isEmpty) return const SizedBox.shrink();
    return ListTile(
      leading: const Icon(Icons.privacy_tip_outlined),
      title: Text(l10n.settingsPrivacyPolicy),
      trailing: const Icon(Icons.open_in_new, size: 18),
      onTap: () => launchUrl(
        Uri.parse(privacyUrl),
        mode: LaunchMode.externalApplication,
      ),
    );
  }
}

class _LanguageTile extends ConsumerWidget {
  const _LanguageTile({required this.label, required this.languageCode});

  final String label;
  final String languageCode;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final selected = ref.watch(
      localeProvider.select((l) => l.languageCode == languageCode),
    );
    return ListTile(
      leading: Radio<String>(
        value: languageCode,
        groupValue: selected ? languageCode : '',
        onChanged: (value) {
          if (value != null) setLocale(ref, Locale(value));
        },
      ),
      title: Text(label),
      onTap: () => setLocale(ref, Locale(languageCode)),
    );
  }
}
