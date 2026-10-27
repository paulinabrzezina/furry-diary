import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/providers/locale_provider.dart';
import '../../../core/services/error_reporter.dart';
import '../../../core/utils/network_error.dart';
import '../../../core/providers/onboarding_provider.dart';
import '../../../core/providers/theme_mode_provider.dart';
import '../../../core/router/app_router.dart';
import '../../../core/services/notification_service.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/main_shell.dart';
import '../../../l10n/app_localizations.dart';
import '../../admin/data/admin_providers.dart';
import '../../auth/data/auth_repository.dart';
import '../../calendar_sync/presentation/calendar_sync_row.dart';
import '../../../core/providers/user_provider.dart';
import '../../../shared/widgets/grouped_card.dart';
import '../../../shared/widgets/dialog_actions.dart';
import '../../../shared/widgets/filter_pills.dart';
import '../../../shared/widgets/screen_header.dart';

class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final auth = ref.read(authRepositoryProvider);
    final email = auth.currentUser?.email ?? '';
    final isAdmin = ref.watch(
      currentUserProfileProvider.select((a) => a.valueOrNull?.isAdmin == true),
    );
    final privacyUrl = ref.watch(
      privacyPolicyUrlProvider.select((a) => a.valueOrNull),
    );
    final hasPrivacy = privacyUrl != null && privacyUrl.isNotEmpty;
    // Notification permission status (reminders silently didn't show when it
    // was off, with no way to tell from inside the app). null = unknown
    // (no plugin, e.g. in tests) → the row is hidden.
    final notificationsEnabled =
        ref.watch(_notificationsEnabledProvider).valueOrNull;

    return Scaffold(
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ScreenHeader(title: l10n.settingsTitle),
          Expanded(
            child: ListView(
              padding:
                  const EdgeInsets.fromLTRB(
                      AppTheme.screenGutter, 12, AppTheme.screenGutter, kFloatingNavClearance),
              children: [
                _AccountCard(email: email, isAdmin: isAdmin),

                SectionLabel(l10n.settingsPreferences),
                GroupCard(children: [
                  const _LanguageRow(),
                  const _ThemeRow(),
                  if (notificationsEnabled != null)
                    _NotificationsRow(enabled: notificationsEnabled),
                  const CalendarSyncRow(),
                ]),

                // Only rows that apply – an empty card was left behind when
                // the optional ones were hidden.
                if (isAdmin || hasPrivacy) ...[
                  SectionLabel(l10n.settingsMore),
                  GroupCard(children: [
                    if (isAdmin) ...[
                      _LinkRow(
                        label: l10n.adminTitle,
                        trailing: Icons.chevron_right_rounded,
                        onTap: () => context.push(AppRoutes.admin),
                      ),
                      _LinkRow(
                        label: l10n.settingsResetOnboarding,
                        onTap: () async {
                          await resetOnboarding();
                          ref.invalidate(onboardingDoneProvider);
                          if (context.mounted) {
                            context.go(AppRoutes.onboarding);
                          }
                        },
                      ),
                    ],
                    if (hasPrivacy)
                      _LinkRow(
                        label: l10n.settingsPrivacyPolicy,
                        trailing: Icons.open_in_new_rounded,
                        onTap: () => launchUrl(
                          Uri.parse(privacyUrl),
                          mode: LaunchMode.externalApplication,
                        ),
                      ),
                  ]),
                ],

                const SizedBox(height: 16),
                Row(
                  children: [
                    Expanded(
                      child: _PillButton(
                        label: l10n.authLogout,
                        onTap: () async {
                          await auth.signOut();
                          if (context.mounted) context.go(AppRoutes.login);
                        },
                      ),
                    ),
                    const SizedBox(width: 10),
                    // Delete account (required by Google Play for apps with
                    // sign-up)
                    const Expanded(child: _DeleteAccountButton()),
                  ],
                ),

                const _VersionLabel(),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _AccountCard extends StatelessWidget {
  const _AccountCard({required this.email, required this.isAdmin});

  final String email;
  final bool isAdmin;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final initial = email.isEmpty ? '?' : email[0].toUpperCase();
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: scheme.surface,
        borderRadius: BorderRadius.circular(24),
      ),
      child: Row(
        children: [
          Container(
            width: 48,
            height: 48,
            alignment: Alignment.center,
            decoration: const BoxDecoration(
              gradient: AppTheme.gradientAccent,
              shape: BoxShape.circle,
            ),
            child: Text(
              initial,
              style: theme.textTheme.titleMedium?.copyWith(
                color: Colors.white,
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(l10n.settingsAccount,
                    style: theme.textTheme.titleSmall
                        ?.copyWith(fontWeight: FontWeight.w700)),
                Text(
                  email,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodyMedium
                      ?.copyWith(color: scheme.onSurfaceVariant),
                ),
              ],
            ),
          ),
          if (isAdmin)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              decoration: BoxDecoration(
                color: scheme.primaryContainer,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Text(
                'admin',
                style: theme.textTheme.labelSmall?.copyWith(
                  color: scheme.onPrimaryContainer,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _LinkRow extends StatelessWidget {
  const _LinkRow({required this.label, required this.onTap, this.trailing});

  final String label;
  final VoidCallback onTap;
  final IconData? trailing;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return InkWell(
      onTap: onTap,
      child: Container(
        constraints: const BoxConstraints(minHeight: 54),
        padding: const EdgeInsets.symmetric(horizontal: 14),
        child: Row(
          children: [
            Expanded(
              child: Text(label,
                  style: theme.textTheme.bodyLarge
                      ?.copyWith(fontWeight: FontWeight.w600)),
            ),
            if (trailing != null)
              Icon(trailing, size: 20, color: theme.colorScheme.onSurfaceVariant),
          ],
        ),
      ),
    );
  }
}

/// Half-width rounded button at the bottom (sign out / delete account).
class _PillButton extends StatelessWidget {
  const _PillButton({
    required this.label,
    required this.onTap,
    this.danger = false,
    this.busy = false,
  });

  final String label;
  final VoidCallback? onTap;
  final bool danger;
  final bool busy;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = AppColors.of(context);
    final fg = danger ? colors.dangerFg : theme.colorScheme.onSurface;
    return Material(
      color: danger ? colors.dangerBg : theme.colorScheme.surface,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: Container(
          height: 50,
          alignment: Alignment.center,
          padding: const EdgeInsets.symmetric(horizontal: 8),
          child: busy
              ? SizedBox.square(
                  dimension: 20,
                  child: CircularProgressIndicator(strokeWidth: 2, color: fg))
              : Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.labelLarge
                      ?.copyWith(color: fg, fontWeight: FontWeight.w700),
                ),
        ),
      ),
    );
  }
}

/// Whether the system lets the app show notifications. Errors (no plugin,
/// e.g. in tests) → null, and the tile is hidden.
final _notificationsEnabledProvider = FutureProvider.autoDispose<bool?>(
  (ref) => ref
      .watch(notificationServiceProvider)
      .areNotificationsEnabled()
      .then<bool?>((v) => v)
      .catchError((_) => null),
);

final _appVersionProvider = FutureProvider.autoDispose<String?>(
  (ref) => PackageInfo.fromPlatform()
      .then<String?>((i) => '${i.version} (${i.buildNumber})')
      .catchError((_) => null),
);

class _NotificationsRow extends ConsumerStatefulWidget {
  const _NotificationsRow({required this.enabled});

  final bool enabled;

  @override
  ConsumerState<_NotificationsRow> createState() => _NotificationsRowState();
}

class _NotificationsRowState extends ConsumerState<_NotificationsRow>
    with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  // Re-check when coming back from the system settings: openAppSettings()
  // returns as soon as they open, and this tab stays alive in the shell, so
  // the status used to stay "Off" until the app restarted.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      ref.invalidate(_notificationsEnabledProvider);
    }
  }

  Future<void> _toggle() async {
    if (widget.enabled) {
      // Apps can't revoke their own permission – send the user to settings.
      await openAppSettings();
      return;
    }
    final granted =
        await ref.read(notificationServiceProvider).requestPermission();
    // Denied for good → the system won't ask again; open settings.
    if (!granted) await openAppSettings();
    ref.invalidate(_notificationsEnabledProvider);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    return InkWell(
      onTap: _toggle,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 10, 8, 10),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(l10n.settingsNotifications,
                      style: theme.textTheme.bodyLarge
                          ?.copyWith(fontWeight: FontWeight.w600)),
                  Text(
                    widget.enabled
                        ? l10n.settingsNotificationsOn
                        : l10n.settingsNotificationsOff,
                    style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant),
                  ),
                ],
              ),
            ),
            Switch(value: widget.enabled, onChanged: (_) => _toggle()),
          ],
        ),
      ),
    );
  }
}

class _VersionLabel extends ConsumerWidget {
  const _VersionLabel();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final version = ref.watch(_appVersionProvider).valueOrNull;
    if (version == null) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.all(16),
      child: Text(
        '${AppLocalizations.of(context).settingsAppVersion}: $version',
        textAlign: TextAlign.center,
        style: Theme.of(context).textTheme.bodySmall?.copyWith(
              color: Theme.of(context).colorScheme.outline,
            ),
      ),
    );
  }
}

class _DeleteAccountButton extends ConsumerStatefulWidget {
  const _DeleteAccountButton();

  @override
  ConsumerState<_DeleteAccountButton> createState() =>
      _DeleteAccountButtonState();
}

class _DeleteAccountButtonState extends ConsumerState<_DeleteAccountButton> {
  bool _deleting = false;

  Future<void> _confirmAndDelete() async {
    final l10n = AppLocalizations.of(context);
    final auth = ref.read(authRepositoryProvider);
    final usesPassword = auth.usesPassword;
    // null = cancelled; otherwise the typed password ('' for Google accounts)
    final password = await showDialog<String>(
      context: context,
      builder: (_) => _DeleteAccountDialog(usesPassword: usesPassword),
    );
    if (password == null || !mounted) return;

    final messenger = ScaffoldMessenger.of(context);
    final router = GoRouter.of(context);
    setState(() => _deleting = true);
    try {
      await auth.deleteAccount(password: usesPassword ? password : null);
    } on ReauthCancelled {
      if (mounted) setState(() => _deleting = false);
      return;
    } catch (e, st) {
      reportError(e, st, 'deleteAccount failed');
      if (mounted) setState(() => _deleting = false);
      final wrongPassword = e is FirebaseAuthException &&
          (e.code == 'wrong-password' || e.code == 'invalid-credential');
      messenger.showSnackBar(SnackBar(
        content: Text(
            wrongPassword ? l10n.authErrorWrongPassword : errorMessage(l10n, e)),
        behavior: SnackBarBehavior.floating,
      ));
      return;
    }
    router.go(AppRoutes.login);
    messenger.showSnackBar(SnackBar(
      content: Text(l10n.settingsAccountDeleted),
      behavior: SnackBarBehavior.floating,
    ));
  }

  @override
  Widget build(BuildContext context) {
    return _PillButton(
      label: AppLocalizations.of(context).settingsDeleteAccount,
      danger: true,
      busy: _deleting,
      onTap: _deleting ? null : _confirmAndDelete,
    );
  }
}

class _LanguageRow extends ConsumerWidget {
  const _LanguageRow();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final code = ref.watch(localeProvider.select((l) => l.languageCode));
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 8, 8, 8),
      child: Row(
        children: [
          Expanded(
            child: Text(
              l10n.settingsLanguage,
              style: Theme.of(context)
                  .textTheme
                  .bodyLarge
                  ?.copyWith(fontWeight: FontWeight.w600),
            ),
          ),
          SizedBox(
            width: 200,
            child: SegmentedPills<String>(
              height: 44,
              options: const {'pl': 'Polski', 'en': 'English'},
              selected: code,
              onChanged: (value) => setLocale(ref, Locale(value)),
            ),
          ),
        ],
      ),
    );
  }
}

/// System / light / dark. Three options don't fit next to the label, so the
/// pills go full width below it.
class _ThemeRow extends ConsumerWidget {
  const _ThemeRow();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final mode = ref.watch(themeModeProvider);
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 12, 8, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            l10n.settingsTheme,
            style: Theme.of(context)
                .textTheme
                .bodyLarge
                ?.copyWith(fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 10),
          SegmentedPills<ThemeMode>(
            height: 44,
            options: {
              ThemeMode.system: l10n.settingsThemeSystem,
              ThemeMode.light: l10n.settingsThemeLight,
              ThemeMode.dark: l10n.settingsThemeDark,
            },
            selected: mode,
            onChanged: (value) => setThemeMode(ref, value),
          ),
        ],
      ),
    );
  }
}

/// Confirmation for account deletion. Pops the typed password ('' for Google
/// accounts) or null when cancelled. Owns its controller, so it is disposed
/// only after the closing animation.
class _DeleteAccountDialog extends StatefulWidget {
  const _DeleteAccountDialog({required this.usesPassword});

  final bool usesPassword;

  @override
  State<_DeleteAccountDialog> createState() => _DeleteAccountDialogState();
}

class _DeleteAccountDialogState extends State<_DeleteAccountDialog> {
  final _passwordCtrl = TextEditingController();

  @override
  void dispose() {
    _passwordCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return AlertDialog(
      title: Text(l10n.settingsDeleteAccountTitle),
      // scrollable: long text + password field + keyboard (landscape, large
      // fonts) overflowed and could push the button off-screen
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(l10n.settingsDeleteAccountBody),
            const SizedBox(height: 12),
            // Re-authentication: the server only deletes after a fresh login.
            Text(
              widget.usesPassword
                  ? l10n.settingsDeleteAccountPasswordHint
                  : l10n.settingsDeleteAccountGoogleHint,
              style: Theme.of(context).textTheme.bodySmall,
            ),
            if (widget.usesPassword) ...[
              const SizedBox(height: 8),
              TextField(
                controller: _passwordCtrl,
                obscureText: true,
                autofocus: true,
                decoration: InputDecoration(labelText: l10n.authPassword),
              ),
            ],
          ],
        ),
      ),
      actions: [
        DialogActions(
          cancelLabel: l10n.commonCancel,
          actionLabel: l10n.settingsDeleteAccountConfirm,
          onCancel: () => Navigator.pop(context),
          onAction: () => Navigator.pop(context, _passwordCtrl.text),
        ),
      ],
    );
  }
}
