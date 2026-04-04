import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/providers/locale_provider.dart';
import '../../../core/router/app_router.dart';
import '../../../l10n/app_localizations.dart';
import '../../auth/data/auth_repository.dart';

class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final auth = ref.read(authRepositoryProvider);
    final email = auth.currentUser?.email ?? '';
    final currentLocale = ref.watch(localeProvider);

    return Scaffold(
      appBar: AppBar(title: Text(l10n.settingsTitle)),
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
          _LanguageTile(
            label: 'Polski',
            languageCode: 'pl',
            selected: currentLocale.languageCode == 'pl',
          ),
          _LanguageTile(
            label: 'English',
            languageCode: 'en',
            selected: currentLocale.languageCode == 'en',
          ),
          const Divider(),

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

class _LanguageTile extends ConsumerWidget {
  const _LanguageTile({
    required this.label,
    required this.languageCode,
    required this.selected,
  });

  final String label;
  final String languageCode;
  final bool selected;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return ListTile(
      leading: Radio<String>(
        value: languageCode,
        groupValue: ref.watch(localeProvider).languageCode,
        onChanged: (value) {
          if (value != null) setLocale(ref, Locale(value));
        },
      ),
      title: Text(label),
      onTap: () => setLocale(ref, Locale(languageCode)),
    );
  }
}
