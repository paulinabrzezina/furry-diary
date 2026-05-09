import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../features/events/data/calendar_providers.dart';
import '../../features/pets/data/pet_repository.dart';
import '../../l10n/app_localizations.dart';
import '../../shared/widgets/dialog_actions.dart';
import '../../shared/widgets/paw_svg_icon.dart';
import '../router/app_router.dart';
import '../services/notification_service.dart';

class MainShell extends ConsumerStatefulWidget {
  const MainShell({super.key, required this.child});

  final Widget child;

  @override
  ConsumerState<MainShell> createState() => _MainShellState();
}

class _MainShellState extends ConsumerState<MainShell> {
  final Set<String> _shownDocIds = {};
  final List<Map<String, dynamic>> _pendingInvites = [];
  bool _showingDialog = false;


  Future<void> _processNextInvite() async {
    if (_pendingInvites.isEmpty || _showingDialog || !mounted) return;
    _showingDialog = true;
    final n = _pendingInvites.removeAt(0);
    await _showInviteDialog(n);
    _showingDialog = false;
    if (mounted) _processNextInvite();
  }

  Future<void> _showInviteDialog(Map<String, dynamic> n) async {
    if (!mounted) return;
    final docId = n['_docId'] as String;
    final petId = n['petId'] as String? ?? '';
    final petName = n['petName'] as String? ?? '';
    final fromEmail = n['fromEmail'] as String? ?? '';
    final l10n = AppLocalizations.of(context);
    final repo = ref.read(petRepositoryProvider);

    final accepted = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        title: Text(l10n.petInviteTitle),
        content: Text(l10n.notificationNewPetBody(fromEmail, petName)),
        actions: [
          DialogActions(
            cancelLabel: l10n.petInviteReject,
            actionLabel: l10n.petInviteAccept,
            onCancel: () => Navigator.pop(ctx, false),
            onAction: () => Navigator.pop(ctx, true),
          ),
        ],
      ),
    );

    if (!mounted) return;

    if (accepted == true) {
      await repo.markNotificationRead(docId);
    } else if (accepted == false) {
      if (petId.isNotEmpty) {
        try {
          await repo.leavePet(petId);
        } catch (_) {}
      }
      await repo.markNotificationRead(docId);
    }
    // accepted == null → dialog zamknięty inaczej (np. back), spróbuj ponownie przy kolejnym uruchomieniu
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);

    // Nasłuch na powiadomienia o udostępnionych zwierzakach
    ref.listen<AsyncValue<List<Map<String, dynamic>>>>(
      pendingNotificationsProvider,
      (_, next) {
        next.whenData((notifications) {
          for (final n in notifications) {
            final docId = n['_docId'] as String;
            if (_shownDocIds.contains(docId)) continue;
            _shownDocIds.add(docId);

            final petName = n['petName'] as String? ?? '';
            final fromEmail = n['fromEmail'] as String? ?? '';

            // Powiadomienie systemowe
            final notifId = docId.hashCode & 0x7FFFFFFF;
            ref.read(notificationServiceProvider).showNow(
              id: notifId,
              title: l10n.notificationNewPetTitle,
              body: l10n.notificationNewPetBody(fromEmail, petName),
            );

            // Zakolejkuj dialog akceptacji/odrzucenia
            _pendingInvites.add(n);
          }
          if (_pendingInvites.isNotEmpty) {
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (mounted) _processNextInvite();
            });
          }
        });
      },
    );

    final child = widget.child;
    final location = GoRouterState.of(context).matchedLocation;
    final isCalendar = location.startsWith(AppRoutes.calendar);
    final calendarDate = isCalendar ? ref.watch(calendarSelectedDayProvider) : null;
    final selectedIndex = _indexFromLocation(location);

    void onAdd() {
      final date = calendarDate ?? (isCalendar ? DateTime.now() : null);
      final petId = _petIdFromLocation(location);

      final params = <String, String>{
        if (date != null) 'date': date.toIso8601String(),
        if (petId != null) 'petId': petId,
      };
      final query = params.isEmpty
          ? ''
          : '?${params.entries.map((e) => '${e.key}=${Uri.encodeComponent(e.value)}').join('&')}';
      context.push('${AppRoutes.eventAdd}$query');
    }

    return Scaffold(
      body: child,
      bottomNavigationBar: _CustomNavBar(
        selectedIndex: selectedIndex,
        onTap: (i) => _onTap(context, i),
        onAdd: onAdd,
        addTooltip: l10n.eventsAddButton,
      ),
    );
  }

  int _indexFromLocation(String location) {
    if (location.startsWith(AppRoutes.petsList)) return 1;
    if (location.startsWith('/pets/')) return 1;
    if (location.startsWith(AppRoutes.calendar)) return 2;
    if (location.startsWith(AppRoutes.settings)) return 3;
    return 0;
  }

  /// Wyciąga petId z URL /pets/:petId — zwraca null poza widokiem zwierzaka.
  String? _petIdFromLocation(String location) {
    if (!location.startsWith('/pets/')) return null;
    final segment = location.substring('/pets/'.length).split('/').first;
    if (segment.isEmpty || segment == 'add') return null;
    return segment;
  }

  void _onTap(BuildContext context, int index) {
    switch (index) {
      case 0: context.go(AppRoutes.home);
      case 1: context.go(AppRoutes.petsList);
      case 2: context.go(AppRoutes.calendar);
      case 3: context.go(AppRoutes.settings);
    }
  }
}

class _CustomNavBar extends StatelessWidget {
  const _CustomNavBar({
    required this.selectedIndex,
    required this.onTap,
    required this.onAdd,
    required this.addTooltip,
  });

  final int selectedIndex;
  final ValueChanged<int> onTap;
  final VoidCallback onAdd;
  final String addTooltip;

  static const _gradient = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [Color(0xFF7925B8), Color(0xFF250D4B)],
  );

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final bottomPadding = MediaQuery.of(context).padding.bottom;

    return Stack(
      clipBehavior: Clip.none,
      alignment: Alignment.topCenter,
      children: [
        // Pasek nawigacji
        Container(
          decoration: BoxDecoration(
            color: colorScheme.surface,
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.08),
                blurRadius: 12,
                offset: const Offset(0, -2),
              ),
            ],
          ),
          child: SizedBox(
            height: 64 + bottomPadding,
            child: Padding(
              padding: EdgeInsets.only(bottom: bottomPadding),
              child: Row(
                children: [
                  _NavItem(
                    icon: Icons.home_outlined,
                    selectedIcon: Icons.home,
                    selected: selectedIndex == 0,
                    onTap: () => onTap(0),
                    iconSize: 30,
                  ),
                  _NavItem(
                    svgIcon: true,
                    selected: selectedIndex == 1,
                    onTap: () => onTap(1),
                  ),
                  const Expanded(child: SizedBox()),
                  _NavItem(
                    icon: Icons.calendar_today_outlined,
                    selectedIcon: Icons.calendar_today,
                    selected: selectedIndex == 2,
                    onTap: () => onTap(2),
                  ),
                  _NavItem(
                    icon: Icons.settings_outlined,
                    selectedIcon: Icons.settings,
                    selected: selectedIndex == 3,
                    onTap: () => onTap(3),
                  ),
                ],
              ),
            ),
          ),
        ),
        // Środkowy przycisk — wystaje ponad pasek
        Positioned(
          top: -14,
          child: Tooltip(
            message: addTooltip,
            child: GestureDetector(
              onTap: onAdd,
              child: Container(
                width: 84,
                height: 84,
                decoration: BoxDecoration(
                  color: colorScheme.surface,
                  shape: BoxShape.circle,
                ),
                padding: const EdgeInsets.all(10),
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: _gradient,
                    shape: BoxShape.circle,
                    boxShadow: [
                      BoxShadow(
                        color: const Color(0xFF571C90).withValues(alpha: 0.45),
                        blurRadius: 12,
                        offset: const Offset(0, 4),
                      ),
                    ],
                  ),
                  child: const Icon(Icons.add, color: Colors.white, size: 32),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _NavItem extends StatelessWidget {
  const _NavItem({
    this.icon,
    this.selectedIcon,
    this.svgIcon = false,
    required this.selected,
    required this.onTap,
    this.iconSize = 26,
  });

  final IconData? icon;
  final IconData? selectedIcon;
  final bool svgIcon;
  final bool selected;
  final VoidCallback onTap;
  final double iconSize;

  @override
  Widget build(BuildContext context) {
    final color = selected
        ? const Color(0xFF7925B8)
        : Theme.of(context).colorScheme.onSurfaceVariant;

    return Expanded(
      child: InkWell(
        onTap: onTap,
        customBorder: const CircleBorder(),
        child: Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: Center(
            child: svgIcon
                ? PawSvgIcon(size: iconSize, color: color)
                : Icon(
                    selected ? (selectedIcon ?? icon!) : icon!,
                    size: iconSize,
                    color: color,
                  ),
          ),
        ),
      ),
    );
  }
}
