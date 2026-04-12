import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/router/app_router.dart';
import '../../auth/data/user_repository.dart';
import '../../auth/domain/user_model.dart';
import '../../auth/domain/user_role.dart';
import '../../../shared/widgets/gradient_app_bar.dart';

final _allUsersProvider = StreamProvider<List<AppUser>>(
  (ref) => ref.watch(userRepositoryProvider).watchAllUsers(),
);

class AdminScreen extends ConsumerWidget {
  const AdminScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final usersAsync = ref.watch(_allUsersProvider);

    return Scaffold(
      appBar: GradientAppBar(title: const Text('Panel admina')),
      body: Column(
        children: [
          ListTile(
            leading: Icon(Icons.medication_outlined,
                color: Theme.of(context).colorScheme.primary),
            title: const Text('Baza preparatów'),
            subtitle: const Text('Leki, szczepionki, środki odrobaczające'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => context.push(AppRoutes.adminProducts),
          ),
          const Divider(height: 1),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
            child: Align(
              alignment: Alignment.centerLeft,
              child: Text(
                'UŻYTKOWNICY',
                style: Theme.of(context).textTheme.labelSmall?.copyWith(
                      color: Theme.of(context).colorScheme.outline,
                      letterSpacing: 1,
                    ),
              ),
            ),
          ),
          Expanded(child: _usersList(usersAsync)),
        ],
      ),
    );
  }

  Widget _usersList(AsyncValue<List<AppUser>> usersAsync) {
    return usersAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(child: Text(e.toString())),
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
    final repo = ref.read(userRepositoryProvider);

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
        user.isAdmin ? 'Admin' : 'Użytkownik',
        style: Theme.of(context).textTheme.bodySmall?.copyWith(
              color: user.isAdmin
                  ? Theme.of(context).colorScheme.primary
                  : Theme.of(context).colorScheme.outline,
            ),
      ),
      trailing: _RoleDropdown(user: user, onChanged: (role) => repo.setRole(user.id, role)),
    );
  }
}

class _RoleDropdown extends StatelessWidget {
  const _RoleDropdown({required this.user, required this.onChanged});
  final AppUser user;
  final ValueChanged<UserRole> onChanged;

  @override
  Widget build(BuildContext context) {
    return DropdownButton<UserRole>(
      value: user.role,
      underline: const SizedBox.shrink(),
      isDense: true,
      items: const [
        DropdownMenuItem(value: UserRole.user, child: Text('Użytkownik')),
        DropdownMenuItem(value: UserRole.admin, child: Text('Admin')),
      ],
      onChanged: (v) {
        if (v != null) onChanged(v);
      },
    );
  }
}
