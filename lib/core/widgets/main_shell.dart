import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../services/error_reporter.dart';
import '../utils/network_error.dart';
import '../utils/save_with_timeout.dart';
import '../providers/auth_provider.dart';
import '../../features/calendar_sync/data/calendar_sync.dart';
import '../../features/calendar_sync/presentation/calendar_sync_row.dart';
import '../../features/events/data/calendar_providers.dart';
import '../../features/pets/data/pet_repository.dart';
import '../../features/pets/domain/pet_model.dart';
import '../../l10n/app_localizations.dart';
import '../../shared/widgets/dialog_actions.dart';
import '../../shared/widgets/emphasized_text.dart';
import '../../shared/widgets/paw_svg_icon.dart';
import '../router/app_router.dart';
import '../theme/app_theme.dart';

/// Index of the active bottom-nav tab (home, pets, calendar, settings), so
/// kept-alive tabs can react to being left – e.g. reset scroll positions.
final shellTabIndexProvider = StateProvider<int>((ref) => 0);

class MainShell extends ConsumerStatefulWidget {
  const MainShell({super.key, required this.navigationShell});

  /// The tab container from `StatefulShellRoute.indexedStack` – keeps every
  /// tab's widget tree alive between switches.
  final StatefulNavigationShell navigationShell;

  @override
  ConsumerState<MainShell> createState() => _MainShellState();
}

class _MainShellState extends ConsumerState<MainShell> {
  final Set<String> _shownPetIds = {};
  final List<Pet> _pendingInvites = [];
  bool _showingDialog = false;

  @override
  void initState() {
    super.initState();
    // Handle invites already loaded before the shell was built –
    // ref.listen fires only on changes, so without this they could be missed.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final current = ref.read(pendingInvitesProvider).valueOrNull ?? [];
      if (current.isNotEmpty) _handleInvites(current);
      _offerCalendarSync();
    });
  }

  bool _calendarOfferChecked = false;

  /// Offers calendar sync once per device (first time in the app, or the
  /// first launch after updating to a version with it). Waits for the
  /// invite dialogs, so two dialogs never stack.
  Future<void> _offerCalendarSync() async {
    if (_calendarOfferChecked || _showingDialog || _pendingInvites.isNotEmpty) {
      return;
    }
    _calendarOfferChecked = true;
    // Called unawaited – nothing may escape, and a failure must not leave
    // `_showingDialog` set, or invite dialogs would never show again.
    var shown = false;
    try {
      final settings = await ref.read(calendarSyncSettingsProvider.future);
      if (!await shouldOfferCalendarSync(settings) || !mounted) return;
      if (_showingDialog) {
        // An invite came in meanwhile – try again after it.
        _calendarOfferChecked = false;
        return;
      }
      _showingDialog = shown = true;
      await _showCalendarSyncOffer();
    } catch (e, st) {
      reportError(e, st, 'calendar sync offer failed');
    } finally {
      if (shown) {
        _showingDialog = false;
        if (mounted) _processNextInvite();
      }
    }
  }

  Future<void> _showCalendarSyncOffer() async {
    final l10n = AppLocalizations.of(context);
    final accepted = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        title: Text(l10n.calendarSyncOfferTitle),
        content: Text(l10n.calendarSyncOfferBody),
        actions: [
          DialogActions(
            cancelLabel: l10n.calendarSyncOfferLater,
            actionLabel: l10n.calendarSyncOfferEnable,
            onCancel: () => Navigator.pop(ctx, false),
            onAction: () => Navigator.pop(ctx, true),
          ),
        ],
      ),
    );
    // Asked once, whatever the answer – Settings has the switch.
    await markCalendarSyncOffered();
    if (accepted == true && mounted) {
      try {
        await enableCalendarSync(context, ref);
      } catch (e, st) {
        reportError(e, st, 'calendar sync offer failed');
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text(l10n.commonError),
            behavior: SnackBarBehavior.floating,
          ));
        }
      }
    }
  }

  void _handleInvites(List<Pet> invites) {
    if (!mounted) return;
    // No local notification here: the app is in the foreground and the dialog
    // below is shown anyway; the push from `onPetInvite` covers the closed app.
    // (A local one used to fire on every launch while the invite was pending,
    // on top of the push.)
    for (final pet in invites) {
      if (_shownPetIds.contains(pet.id)) continue;
      _shownPetIds.add(pet.id);
      _pendingInvites.add(pet);
    }
    if (_pendingInvites.isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _processNextInvite();
      });
    }
  }

  Future<void> _processNextInvite() async {
    if (_showingDialog || !mounted) return;
    if (_pendingInvites.isEmpty) {
      _offerCalendarSync();
      return;
    }
    _showingDialog = true;
    final pet = _pendingInvites.removeAt(0);
    await _showInviteDialog(pet);
    _showingDialog = false;
    if (mounted) _processNextInvite();
  }

  Future<void> _showInviteDialog(Pet pet) async {
    if (!mounted) return;
    final l10n = AppLocalizations.of(context);
    final repo = ref.read(petRepositoryProvider);
    final myUid = ref.read(authUserProvider).valueOrNull?.uid;
    final inviter = myUid == null ? null : pet.inviters[myUid];

    final accepted = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        title: Text(l10n.petInviteTitle),
        // Say who invited (set by the invite function); older invites
        // without that info keep the generic text.
        content: EmphasizedText(
          value: pet.name,
          text: (name) => inviter != null && inviter.isNotEmpty
              ? l10n.petInviteBodyFrom(inviter, name)
              : l10n.petInviteBody(name),
        ),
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

    var failed = false;
    try {
      if (accepted == true) {
        await repo.acceptInvite(pet.id);
      } else if (accepted == false) {
        // Bounded: offline the ack never comes and further invites (and
        // the calendar offer) would wait for it.
        await saveWithTimeout(repo.declineInvite(pet.id));
      }
    } catch (e, st) {
      // Used to be swallowed silently – the user thought they had joined.
      reportError(e, st, 'Invite response failed');
      failed = true;
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(errorMessage(l10n, e)),
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    }
    // accepted == null → dialog dismissed another way (e.g. back); the invite
    // stays in invitedIds and will reappear on the next launch. Same after a
    // failure, so the user can retry.
    if ((accepted == null || failed) && mounted) {
      // allow it to be shown again in this session
      _shownPetIds.remove(pet.id);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    // Listen for new co-care invites
    ref.listen<AsyncValue<List<Pet>>>(
      pendingInvitesProvider,
      (_, next) => next.whenData(_handleInvites),
    );

    final shell = widget.navigationShell;
    // Branch order in app_router.dart: home, pets, calendar, settings.
    final selectedIndex = shell.currentIndex;
    // Mirrored after the frame: tabs also change without a tap (context.go).
    if (ref.read(shellTabIndexProvider) != selectedIndex) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          ref.read(shellTabIndexProvider.notifier).state = selectedIndex;
        }
      });
    }
    final isCalendar = selectedIndex == 2;
    final calendarDate = isCalendar ? ref.watch(calendarSelectedDayProvider) : null;

    // (Pet detail lives outside the shell and has its own add button with the
    // petId preset, so the shell FAB never needs to pass one.)
    void onAdd() {
      final date = calendarDate ?? (isCalendar ? DateTime.now() : null);
      final query = date == null
          ? ''
          : '?date=${Uri.encodeComponent(date.toIso8601String())}';
      context.push('${AppRoutes.eventAdd}$query');
    }

    return Scaffold(
      // The bar floats over the content; lists keep [kFloatingNavClearance]
      // of bottom padding so their last row can scroll above it.
      extendBody: true,
      body: shell,
      bottomNavigationBar: _FloatingNavBar(
        selectedIndex: selectedIndex,
        // Tapping the active tab again returns it to its root screen.
        onTap: (i) => shell.goBranch(i, initialLocation: i == shell.currentIndex),
        onAdd: onAdd,
        labels: [l10n.navHome, l10n.navPets, l10n.navCalendar, l10n.navSettings],
        addTooltip: l10n.eventsAddButton,
      ),
    );
  }
}

/// Bottom padding a tab's scrollable needs so its last item clears the
/// floating navigation bar.
const double kFloatingNavClearance = 110;

/// Dark full-width bottom bar: four tabs and the gradient "add" button in the
/// middle.
/// The active tab is a translucent pill with a light-violet icon, so it reads
/// differently from the solid gradient circle of the add button.
class _FloatingNavBar extends StatelessWidget {
  const _FloatingNavBar({
    required this.selectedIndex,
    required this.onTap,
    required this.onAdd,
    required this.labels,
    required this.addTooltip,
  });

  final int selectedIndex;
  final ValueChanged<int> onTap;
  final VoidCallback onAdd;
  final List<String> labels;
  final String addTooltip;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);

    Widget item(int index, Widget Function(Color color) icon) => _NavItem(
          label: labels[index],
          selected: selectedIndex == index,
          onTap: () => onTap(index),
          icon: icon,
        );

    // Full-width bar flush with the bottom edge; the background extends under
    // the system gesture area while the items stay above it (SafeArea inside).
    return Container(
      decoration: BoxDecoration(
        color: colors.navBg,
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.18),
            blurRadius: 20,
            offset: const Offset(0, -4),
          ),
        ],
      ),
      child: SafeArea(
        top: false,
        child: Container(
          height: 60,
          padding: const EdgeInsets.symmetric(
              horizontal: AppTheme.screenGutter),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceAround,
            children: [
              item(0, (c) => Icon(Icons.home_rounded, size: 26, color: c)),
              item(1, (c) => PawSvgIcon(size: 24, color: c)),
              _AddButton(onTap: onAdd, tooltip: addTooltip),
              item(2, (c) => Icon(Icons.calendar_month_rounded, size: 24, color: c)),
              item(3, (c) => Icon(Icons.tune_rounded, size: 24, color: c)),
            ],
          ),
        ),
      ),
    );
  }
}

class _AddButton extends StatelessWidget {
  const _AddButton({required this.onTap, required this.tooltip});

  final VoidCallback onTap;
  final String tooltip;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: Semantics(
        button: true,
        label: tooltip,
        child: GestureDetector(
          onTap: onTap,
          child: Container(
            width: 50,
            height: 50,
            decoration: BoxDecoration(
              gradient: AppTheme.gradientAccent,
              shape: BoxShape.circle,
              boxShadow: [
                BoxShadow(
                  color: AppTheme.accentBright.withValues(alpha: 0.55),
                  blurRadius: 14,
                  offset: const Offset(0, 4),
                ),
              ],
            ),
            child: const Icon(Icons.add_rounded, color: Colors.white, size: 28),
          ),
        ),
      ),
    );
  }
}

class _NavItem extends StatelessWidget {
  const _NavItem({
    required this.label,
    required this.selected,
    required this.onTap,
    required this.icon,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;
  final Widget Function(Color color) icon;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return Semantics(
      button: true,
      selected: selected,
      label: label,
      child: Tooltip(
        message: label,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(22),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 180),
            width: 64,
            height: 44,
            decoration: BoxDecoration(
              color: selected ? colors.navActiveBg : Colors.transparent,
              borderRadius: BorderRadius.circular(22),
            ),
            alignment: Alignment.center,
            child: icon(selected ? colors.navActiveIcon : colors.navIcon),
          ),
        ),
      ),
    );
  }
}
