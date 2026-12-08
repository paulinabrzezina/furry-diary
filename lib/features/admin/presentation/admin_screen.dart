import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/providers/user_provider.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/router/app_router.dart';
import '../../../core/services/error_reporter.dart';
import '../../../core/utils/network_error.dart';
import '../../../core/utils/save_with_timeout.dart';
import '../../../l10n/app_localizations.dart';
import '../../auth/domain/user_model.dart';
import '../../auth/domain/user_role.dart';
import '../../../shared/widgets/dialog_actions.dart';
import '../../../shared/widgets/error_view.dart';
import '../../../shared/widgets/gradient_app_bar.dart';
import '../../../shared/widgets/grouped_card.dart';
import '../data/admin_providers.dart';
import '../data/admin_repository.dart';
import '../domain/i_admin_repository.dart';
import '../domain/test_accounts.dart';

class AdminScreen extends ConsumerWidget {
  const AdminScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final profile = ref.watch(currentUserProfileProvider).valueOrNull;
    if (profile == null || !profile.isAdmin) {
      return const Scaffold(
        appBar: GradientAppBar(),
        body: Center(child: Icon(Icons.lock_outline, size: 48)),
      );
    }

    final l10n = AppLocalizations.of(context);
    final usersAsync = ref.watch(allUsersProvider);

    final privacyUrl = ref.watch(privacyPolicyUrlProvider).valueOrNull;
    final minVersion = ref.watch(minVersionCodeProvider).valueOrNull ?? 0;

    final editIcon = Padding(
      padding: const EdgeInsets.only(right: 6),
      child: Icon(Icons.edit_outlined,
          size: 20, color: Theme.of(context).colorScheme.onSurfaceVariant),
    );

    return Scaffold(
      appBar: GradientAppBar(title: Text(l10n.adminTitle)),
      body: SafeArea(
        top: false,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(AppTheme.screenGutter, 0, AppTheme.screenGutter, 24),
          children: [
            const SizedBox(height: 8),
            GroupCard(children: [
              GroupRow(
                icon: Icons.medication_outlined,
                title: l10n.adminProductsTitle,
                subtitle: l10n.adminProductsSubtitle,
                onTap: () => context.push(AppRoutes.adminProducts),
              ),
              GroupRow(
                icon: Icons.local_hospital_outlined,
                title: l10n.adminClinicsTitle,
                subtitle: l10n.adminClinicsSubtitle,
                onTap: () => context.push(AppRoutes.adminClinics),
              ),
            ]),

            SectionLabel(l10n.adminPrivacyPolicySection),
            GroupCard(children: [
              GroupRow(
                icon: Icons.privacy_tip_outlined,
                title: l10n.adminPrivacyPolicyUrl,
                subtitle: privacyUrl != null && privacyUrl.isNotEmpty
                    ? privacyUrl
                    : null,
                trailing: editIcon,
                onTap: () => showDialog<void>(
                  context: context,
                  builder: (_) => _PrivacyUrlDialog(
                    repo: ref.read(adminRepositoryProvider),
                    currentUrl: privacyUrl,
                  ),
                ),
              ),
              GroupRow(
                icon: Icons.system_update_outlined,
                title: l10n.adminMinVersionCode,
                subtitle: minVersion > 0 ? minVersion.toString() : '–',
                trailing: editIcon,
                onTap: () => showDialog<void>(
                  context: context,
                  builder: (_) => _MinVersionDialog(
                    repo: ref.read(adminRepositoryProvider),
                    current: minVersion,
                  ),
                ),
              ),
            ]),

            SectionLabel(l10n.adminUsersSection),
            usersAsync.when(
              loading: () => const Padding(
                padding: EdgeInsets.all(24),
                child: Center(child: CircularProgressIndicator()),
              ),
              error: (e, _) => ErrorView(error: e),
              // Google's pre-launch report robots are left out.
              data: (users) => GroupCard(
                children: [
                  for (final u in users)
                    if (!isTestLabAccount(u.email)) _UserTile(user: u),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _UserTile extends ConsumerStatefulWidget {
  const _UserTile({required this.user});
  final AppUser user;

  @override
  ConsumerState<_UserTile> createState() => _UserTileState();
}

class _UserTileState extends ConsumerState<_UserTile> {
  bool _deleting = false;

  Future<void> _confirmDelete(AppLocalizations l10n) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(l10n.adminUserDeleteTitle),
        content: Text(l10n.adminUserDeleteConfirm(widget.user.email)),
        actions: [
          DialogActions(
            cancelLabel: l10n.commonCancel,
            actionLabel: l10n.commonDelete,
            onCancel: () => Navigator.pop(ctx, false),
            onAction: () => Navigator.pop(ctx, true),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() => _deleting = true);
    final messenger = ScaffoldMessenger.of(context);
    final errorColor = Theme.of(context).colorScheme.error;
    try {
      await ref.read(adminRepositoryProvider).deleteUser(widget.user.id);
    } catch (e, st) {
      reportError(e, st, 'Admin user deletion failed');
      messenger.showSnackBar(SnackBar(
          content: Text(errorMessage(l10n, e)), backgroundColor: errorColor));
    } finally {
      if (mounted) setState(() => _deleting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final repo = ref.read(adminRepositoryProvider);
    final currentUid = FirebaseAuth.instance.currentUser?.uid;
    final isSelf = widget.user.id == currentUid;

    final scheme = Theme.of(context).colorScheme;

    return GroupRow(
      leading: Container(
        width: 38,
        height: 38,
        decoration: BoxDecoration(
          color: widget.user.isAdmin ? scheme.primary : AppColors.of(context).track,
          shape: BoxShape.circle,
        ),
        child: Icon(
          widget.user.isAdmin
              ? Icons.admin_panel_settings_outlined
              : Icons.person_outline,
          size: 20,
          color: widget.user.isAdmin ? scheme.onPrimary : scheme.onSurfaceVariant,
        ),
      ),
      title: widget.user.email,
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          _RoleDropdown(
            user: widget.user,
            onChanged: (role) => repo.setUserRole(widget.user.id, role),
          ),
          const SizedBox(width: 4),
          // Own account can't be deleted – an empty slot keeps the role
          // pills aligned with the other rows.
          if (isSelf)
            const SizedBox(width: 48)
          else
            _deleting
                ? const SizedBox(
                    width: 48,
                    child: Center(
                      child: SizedBox.square(
                        dimension: 20,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      ),
                    ),
                  )
                : IconButton(
                    icon: Icon(
                      Icons.delete_forever_outlined,
                      size: 20,
                      color: Theme.of(context).colorScheme.error,
                    ),
                    tooltip: l10n.adminUserDeleteTitle,
                    onPressed: () => _confirmDelete(l10n),
                  ),
        ],
      ),
    );
  }
}

// ── Dialog: privacy policy URL ───────────────────────────────────────────────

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
            final errorColor = Theme.of(context).colorScheme.error;
            try {
              await saveWithTimeout(
                  widget.repo.setPrivacyPolicyUrl(_ctrl.text.trim()));
              if (mounted) {
                navigator.pop();
                messenger.showSnackBar(
                  SnackBar(content: Text(l10n.adminPrivacyPolicyUrlSaved)),
                );
              }
            } catch (e, st) {
              reportError(e, st, 'Saving privacy policy URL failed');
              if (mounted) {
                setState(() => _loading = false);
                messenger.showSnackBar(
                  SnackBar(content: Text(errorMessage(l10n, e)), backgroundColor: errorColor),
                );
              }
            }
          },
        ),
      ],
    );
  }
}

// ── Dialog: minimum versionCode ──────────────────────────────────────────────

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
            final errorColor = Theme.of(context).colorScheme.error;
            try {
              await saveWithTimeout(
                  widget.repo.setMinVersionCode(int.parse(_ctrl.text.trim())));
              if (mounted) {
                navigator.pop();
                messenger.showSnackBar(
                  SnackBar(content: Text(l10n.adminMinVersionCodeSaved)),
                );
              }
            } catch (e, st) {
              reportError(e, st, 'Saving min version code failed');
              if (mounted) {
                setState(() => _loading = false);
                messenger.showSnackBar(
                  SnackBar(content: Text(errorMessage(l10n, e)), backgroundColor: errorColor),
                );
              }
            }
          },
        ),
      ],
    );
  }
}

// ── User list ─────────────────────────────────────────────────────────────────

class _RoleDropdown extends StatelessWidget {
  const _RoleDropdown({required this.user, required this.onChanged});
  final AppUser user;
  final ValueChanged<UserRole> onChanged;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    final isAdmin = user.role == UserRole.admin;
    // Role as a small pill: accent tint for admins, track grey for users.
    return Container(
      padding: const EdgeInsets.only(left: 10, right: 4),
      decoration: BoxDecoration(
        color: isAdmin ? scheme.primaryContainer : AppColors.of(context).track,
        borderRadius: BorderRadius.circular(12),
      ),
      child: DropdownButton<UserRole>(
      value: user.role,
      underline: const SizedBox.shrink(),
      isDense: true,
      borderRadius: BorderRadius.circular(16),
      icon: const Icon(Icons.expand_more_rounded, size: 18),
      style: Theme.of(context).textTheme.labelLarge?.copyWith(
            fontWeight: FontWeight.w700,
            color: isAdmin ? scheme.onPrimaryContainer : scheme.onSurface,
          ),
      items: [
        DropdownMenuItem(value: UserRole.user, child: Text(l10n.adminRoleUser)),
        DropdownMenuItem(value: UserRole.admin, child: Text(l10n.adminRoleAdmin)),
      ],
      onChanged: (v) {
        if (v != null) onChanged(v);
      },
      ),
    );
  }
}
