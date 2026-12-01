import 'package:cloud_firestore/cloud_firestore.dart' show FirebaseException;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/providers/auth_provider.dart';
import '../../../core/services/error_reporter.dart';
import '../../../core/utils/network_error.dart';
import '../../../core/utils/save_with_timeout.dart';
import '../../../core/providers/locale_provider.dart';
import '../../../core/router/app_router.dart';
import '../../../core/utils/date_utils.dart';
import '../../../l10n/app_localizations.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../shared/widgets/error_view.dart';
import '../../../shared/widgets/filter_pills.dart';
import '../../../shared/widgets/pet_photo.dart';
import '../../../shared/widgets/gradient_app_bar.dart';
import '../../../shared/widgets/gradient_button.dart';
import '../../../shared/widgets/dialog_actions.dart';
import '../../../shared/widgets/emphasized_text.dart';
import '../../../shared/widgets/event_tile.dart';
import '../../events/domain/event_model.dart';
import '../../events/domain/event_type.dart';
import '../../weight/data/weight_providers.dart';
import '../../weight/presentation/weight_section.dart';
import '../data/pet_providers.dart';
import '../data/pet_repository.dart';
import '../domain/pet_model.dart';
import '../domain/pet_species.dart';
import '../../../core/theme/app_theme.dart';

/// Choice of deletion scope for a shared pet.
enum _DeleteChoice { cancel, leaveOnly, everyone }

class PetDetailScreen extends ConsumerStatefulWidget {
  const PetDetailScreen({super.key, required this.petId});

  final String petId;

  @override
  ConsumerState<PetDetailScreen> createState() => _PetDetailScreenState();
}

class _PetDetailScreenState extends ConsumerState<PetDetailScreen> {
  int _tabIndex = 0;

  /// Whether only white (card / tab bar) is behind the status bar – then it
  /// needs dark icons; white ones over the photo otherwise. Derived from the
  /// scroll position: with a short list the tab bar never fully pins, so the
  /// sliver's own shrinkOffset/overlapsContent stay at zero.
  bool _whiteUnderStatusBar = false;
  final _scroll = ScrollController();

  void _onScroll() {
    // The photo app bar (full width, 1.2:1) collapses to a status-bar-high
    // strip; FlexibleSpaceBar fades the photo into the surface colour over
    // the last kToolbarHeight of the collapse. Past half of that fade the
    // status bar sits on (almost) plain surface.
    final size = MediaQuery.sizeOf(context);
    final statusBar = MediaQuery.paddingOf(context).top;
    final collapseAt = size.width / 1.2 - statusBar;
    final white = _scroll.offset >= collapseAt - kToolbarHeight / 2;
    if (white != _whiteUnderStatusBar) {
      setState(() => _whiteUnderStatusBar = white);
    }
  }

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_onScroll);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Rotation / window resize changes the photo height – re-evaluate.
    if (_scroll.hasClients) _onScroll();
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _showShareDialog(BuildContext context, Pet pet) async {
    await showDialog<void>(
      context: context,
      builder: (ctx) => _SharePetDialog(pet: pet),
    );
  }

  Future<void> _confirmDelete(
    BuildContext context,
    Pet pet,
    AppLocalizations l10n,
  ) async {
    final repo = ref.read(petRepositoryProvider);
    final isShared = pet.ownerIds.length > 1;

    if (isShared) {
      // Shared pet – let the user choose the deletion scope.
      final choice = await showDialog<_DeleteChoice>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(l10n.commonConfirmDelete),
          content: EmphasizedText(
            value: pet.name,
            text: l10n.petDeleteSharedConfirm,
          ),
          actions: [
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                DialogChoiceButton(
                  label: l10n.petLeaveOnly,
                  onPressed: () => Navigator.pop(ctx, _DeleteChoice.leaveOnly),
                ),
                const SizedBox(height: 10),
                DialogChoiceButton(
                  label: l10n.petDeleteForEveryone,
                  style: DialogChoiceStyle.danger,
                  onPressed: () => Navigator.pop(ctx, _DeleteChoice.everyone),
                ),
                const SizedBox(height: 10),
                DialogChoiceButton(
                  label: l10n.commonCancel,
                  onPressed: () => Navigator.pop(ctx, _DeleteChoice.cancel),
                ),
              ],
            ),
          ],
        ),
      );
      if (!context.mounted ||
          choice == null ||
          choice == _DeleteChoice.cancel) {
        return;
      }
      context.go(AppRoutes.petsList);
      // Not awaited – the screen is gone. Catch errors, otherwise a failure
      // is an uncaught exception, i.e. a fatal crash in Crashlytics.
      if (choice == _DeleteChoice.leaveOnly) {
        repo.leavePet(pet.id).catchError(
            (Object e, StackTrace st) => reportError(e, st, 'leave pet failed'));
      } else {
        repo.deletePet(pet.id).catchError(
            (Object e, StackTrace st) => reportError(e, st, 'delete pet failed'));
      }
      return;
    }

    // Standalone pet – regular confirmation.
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(l10n.commonConfirmDelete),
        content: EmphasizedText(
          value: pet.name,
          text: l10n.petDeleteConfirm,
        ),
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
    if (confirm == true && context.mounted) {
      context.go(AppRoutes.petsList);
      repo.deletePet(pet.id).catchError(
          (Object e, StackTrace st) => reportError(e, st, 'delete pet failed'));
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    var petAsync = ref.watch(petDetailProvider(widget.petId));
    // While the per-pet stream is still connecting, show the pet from the
    // already-loaded list – otherwise the screen slides in as a bare spinner
    // and the content pops in mid-animation.
    if (petAsync.isLoading && !petAsync.hasValue) {
      final cached = ref
          .watch(petsStreamProvider)
          .valueOrNull
          ?.where((p) => p.id == widget.petId)
          .firstOrNull;
      if (cached != null) petAsync = AsyncData(cached);
    }

    return petAsync.when(
      loading: () => const Scaffold(
          body: Center(child: CircularProgressIndicator())),
      // No read access any more (declined invite, removed from the pet) –
      // e.g. opened from an old invite notification.
      error: (e, _) => e is FirebaseException && e.code == 'permission-denied'
          ? const _PetUnavailable()
          : Scaffold(body: ErrorView(error: e)),
      data: (pet) {
        if (pet == null) return const _PetUnavailable();
        // An invitee can read the pet but not its events/weights until they
        // accept (rules) – the invite notification opens this screen, which
        // used to end in a permission error. Offer the invite instead.
        final myUid = ref.watch(authUserProvider).valueOrNull?.uid;
        if (myUid != null && !pet.ownerIds.contains(myUid)) {
          return pet.invitedIds.contains(myUid)
              ? _PendingInvite(pet: pet, uid: myUid)
              : const _PetUnavailable();
        }
        // Over the photo: white icons. Over the collapsed (surface) bar: icons
        // that contrast with it – dark in light mode, light in dark mode.
        final overlay = _whiteUnderStatusBar &&
                Theme.of(context).brightness == Brightness.light
            ? SystemUiOverlayStyle.dark
            : SystemUiOverlayStyle.light;
        final size = MediaQuery.sizeOf(context);
        final statusBar = MediaQuery.paddingOf(context).top;
        final ground = AppColors.of(context).ground;
        return AnnotatedRegion<SystemUiOverlayStyle>(
          value: overlay,
          child: Scaffold(
          backgroundColor: ground,
          body: CustomScrollView(
              controller: _scroll,
              slivers: [
                // The photo collapses into a plain ground-coloured strip
                // under the status bar; the tabs then pin right below it.
                // (A fixed status-bar spacer above the tabs left a visible
                // gap under the pet details.)
                SliverAppBar(
                  pinned: true,
                  automaticallyImplyLeading: false,
                  toolbarHeight: 0,
                  expandedHeight: size.width / 1.2 - statusBar,
                  backgroundColor: ground,
                  surfaceTintColor: Colors.transparent,
                  shadowColor: Colors.transparent,
                  elevation: 0,
                  scrolledUnderElevation: 0,
                  systemOverlayStyle: overlay,
                  flexibleSpace: FlexibleSpaceBar(
                    collapseMode: CollapseMode.pin,
                    background: _PetPhoto(
                      pet: pet,
                      onBack: () => context.pop(),
                      onShare: () => _showShareDialog(context, pet),
                      onEdit: () => context.push(
                          AppRoutes.petEdit.replaceFirst(':petId', pet.id)),
                      onDelete: () => _confirmDelete(context, pet, l10n),
                    ),
                  ),
                ),
                SliverToBoxAdapter(child: _PetInfoHeader(pet: pet)),
                SliverPersistentHeader(
                  pinned: true,
                  delegate: _StickyTabBarDelegate(
                    SegmentedPills<int>(
                      options: {
                        0: l10n.eventsListTitle,
                        1: l10n.weightTitle,
                      },
                      selected: _tabIndex,
                      onChanged: (i) => setState(() => _tabIndex = i),
                    ),
                    background: ground,
                  ),
                ),
                SliverToBoxAdapter(
                  child: _tabIndex == 0
                      ? _EventsTab(pet: pet)
                      : WeightTabContent(petId: pet.id),
                ),
              ],
            ),
          // Follows the active tab: on "Weight" it adds a measurement. It used
          // to always add an event, and the weight button sat below the
          // whole measurement list.
          floatingActionButtonLocation:
              FloatingActionButtonLocation.centerFloat,
          floatingActionButton: Padding(
            padding: const EdgeInsets.symmetric(horizontal: AppTheme.screenGutter),
            child: GradientButton(
              icon: _tabIndex == 0
                  ? Icons.add_rounded
                  : Icons.monitor_weight_outlined,
              onPressed: () => _tabIndex == 0
                  ? context.push('${AppRoutes.eventAdd}?petId=${pet.id}')
                  : showAddWeightSheet(context, pet.id),
              child: Text(
                  _tabIndex == 0 ? l10n.eventsAddButton : l10n.weightAddButton),
            ),
          ),
        ));
      },
    );
  }
}

// ── Sticky tab bar ────────────────────────────────────────────────────────────

class _StickyTabBarDelegate extends SliverPersistentHeaderDelegate {
  const _StickyTabBarDelegate(this.tabs, {required this.background});
  final Widget tabs;
  final Color background;

  static const _height = 64.0;

  @override
  double get minExtent => _height;
  @override
  double get maxExtent => _height;

  @override
  Widget build(BuildContext context, double shrinkOffset, bool overlapsContent) {
    // Pins right below the collapsed photo SliverAppBar, which covers the
    // status bar. The status-bar icon colour is set by the screen
    // (_whiteUnderStatusBar).
    return ColoredBox(
      color: background,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
            AppTheme.screenGutter, 10, AppTheme.screenGutter, 10),
        child: tabs,
      ),
    );
  }

  // The segmented control carries the selected tab – rebuild on every change.
  @override
  bool shouldRebuild(_StickyTabBarDelegate oldDelegate) => true;
}

// ── Pet info header ───────────────────────────────────────────────────────────

class _PetInfoHeader extends ConsumerWidget {
  const _PetInfoHeader({required this.pet});
  final Pet pet;

  String _ageLabel(DateTime birthDate, AppLocalizations l10n) {
    final years = AppDateUtils.ageInYears(birthDate);
    final totalMonths = AppDateUtils.ageInMonths(birthDate);
    final remainingMonths = totalMonths - years * 12;
    if (years >= 1 && remainingMonths > 0) {
      return '${l10n.petAgeYears(years)} ${l10n.petAgeMonths(remainingMonths)}';
    }
    if (years >= 1) return l10n.petAgeYears(years);
    return l10n.petAgeMonths(totalMonths);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final locale = ref.watch(localeProvider).languageCode;

    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final colors = AppColors.of(context);

    // Subtitle: species  ·  breed
    final subtitle = [
      pet.species.label(l10n),
      if (pet.breed != null) pet.breed!,
    ].join(' · ');

    // Latest measurement (the list is sorted oldest → newest).
    final latestWeight =
        ref.watch(weightProvider(pet.id)).valueOrNull?.lastOrNull?.weight;

    // Label / value facts, three per row.
    final facts = <(String, String)>[
      if (pet.birthDate != null)
        (l10n.petFieldBirthDate,
            AppDateUtils.formatDate(pet.birthDate!, locale: locale)),
      if (pet.birthDate != null) (l10n.petAge, _ageLabel(pet.birthDate!, l10n)),
      if (latestWeight != null)
        (l10n.weightTitle, formatKg(latestWeight, locale)),
      if (pet.color != null) (l10n.petFieldColor, pet.color!),
      if (pet.coatType != null && pet.species != PetSpecies.fish)
        (l10n.petFieldCoatType, pet.coatType!),
      if (pet.sex != null) (l10n.petFieldSex, pet.sex!.label(l10n)),
    ];
    final factRows = <List<(String, String)>>[
      for (var i = 0; i < facts.length; i += 3)
        facts.sublist(i, i + 3 > facts.length ? facts.length : i + 3),
    ];
    final hasIds = pet.chipNumber != null || pet.registryLink != null;
    final marks = pet.distinguishingMarks;

    Widget fact((String, String) f) => Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              f.$1,
              style: theme.textTheme.labelSmall?.copyWith(
                color: scheme.onSurfaceVariant,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              f.$2,
              style: theme.textTheme.bodyMedium
                  ?.copyWith(fontWeight: FontWeight.w700),
            ),
          ],
        );

    final sections = <Widget>[
      if (factRows.isNotEmpty)
        Column(
          children: [
            for (final row in factRows)
              Padding(
                padding: EdgeInsets.only(bottom: row == factRows.last ? 0 : 12),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    for (var i = 0; i < 3; i++) ...[
                      if (i > 0) const SizedBox(width: 12),
                      Expanded(
                          child: i < row.length ? fact(row[i]) : const SizedBox()),
                    ],
                  ],
                ),
              ),
          ],
        ),
      if (hasIds)
        Row(
          children: [
            Expanded(
              child: pet.chipNumber != null
                  ? fact((l10n.petFieldChipNumber, _groupDigits(pet.chipNumber!)))
                  : const SizedBox(),
            ),
            if (pet.chipNumber != null)
              _SquareIconButton(
                icon: Icons.copy_rounded,
                tooltip: l10n.petCopied,
                onPressed: () {
                  Clipboard.setData(ClipboardData(text: pet.chipNumber!));
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text(l10n.petCopied),
                      duration: const Duration(seconds: 2),
                      behavior: SnackBarBehavior.floating,
                    ),
                  );
                },
              ),
            if (pet.registryLink != null) ...[
              const SizedBox(width: 8),
              _SquareIconButton(
                icon: Icons.link_rounded,
                tooltip: l10n.petFieldRegistryLink,
                onPressed: () => _openLink(pet.registryLink!),
              ),
            ],
          ],
        ),
      if (marks != null) fact((l10n.petFieldDistinguishingMarks, marks)),
    ];

    // Name + subtitle + facts card (the photo is in the SliverAppBar above)
    return ColoredBox(
      color: colors.ground,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(AppTheme.screenGutter, 0, AppTheme.screenGutter, 4),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Wrap(
              crossAxisAlignment: WrapCrossAlignment.end,
              spacing: 10,
              children: [
                Text(
                  pet.name,
                  style: theme.textTheme.headlineMedium?.copyWith(
                    fontWeight: FontWeight.w800,
                    letterSpacing: -0.5,
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.only(bottom: 4),
                  child: Text(
                    subtitle,
                    style: theme.textTheme.titleSmall?.copyWith(
                      color: scheme.onSurfaceVariant,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
            // Shared pets were indistinguishable from own ones.
            if (pet.ownerIds.length > 1) ...[
              const SizedBox(height: 6),
              Row(
                children: [
                  Icon(Icons.group_outlined, size: 18, color: scheme.primary),
                  const SizedBox(width: 6),
                  Text(
                    l10n.petSharedBadge(pet.ownerIds.length),
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: scheme.primary,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ],
            if (sections.isNotEmpty) ...[
              const SizedBox(height: 14),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: scheme.surface,
                  borderRadius: BorderRadius.circular(24),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    for (var i = 0; i < sections.length; i++) ...[
                      if (i > 0)
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 12),
                          child: Divider(height: 1, color: colors.line),
                        ),
                      sections[i],
                    ],
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  /// "123456789123456" → "123 456 789 123 456" (easier to read aloud).
  static String _groupDigits(String raw) {
    if (!RegExp(r'^\d+$').hasMatch(raw)) return raw;
    final buf = StringBuffer();
    for (var i = 0; i < raw.length; i++) {
      if (i > 0 && i % 3 == 0) buf.write(' ');
      buf.write(raw[i]);
    }
    return buf.toString();
  }

  static Future<void> _openLink(String url) async {
    final uri = Uri.tryParse(url);
    if (uri == null) return;
    if (await canLaunchUrl(uri)) {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    }
  }
}

// ── Pet photo (expanded part of the SliverAppBar) ─────────────────────────────

/// Full-width photo (or species artwork) with the action buttons and a white
/// rounded edge at the bottom. Lives in a collapsing SliverAppBar, so it can
/// sit under the status bar while the collapsed bar takes its place.
class _PetPhoto extends StatelessWidget {
  const _PetPhoto({
    required this.pet,
    required this.onBack,
    required this.onShare,
    required this.onEdit,
    required this.onDelete,
  });
  final Pet pet;
  final VoidCallback onBack;
  final VoidCallback onShare;
  final VoidCallback onEdit;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final initials = pet.name.trim().isEmpty ? '?' : pet.name.trim()[0].toUpperCase();
    return Stack(
      clipBehavior: Clip.none,
      children: [
        SizedBox.expand(
          child: PetPhoto(
            pet: pet,
            placeholder: DecoratedBox(
              decoration: BoxDecoration(
                gradient: pet.species.gradient,
              ),
              child: Align(
                alignment: const Alignment(0, 0.4),
                child: pet.species.svgAsset != null
                    ? SvgPicture.asset(
                        pet.species.svgAsset!,
                        width: 128,
                        height: 128,
                        colorFilter: const ColorFilter.mode(
                          Colors.white,
                          BlendMode.srcIn,
                        ),
                      )
                    : Text(
                        initials,
                        style: const TextStyle(
                          fontSize: 72,
                          fontWeight: FontWeight.w600,
                          color: Colors.white,
                        ),
                      ),
              ),
            ),
          ),
        ),
        Positioned(
          bottom: 0,
          left: 0,
          right: 0,
          height: 24,
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: AppColors.of(context).ground,
              borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
            ),
          ),
        ),
        Positioned(
          top: MediaQuery.of(context).padding.top + 8,
          left: 16,
          child: _CircleIconButton(
            icon: Icons.arrow_back_rounded,
            tooltip: MaterialLocalizations.of(context).backButtonTooltip,
            onPressed: onBack,
          ),
        ),
        Positioned(
          top: MediaQuery.of(context).padding.top + 8,
          right: 16,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              _CircleIconButton(
                icon: Icons.person_add_alt_rounded,
                tooltip: AppLocalizations.of(context).petShareTitle,
                onPressed: onShare,
              ),
              const SizedBox(width: 8),
              _MoreMenu(onEdit: onEdit, onDelete: onDelete),
            ],
          ),
        ),
      ],
    );
  }
}

/// "…" menu with the less frequent actions (edit, delete).
class _MoreMenu extends StatelessWidget {
  const _MoreMenu({required this.onEdit, required this.onDelete});

  final VoidCallback onEdit;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final danger = AppColors.of(context).dangerFg;
    return Material(
      color: Colors.white.withValues(alpha: 0.92),
      shape: const CircleBorder(),
      child: PopupMenuButton<VoidCallback>(
        tooltip: l10n.petMoreActions,
        icon: const Icon(Icons.more_horiz_rounded, color: AppTheme.ink),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        onSelected: (action) => action(),
        itemBuilder: (_) => [
          PopupMenuItem(
            value: onEdit,
            child: ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.edit_outlined),
              title: Text(l10n.commonEdit),
            ),
          ),
          PopupMenuItem(
            value: onDelete,
            child: ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Icon(Icons.delete_outline, color: danger),
              title: Text(l10n.commonDelete, style: TextStyle(color: danger)),
            ),
          ),
        ],
      ),
    );
  }
}

// ── Tab: Events ───────────────────────────────────────────────────────────

class _EventsTab extends ConsumerStatefulWidget {
  const _EventsTab({required this.pet});
  final Pet pet;

  @override
  ConsumerState<_EventsTab> createState() => _EventsTabState();
}

class _EventsTabState extends ConsumerState<_EventsTab> {
  EventType? _filter;

  List<PetEvent> _cachedAllEvents = const [];
  EventType? _cachedFilter;
  List<EventType> _presentTypes = const [];
  List<PetEvent> _upcoming = const [];
  List<PetEvent> _overdue = const [];
  List<PetEvent> _past = const [];
  List<PetEvent> _filtered = const [];

  void _recompute(List<PetEvent> allEvents, EventType? filter) {
    _cachedAllEvents = allEvents;
    _cachedFilter = filter;
    final now = DateTime.now();

    _presentTypes = EventType.values
        .where((t) => allEvents.any((e) => e.type == t))
        .toList();

    _filtered = filter == null
        ? allEvents
        : allEvents.where((e) => e.type == filter).toList();

    final upcoming = <PetEvent>[];
    final overdue = <PetEvent>[];
    final past = <PetEvent>[];
    // Latest missed occurrence per fixed series – the same rule as the home
    // screen; listing every missed daily dose filled the tab (11 rows).
    final latestOverduePerSeries = <String, PetEvent>{};
    for (final e in _filtered) {
      if (e.isTemplate || (!e.isDone && e.dateTime.isAfter(now))) {
        upcoming.add(e);
      } else if (!e.isDone) {
        // Any missed event is overdue – a one-off visit used to land in
        // "History" here while the home screen showed it as overdue.
        if (e.isVirtual) {
          final prev = latestOverduePerSeries[e.templateId!];
          if (prev == null || e.dateTime.isAfter(prev.dateTime)) {
            latestOverduePerSeries[e.templateId!] = e;
          }
        } else {
          overdue.add(e);
        }
      } else {
        past.add(e);
      }
    }
    overdue.addAll(latestOverduePerSeries.values);
    past.sort((a, b) => b.dateTime.compareTo(a.dateTime));
    overdue.sort((a, b) => a.dateTime.compareTo(b.dateTime));
    _upcoming = upcoming;
    _overdue = overdue;
    _past = past;
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final eventsAsync = ref.watch(petEventsProvider(widget.pet.id));

    final allEvents = eventsAsync.valueOrNull ?? const [];

    if (!identical(_cachedAllEvents, allEvents) || _cachedFilter != _filter) {
      _recompute(allEvents, _filter);
    }

    final presentTypes = _presentTypes;
    final upcoming = _upcoming;
    final overdue = _overdue;
    final past = _past;
    final filtered = _filtered;

    final scheme = Theme.of(context).colorScheme;
    final bottomPadding = MediaQuery.of(context).padding.bottom + 100;
    return Padding(
      padding: EdgeInsets.fromLTRB(0, 0, 0, bottomPadding),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Type filter (only when there is something to choose between)
          if (allEvents.isNotEmpty && presentTypes.length > 1) ...[
            RepaintBoundary(
              child: EventTypeFilterBar(
                types: presentTypes,
                selected: _filter,
                onChanged: (t) => setState(() => _filter = t),
                padding: const EdgeInsets.symmetric(horizontal: AppTheme.screenGutter),
              ),
            ),
            const SizedBox(height: 6),
          ],
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: AppTheme.screenGutter),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // Overdue first – they need attention
                if (overdue.isNotEmpty) ...[
                  _SectionHeader(
                    title: l10n.eventsOverdue,
                    color: AppColors.of(context).dangerFg,
                  ),
                  ...overdue
                      .map((e) => AppEventTile(event: e, showPhoto: false)),
                ],

                // Scheduled events
                if (upcoming.isNotEmpty) ...[
                  _SectionHeader(
                    title: l10n.eventsUpcoming,
                    color: scheme.onSurfaceVariant,
                  ),
                  ...upcoming
                      .map((e) => AppEventTile(event: e, showPhoto: false)),
                ],

                // Past / done
                if (past.isNotEmpty) ...[
                  _SectionHeader(
                    title: l10n.eventsPast,
                    color: scheme.onSurfaceVariant,
                  ),
                  ...past.map((e) =>
                      AppEventTile(event: e, showPhoto: false, muted: true, showVisitDetails: true)),
                ],
              ],
            ),
          ),

          if (filtered.isEmpty)
            ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 200),
              child: Center(
                child: Text(
                  l10n.petEventsEmpty,
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                        color: Theme.of(context).colorScheme.outline,
                      ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

// ── Shared helpers ────────────────────────────────────────────────────────────

class _SectionHeader extends StatelessWidget {
  const _SectionHeader({required this.title, required this.color});
  final String title;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 12, 4, 8),
      child: Text(
        title,
        style: Theme.of(context).textTheme.labelLarge?.copyWith(
              color: color,
              fontWeight: FontWeight.w700,
            ),
      ),
    );
  }
}

/// 44 px rounded-square icon button on the soft accent (copy, open link).
class _SquareIconButton extends StatelessWidget {
  const _SquareIconButton({
    required this.icon,
    required this.tooltip,
    required this.onPressed,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Tooltip(
      message: tooltip,
      child: Material(
        color: scheme.primaryContainer,
        borderRadius: BorderRadius.circular(14),
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: onPressed,
          child: SizedBox.square(
            dimension: 44,
            child: Icon(icon, size: 20, color: scheme.onPrimaryContainer),
          ),
        ),
      ),
    );
  }
}

/// White round button over the photo.
class _CircleIconButton extends StatelessWidget {
  const _CircleIconButton({
    required this.icon,
    required this.tooltip,
    required this.onPressed,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: Material(
        color: Colors.white.withValues(alpha: 0.92),
        shape: const CircleBorder(),
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: onPressed,
          child: SizedBox.square(
            dimension: 44,
            child: Icon(icon, size: 22, color: AppTheme.ink),
          ),
        ),
      ),
    );
  }
}


// ── Pet sharing dialog ────────────────────────────────────────────

class _SharePetDialog extends ConsumerStatefulWidget {
  const _SharePetDialog({required this.pet});
  final Pet pet;

  @override
  ConsumerState<_SharePetDialog> createState() => _SharePetDialogState();
}

class _SharePetDialogState extends ConsumerState<_SharePetDialog> {
  final _emailCtrl = TextEditingController();
  final _formKey = GlobalKey<FormState>();
  bool _loading = false;
  late int _pendingInvites = widget.pet.invitedIds.length;

  /// Withdraws pending invitations (e.g. sent to a wrong address).
  Future<void> _cancelInvites() async {
    final messenger = ScaffoldMessenger.of(context);
    final l10n = AppLocalizations.of(context);
    try {
      await ref.read(petRepositoryProvider).cancelInvites(widget.pet.id);
      if (mounted) setState(() => _pendingInvites = 0);
    } catch (e, st) {
      reportError(e, st, 'cancelInvites failed');
      messenger.showSnackBar(SnackBar(
        content: Text(errorMessage(l10n, e)),
        behavior: SnackBarBehavior.floating,
      ));
    }
  }

  @override
  void dispose() {
    _emailCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() => _loading = true);

    final messenger = ScaffoldMessenger.of(context);
    final l10n = AppLocalizations.of(context);
    try {
      await ref
          .read(petRepositoryProvider)
          .sharePet(widget.pet.id, _emailCtrl.text.trim());
    } catch (e, st) {
      // Previously the exception escaped (try/finally only): the spinner
      // stopped, the dialog stayed open and nothing told the user it failed.
      reportError(e, st, 'sharePet failed');
      if (mounted) setState(() => _loading = false);
      // The invitePetCoOwner function rate-limits invitations per user.
      final tooMany = e is FirebaseException && e.code == 'resource-exhausted';
      messenger.showSnackBar(SnackBar(
        content: Text(tooMany ? l10n.petShareTooMany : errorMessage(l10n, e)),
        behavior: SnackBarBehavior.floating,
      ));
      return;
    }

    if (!mounted) return;
    setState(() => _loading = false);
    Navigator.of(context).pop();

    messenger.showSnackBar(
      SnackBar(
        content: Text(l10n.petSharedSuccess),
        behavior: SnackBarBehavior.floating,
        duration: const Duration(seconds: 3),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);

    return AlertDialog(
      title: Text(l10n.petShareTitle),
      content: Form(
        key: _formKey,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // What happens next – the invitee needs an account and must accept.
            Text(l10n.petShareHint,
                style: Theme.of(context).textTheme.bodySmall),
            const SizedBox(height: 12),
            TextFormField(
              controller: _emailCtrl,
              autofocus: true,
              keyboardType: TextInputType.emailAddress,
              decoration: InputDecoration(
                labelText: l10n.authEmail,
                prefixIcon: const Icon(Icons.email_outlined),
              ),
              validator: (v) {
                if (v == null || v.trim().isEmpty) {
                  return l10n.petShareEmailRequired;
                }
                if (!RegExp(r'^[^@]+@[^@]+\.[^@]+').hasMatch(v.trim())) {
                  return l10n.authErrorInvalidEmail;
                }
                return null;
              },
            ),
            if (_pendingInvites > 0) ...[
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: Text(l10n.petPendingInvites(_pendingInvites),
                        style: Theme.of(context).textTheme.bodySmall),
                  ),
                  TextButton(
                    onPressed: _cancelInvites,
                    child: Text(l10n.petCancelInvites),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
      actions: [
        DialogActions(
          cancelLabel: l10n.commonCancel,
          actionLabel: l10n.petShareButton,
          loading: _loading,
          onCancel: () => Navigator.of(context).pop(),
          onAction: _submit,
        ),
      ],
    );
  }
}


/// Shown instead of the pet when the user has no access to it.
class _PetUnavailable extends StatelessWidget {
  const _PetUnavailable();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: const GradientAppBar(),
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.pets_rounded,
                  size: 48, color: theme.colorScheme.onSurfaceVariant),
              const SizedBox(height: 12),
              Text(
                AppLocalizations.of(context).petUnavailable,
                textAlign: TextAlign.center,
                style: theme.textTheme.bodyLarge
                    ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The pet opened by someone who is invited but has not accepted yet (e.g.
/// from the invite notification): the invite with accept / decline.
class _PendingInvite extends ConsumerStatefulWidget {
  const _PendingInvite({required this.pet, required this.uid});

  final Pet pet;
  final String uid;

  @override
  ConsumerState<_PendingInvite> createState() => _PendingInviteState();
}

class _PendingInviteState extends ConsumerState<_PendingInvite> {
  bool _busy = false;

  Future<void> _respond({required bool accept}) async {
    final l10n = AppLocalizations.of(context);
    final repo = ref.read(petRepositoryProvider);
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _busy = true);
    try {
      if (accept) {
        // The pet stream then delivers the pet with us in ownerIds and the
        // screen switches to the normal pet view by itself.
        await repo.acceptInvite(widget.pet.id);
      } else {
        // Leave first: the decline applies locally at once, the screen then
        // rebuilds as "pet unavailable" and this widget is gone.
        context.pop();
        await saveWithTimeout(repo.declineInvite(widget.pet.id));
      }
    } catch (e, st) {
      reportError(e, st, 'Invite response failed');
      messenger.showSnackBar(SnackBar(
        content: Text(errorMessage(l10n, e)),
        behavior: SnackBarBehavior.floating,
      ));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final inviter = widget.pet.inviters[widget.uid];
    return Scaffold(
      appBar: GradientAppBar(title: Text(l10n.petInviteTitle)),
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(AppTheme.screenGutter),
          child: Container(
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              color: theme.colorScheme.surface,
              borderRadius: BorderRadius.circular(24),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                EmphasizedText(
                  value: widget.pet.name,
                  text: (name) => inviter != null && inviter.isNotEmpty
                      ? l10n.petInviteBodyFrom(inviter, name)
                      : l10n.petInviteBody(name),
                  style: theme.textTheme.bodyLarge,
                ),
                const SizedBox(height: 20),
                DialogActions(
                  cancelLabel: l10n.petInviteReject,
                  actionLabel: l10n.petInviteAccept,
                  loading: _busy,
                  onCancel: () => _respond(accept: false),
                  onAction: () => _respond(accept: true),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
