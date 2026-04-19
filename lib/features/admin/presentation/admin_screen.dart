import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/providers/user_provider.dart';
import '../../../core/router/app_router.dart';
import '../../../l10n/app_localizations.dart';
import '../../auth/domain/user_model.dart';
import '../../auth/domain/user_role.dart';
import '../../../shared/widgets/dialog_actions.dart';
import '../../../shared/widgets/error_view.dart';
import '../../../shared/widgets/gradient_app_bar.dart';
import '../data/admin_providers.dart';
import '../data/admin_repository.dart';
import '../domain/i_admin_repository.dart';

class AdminScreen extends ConsumerWidget {
  const AdminScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final profile = ref.watch(currentUserProfileProvider).valueOrNull;
    if (profile == null || !profile.isAdmin) {
      return Scaffold(
        appBar: GradientAppBar(),
        body: const Center(child: Icon(Icons.lock_outline, size: 48)),
      );
    }

    final l10n = AppLocalizations.of(context);
    final usersAsync = ref.watch(allUsersProvider);

    final privacyUrl = ref.watch(privacyPolicyUrlProvider).valueOrNull;
    final minVersion = ref.watch(minVersionCodeProvider).valueOrNull ?? 0;

    return Scaffold(
      appBar: GradientAppBar(title: Text(l10n.adminTitle)),
      body: SafeArea(top: false, child: Column(
        children: [
          ListTile(
            leading: Icon(Icons.medication_outlined,
                color: Theme.of(context).colorScheme.primary),
            title: Text(l10n.adminProductsTitle),
            subtitle: Text(l10n.adminProductsSubtitle),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => context.push(AppRoutes.adminProducts),
          ),
          const Divider(height: 1),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
            child: Align(
              alignment: Alignment.centerLeft,
              child: Text(
                l10n.adminPrivacyPolicySection,
                style: Theme.of(context).textTheme.labelSmall?.copyWith(
                      color: Theme.of(context).colorScheme.outline,
                      letterSpacing: 1,
                    ),
              ),
            ),
          ),
          ListTile(
            leading: Icon(Icons.privacy_tip_outlined,
                color: Theme.of(context).colorScheme.primary),
            title: Text(l10n.adminPrivacyPolicyUrl),
            subtitle: privacyUrl != null && privacyUrl.isNotEmpty
                ? Text(privacyUrl,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.bodySmall)
                : null,
            trailing: const Icon(Icons.edit_outlined),
            onTap: () => showDialog<void>(
              context: context,
              builder: (_) => _PrivacyUrlDialog(
                repo: ref.read(adminRepositoryProvider),
                currentUrl: privacyUrl,
              ),
            ),
          ),
          const Divider(height: 1),
          ListTile(
            leading: Icon(Icons.system_update_outlined,
                color: Theme.of(context).colorScheme.primary),
            title: Text(l10n.adminMinVersionCode),
            subtitle: Text(
              minVersion > 0 ? minVersion.toString() : '—',
              style: Theme.of(context).textTheme.bodySmall,
            ),
            trailing: const Icon(Icons.edit_outlined),
            onTap: () => showDialog<void>(
              context: context,
              builder: (_) => _MinVersionDialog(
                repo: ref.read(adminRepositoryProvider),
                current: minVersion,
              ),
            ),
          ),
          const Divider(height: 1),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
            child: Align(
              alignment: Alignment.centerLeft,
              child: Text(
                l10n.adminUsersSection,
                style: Theme.of(context).textTheme.labelSmall?.copyWith(
                      color: Theme.of(context).colorScheme.outline,
                      letterSpacing: 1,
                    ),
              ),
            ),
          ),
          Expanded(child: _usersList(usersAsync)),
        ],
      )),
    );
  }

  Widget _usersList(AsyncValue<List<AppUser>> usersAsync) {
    return usersAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => ErrorView(error: e),
        data: (users) => ListView.separated(
          padding: const EdgeInsets.symmetric(vertical: 8),
          itemCount: users.length,
          separatorBuilder: (_, __) => const Divider(height: 1),
          itemBuilder: (_, i) => _UserTile(user: users[i]),
        ),
      );
  }
}

class _UserTile extends ConsumerWidget {
  const _UserTile({required this.user});
  final AppUser user;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final repo = ref.read(adminRepositoryProvider);

    return ListTile(
      leading: CircleAvatar(
        backgroundColor: user.isAdmin
            ? Theme.of(context).colorScheme.primary
            : Theme.of(context).colorScheme.secondaryContainer,
        child: Icon(
          user.isAdmin ? Icons.admin_panel_settings : Icons.person_outline,
          size: 20,
          color: user.isAdmin
              ? Theme.of(context).colorScheme.onPrimary
              : Theme.of(context).colorScheme.onSecondaryContainer,
        ),
      ),
      title: Text(
        user.email,
        style: Theme.of(context).textTheme.bodyMedium,
      ),
      subtitle: Text(
        user.isAdmin ? l10n.adminRoleAdmin : l10n.adminRoleUser,
        style: Theme.of(context).textTheme.bodySmall?.copyWith(
              color: user.isAdmin
                  ? Theme.of(context).colorScheme.primary
                  : Theme.of(context).colorScheme.outline,
            ),
      ),
      trailing: _RoleDropdown(user: user, onChanged: (role) => repo.setUserRole(user.id, role)),
    );
  }
}

// ── Dialog: URL polityki prywatności ─────────────────────────────────────────

class _PrivacyUrlDialog extends StatefulWidget {
  const _PrivacyUrlDialog({required this.repo, this.currentUrl});
  final IAdminRepository repo;
  final String? currentUrl;

  @override
  State<_PrivacyUrlDialog> createState() => _PrivacyUrlDialogState();
}

class _PrivacyUrlDialogState extends State<_PrivacyUrlDialog> {
  late final TextEditingController _ctrl;
  final _formKey = GlobalKey<FormState>();
  bool _loading = false;

  @override
  void initState() {
    super.initState();
    _ctrl = TextEditingController(text: widget.currentUrl ?? '');
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return AlertDialog(
      title: Text(l10n.adminPrivacyPolicyUrl),
      content: Form(
        key: _formKey,
        child: TextFormField(
          controller: _ctrl,
          keyboardType: TextInputType.url,
          autofocus: true,
          decoration: InputDecoration(hintText: l10n.adminPrivacyPolicyUrlHint),
          validator: (v) {
            if (v == null || v.trim().isEmpty) return l10n.formFieldRequired;
            final uri = Uri.tryParse(v.trim());
            if (uri == null || !uri.hasScheme) return l10n.adminPrivacyPolicyUrlInvalid;
            return null;
          },
        ),
      ),
      actions: [
        DialogActions(
          cancelLabel: l10n.commonCancel,
          actionLabel: l10n.commonSave,
          loading: _loading,
          onCancel: () => Navigator.pop(context),
          onAction: () async {
            if (!_formKey.currentState!.validate()) return;
            setState(() => _loading = true);
            final navigator = Navigator.of(context);
            final messenger = ScaffoldMessenger.of(context);
            try {
              await widget.repo.setPrivacyPolicyUrl(_ctrl.text.trim());
              if (mounted) {
                navigator.pop();
                messenger.showSnackBar(
                  SnackBar(content: Text(l10n.adminPrivacyPolicyUrlSaved)),
                );
              }
            } catch (e) {
              if (mounted) {
                setState(() => _loading = false);
                messenger.showSnackBar(
                  SnackBar(content: Text(e.toString()), backgroundColor: Colors.red),
                );
              }
            }
          },
        ),
      ],
    );
  }
}

// ── Dialog: minimalny versionCode ────────────────────────────────────────────

class _MinVersionDialog extends StatefulWidget {
  const _MinVersionDialog({required this.repo, required this.current});
  final IAdminRepository repo;
  final int current;

  @override
  State<_MinVersionDialog> createState() => _MinVersionDialogState();
}

class _MinVersionDialogState extends State<_MinVersionDialog> {
  late final TextEditingController _ctrl;
  final _formKey = GlobalKey<FormState>();
  bool _loading = false;

  @override
  void initState() {
    super.initState();
    _ctrl = TextEditingController(
        text: widget.current > 0 ? widget.current.toString() : '');
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return AlertDialog(
      title: Text(l10n.adminMinVersionCode),
      content: Form(
        key: _formKey,
        child: TextFormField(
          controller: _ctrl,
          keyboardType: TextInputType.number,
          autofocus: true,
          decoration: InputDecoration(hintText: l10n.adminMinVersionCodeHint),
          validator: (v) {
            if (v == null || v.trim().isEmpty) return l10n.formFieldRequired;
            if (int.tryParse(v.trim()) == null) return l10n.adminMinVersionCodeInvalid;
            return null;
          },
        ),
      ),
      actions: [
        DialogActions(
          cancelLabel: l10n.commonCancel,
          actionLabel: l10n.commonSave,
          loading: _loading,
          onCancel: () => Navigator.pop(context),
          onAction: () async {
            if (!_formKey.currentState!.validate()) return;
            setState(() => _loading = true);
            final navigator = Navigator.of(context);
            final messenger = ScaffoldMessenger.of(context);
            try {
              await widget.repo.setMinVersionCode(int.parse(_ctrl.text.trim()));
              if (mounted) {
                navigator.pop();
                messenger.showSnackBar(
                  SnackBar(content: Text(l10n.adminMinVersionCodeSaved)),
                );
              }
            } catch (e) {
              if (mounted) {
                setState(() => _loading = false);
                messenger.showSnackBar(
                  SnackBar(content: Text(e.toString()), backgroundColor: Colors.red),
                );
              }
            }
          },
        ),
      ],
    );
  }
}

// ── Lista użytkowników ────────────────────────────────────────────────────────

class _RoleDropdown extends StatelessWidget {
  const _RoleDropdown({required this.user, required this.onChanged});
  final AppUser user;
  final ValueChanged<UserRole> onChanged;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return DropdownButton<UserRole>(
      value: user.role,
      underline: const SizedBox.shrink(),
      isDense: true,
      items: [
        DropdownMenuItem(value: UserRole.user, child: Text(l10n.adminRoleUser)),
        DropdownMenuItem(value: UserRole.admin, child: Text(l10n.adminRoleAdmin)),
      ],
      onChanged: (v) {
        if (v != null) onChanged(v);
      },
    );
  }
}
