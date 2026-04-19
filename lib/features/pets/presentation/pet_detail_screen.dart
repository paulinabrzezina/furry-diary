import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/providers/locale_provider.dart';
import '../../../core/router/app_router.dart';
import '../../../core/utils/date_utils.dart';
import '../../../l10n/app_localizations.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter_svg/flutter_svg.dart';

import '../../../shared/widgets/event_badge.dart';
import '../../../shared/widgets/error_view.dart';
import '../../../shared/widgets/gradient_app_bar.dart';
import '../../../shared/widgets/dialog_actions.dart';
import '../../../shared/widgets/gradient_button.dart';
import '../../../shared/widgets/event_tile.dart';
import '../../../shared/widgets/pet_avatar.dart';
import '../../events/domain/event_model.dart';
import '../../events/domain/event_type.dart';
import '../../weight/presentation/weight_section.dart';
import '../data/pet_providers.dart';
import '../data/pet_repository.dart';
import '../domain/pet_model.dart';
import '../domain/pet_sex.dart';
import '../domain/pet_species.dart';

class PetDetailScreen extends ConsumerStatefulWidget {
  const PetDetailScreen({super.key, required this.petId});

  final String petId;

  @override
  ConsumerState<PetDetailScreen> createState() => _PetDetailScreenState();
}

class _PetDetailScreenState extends ConsumerState<PetDetailScreen>
    with SingleTickerProviderStateMixin {
  late final TabController _tabController;
  int _tabIndex = 0;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 2, vsync: this);
    _tabController.addListener(() {
      if (_tabController.indexIsChanging) return;
      setState(() => _tabIndex = _tabController.index);
    });
  }

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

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

    // Zwierzak ma wielu właścicieli — zapytaj o zakres usunięcia
    if (pet.ownerIds.length > 1) {
      final result = await showDialog<_DeleteChoice>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(l10n.commonConfirmDelete),
          content: Text(l10n.petDeleteSharedConfirm(pet.name)),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: Text(l10n.commonCancel),
            ),
            OutlinedButton(
              onPressed: () => Navigator.pop(ctx, _DeleteChoice.leaveOnly),
              child: Text(l10n.petLeaveOnly),
            ),
            GradientButton(
              onPressed: () => Navigator.pop(ctx, _DeleteChoice.forEveryone),
              child: Text(l10n.petDeleteForEveryone),
            ),
          ],
        ),
      );
      if (result == null || !context.mounted) return;
      context.go(AppRoutes.petsList);
      if (result == _DeleteChoice.forEveryone) {
        repo.deletePet(pet.id);
      } else {
        repo.leavePet(pet.id);
      }
      return;
    }

    // Jedyny właściciel — standardowy dialog
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(l10n.commonConfirmDelete),
        content: Text(l10n.petDeleteConfirm(pet.name)),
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
      repo.deletePet(pet.id);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final petAsync = ref.watch(petDetailProvider(widget.petId));

    return petAsync.when(
      loading: () => const Scaffold(
          body: Center(child: CircularProgressIndicator())),
      error: (e, _) => Scaffold(body: ErrorView(error: e)),
      data: (pet) {
        if (pet == null) {
          return Scaffold(
            appBar: GradientAppBar(),
            body: const Center(child: Icon(Icons.error)),
          );
        }
        return AnnotatedRegion<SystemUiOverlayStyle>(
          value: SystemUiOverlayStyle.light,
          child: Scaffold(
          body: CustomScrollView(
              slivers: [
                SliverToBoxAdapter(child: _PetInfoHeader(
                  pet: pet,
                  onBack: () => context.pop(),
                  onShare: () => _showShareDialog(context, pet),
                  onEdit: () => context.push(AppRoutes.petEdit.replaceFirst(':petId', pet.id)),
                  onDelete: () => _confirmDelete(context, pet, l10n),
                )),
                SliverPersistentHeader(
                  pinned: true,
                  delegate: _StickyTabBarDelegate(
                    TabBar(
                      controller: _tabController,
                      tabs: [
                        Tab(text: l10n.eventsListTitle),
                        Tab(text: l10n.weightTitle),
                      ],
                    ),
                    topPadding: 0,
                  ),
                ),
                SliverToBoxAdapter(
                  child: _tabIndex == 0
                      ? _EventsTab(pet: pet)
                      : WeightTabContent(petId: pet.id),
                ),
              ],
            ),
          floatingActionButton: GestureDetector(
            onTap: () => context.push('${AppRoutes.eventAdd}?petId=${pet.id}'),
            child: Container(
              width: 84,
              height: 84,
              decoration: BoxDecoration(
                color: Theme.of(context).colorScheme.surface,
                shape: BoxShape.circle,
              ),
              padding: const EdgeInsets.all(10),
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: const LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [Color(0xFF7925B8), Color(0xFF250D4B)],
                  ),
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
        ));
      },
    );
  }
}

// ── Sticky tab bar ────────────────────────────────────────────────────────────

class _StickyTabBarDelegate extends SliverPersistentHeaderDelegate {
  const _StickyTabBarDelegate(this.tabBar, {required this.topPadding});
  final TabBar tabBar;
  final double topPadding;

  @override
  double get minExtent => tabBar.preferredSize.height + topPadding;
  @override
  double get maxExtent => tabBar.preferredSize.height + topPadding;

  @override
  Widget build(BuildContext context, double shrinkOffset, bool overlapsContent) {
    // When pinned the tab bar overlaps the status bar area.
    // Switch to dark icons so the clock/battery remain readable on the light surface.
    // When not pinned the outer AnnotatedRegion.light keeps icons white over the photo.
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: overlapsContent
          ? SystemUiOverlayStyle.dark
          : SystemUiOverlayStyle.light,
      child: ColoredBox(
        color: Theme.of(context).colorScheme.surface,
        child: tabBar,
      ),
    );
  }

  @override
  bool shouldRebuild(_StickyTabBarDelegate oldDelegate) =>
      oldDelegate.topPadding != topPadding;
}

// ── Pet info header ───────────────────────────────────────────────────────────

class _PetInfoHeader extends ConsumerWidget {
  const _PetInfoHeader({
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
    final initials = pet.name.trim().isEmpty ? '?' : pet.name.trim()[0].toUpperCase();

    // Wiersz podtytułu: gatunek  ·  rasa
    final subtitle = [
      pet.species.label(l10n),
      if (pet.breed != null) pet.breed!,
    ].join('  ·  ');

    // Pary danych (icon, value, copyable)
    final cells = <(IconData, String, bool)>[
      if (pet.birthDate != null)
        (Icons.cake_outlined, AppDateUtils.formatDate(pet.birthDate!, locale: locale), false),
      if (pet.birthDate != null)
        (Icons.hourglass_empty_outlined, _ageLabel(pet.birthDate!, l10n), false),
      if (pet.sex != null)
        (Icons.wc_outlined, pet.sex!.label(l10n), false),
      if (pet.color != null)
        (Icons.palette_outlined, pet.color!, false),
      if (pet.coatType != null)
        (Icons.content_cut_outlined, pet.coatType!, false),
      if (pet.chipNumber != null)
        (Icons.memory_outlined, pet.chipNumber!, true),
    ];

    // Grupuj po 2 w wiersze
    final rows = <List<(IconData, String, bool)>>[];
    for (var i = 0; i < cells.length; i += 2) {
      rows.add(cells.sublist(i, i + 2 > cells.length ? cells.length : i + 2));
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Zdjęcie z białym zaokrąglonym paskiem nachodzącym na dół
        Stack(
          clipBehavior: Clip.none,
          children: [
            AspectRatio(
              aspectRatio: 1.2,
              child: pet.photoUrl != null
                  ? CachedNetworkImage(
                      imageUrl: pet.photoUrl!,
                      cacheKey: 'pet_${pet.id}',
                      fit: BoxFit.cover,
                      filterQuality: FilterQuality.medium,
                    )
                  : DecoratedBox(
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
            Positioned(
              bottom: 0,
              left: 0,
              right: 0,
              height: 24,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: Theme.of(context).colorScheme.surface,
                  borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
                ),
              ),
            ),
            Positioned(
              top: MediaQuery.of(context).padding.top + 8,
              left: 8,
              child: _CircleIconButton(icon: Icons.arrow_back, onPressed: onBack),
            ),
            Positioned(
              top: MediaQuery.of(context).padding.top + 8,
              right: 8,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  _CircleIconButton(icon: Icons.person_add_outlined, onPressed: onShare),
                  const SizedBox(width: 4),
                  _CircleIconButton(icon: Icons.edit_outlined, onPressed: onEdit),
                  const SizedBox(width: 4),
                  _CircleIconButton(icon: Icons.delete_outlined, onPressed: onDelete),
                ],
              ),
            ),
          ],
        ),

        // Imię + podtytuł + dane
        Container(
          color: Theme.of(context).colorScheme.surface,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  pet.name,
                  style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                ),
                const SizedBox(height: 2),
                Text(
                  subtitle,
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        color: Theme.of(context).colorScheme.outline,
                      ),
                ),
                if (cells.isNotEmpty || pet.distinguishingMarks != null) ...[
                  const SizedBox(height: 16),
                  ...rows.map((row) => Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(child: _InfoCell(icon: row[0].$1, value: row[0].$2, copyable: row[0].$3)),
                            if (row.length > 1)
                              Expanded(child: _InfoCell(icon: row[1].$1, value: row[1].$2, copyable: row[1].$3))
                            else
                              const Expanded(child: SizedBox()),
                          ],
                        ),
                      )),
                  if (pet.distinguishingMarks != null)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: _InfoCell(
                        icon: Icons.stars_outlined,
                        value: pet.distinguishingMarks!,
                      ),
                    ),
                ],
              ],
            ),
          ),
        ),
      ],
    );
  }
}

// ── Tab: Wydarzenia ───────────────────────────────────────────────────────────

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
    final past = <PetEvent>[];
    for (final e in _filtered) {
      if (e.isTemplate || (!e.isDone && e.dateTime.isAfter(now))) {
        upcoming.add(e);
      } else {
        past.add(e);
      }
    }
    past.sort((a, b) => b.dateTime.compareTo(a.dateTime));
    _upcoming = upcoming;
    _past = past;
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final locale = ref.watch(localeProvider).languageCode;
    final eventsAsync = ref.watch(petEventsProvider(widget.pet.id));

    final allEvents = eventsAsync.valueOrNull ?? const [];

    if (!identical(_cachedAllEvents, allEvents) || _cachedFilter != _filter) {
      _recompute(allEvents, _filter);
    }

    final presentTypes = _presentTypes;
    final upcoming = _upcoming;
    final past = _past;
    final filtered = _filtered;

    final bottomPadding = MediaQuery.of(context).padding.bottom + 100;
    return Padding(
      padding: EdgeInsets.fromLTRB(16, 16, 16, bottomPadding),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Chipy filtrowania
          if (allEvents.isNotEmpty && presentTypes.length > 1) ...[
            const SizedBox(height: 4),
            Wrap(
              spacing: 6,
              runSpacing: 4,
              children: [
                _TypeChip(
                  label: l10n.commonAll,
                  color: Theme.of(context).colorScheme.outline,
                  selected: _filter == null,
                  onTap: () => setState(() => _filter = null),
                ),
                ...presentTypes.map((type) => _TypeChip(
                      label: type.label(l10n),
                      color: _eventTypeColor(type, context),
                      selected: _filter == type,
                      onTap: () => setState(
                          () => _filter = _filter == type ? null : type),
                    )),
              ],
            ),
            const SizedBox(height: 12),
          ],

          // Zaplanowane wydarzenia
          if (upcoming.isNotEmpty) ...[
            _SectionHeader(
              icon: Icons.event_outlined,
              title: l10n.eventsUpcoming,
              color: Theme.of(context).colorScheme.primary,
            ),
            const SizedBox(height: 8),
            ...upcoming.map((e) => AppEventTile(event: e, showPhoto: false)),
            const SizedBox(height: 20),
          ],

          // Przeszłe / wykonane
          if (past.isNotEmpty) ...[
            _SectionHeader(
              icon: Icons.history,
              title: l10n.eventsPast,
              color: Theme.of(context).colorScheme.outline,
            ),
            const SizedBox(height: 8),
            ...past.map((e) => AppEventTile(event: e, showPhoto: false, muted: true)),
          ],

          if (filtered.isEmpty)
            ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 200),
              child: Center(
                child: Text(
                  l10n.eventsEmpty,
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

Color _eventTypeColor(EventType type, BuildContext context) => type.color;

class _TypeChip extends StatelessWidget {
  const _TypeChip({
    required this.label,
    required this.color,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final Color color;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 150),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        decoration: BoxDecoration(
          color: selected ? color.withValues(alpha: 0.15) : Colors.transparent,
          border: Border.all(
            color: selected ? color : Theme.of(context).colorScheme.outlineVariant,
            width: selected ? 1.5 : 1,
          ),
          borderRadius: BorderRadius.circular(6),
        ),
        child: Text(
          label,
          style: Theme.of(context).textTheme.labelSmall?.copyWith(
                color: selected ? color : Theme.of(context).colorScheme.outline,
                fontWeight: selected ? FontWeight.w600 : FontWeight.normal,
              ),
        ),
      ),
    );
  }
}

class _SectionHeader extends StatelessWidget {
  const _SectionHeader(
      {required this.icon, required this.title, required this.color});
  final IconData icon;
  final String title;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Icon(icon, size: 18, color: color),
        const SizedBox(width: 8),
        Text(
          title,
          style: Theme.of(context).textTheme.titleSmall?.copyWith(
                color: color,
                fontWeight: FontWeight.bold,
              ),
        ),
      ],
    );
  }
}

class _InfoCell extends StatelessWidget {
  const _InfoCell({required this.icon, required this.value, this.copyable = false});
  final IconData icon;
  final String value;
  final bool copyable;

  @override
  Widget build(BuildContext context) => Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 16, color: const Color(0xFF7925B8)),
          const SizedBox(width: 6),
          Expanded(
            child: Text(value, style: Theme.of(context).textTheme.bodyMedium),
          ),
          if (copyable)
            GestureDetector(
              onTap: () {
                final l10n = AppLocalizations.of(context);
                Clipboard.setData(ClipboardData(text: value));
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    content: Text(l10n.petCopied),
                    duration: const Duration(seconds: 2),
                    behavior: SnackBarBehavior.floating,
                  ),
                );
              },
              child: Padding(
                padding: const EdgeInsets.only(left: 4),
                child: Icon(
                  Icons.copy_outlined,
                  size: 16,
                  color: Theme.of(context).colorScheme.outline,
                ),
              ),
            ),
        ],
      );
}

class _CircleIconButton extends StatelessWidget {
  const _CircleIconButton({required this.icon, required this.onPressed});

  final IconData icon;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onPressed,
      child: Container(
        width: 36,
        height: 36,
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: 0.9),
          shape: BoxShape.circle,
        ),
        child: Icon(icon, size: 20, color: const Color(0xFF1A0630)),
      ),
    );
  }
}

// ── Enum wyboru zakresu usunięcia ─────────────────────────────────────────────

enum _DeleteChoice { leaveOnly, forEveryone }

// ── Dialog udostępniania zwierzaka ────────────────────────────────────────────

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

  @override
  void dispose() {
    _emailCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() => _loading = true);

    try {
      await ref
          .read(petRepositoryProvider)
          .sharePet(widget.pet.id, _emailCtrl.text.trim());
    } finally {
      if (mounted) setState(() => _loading = false);
    }

    if (!mounted) return;
    Navigator.of(context).pop();

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(AppLocalizations.of(context).petSharedSuccess),
        behavior: SnackBarBehavior.floating,
        duration: const Duration(seconds: 3),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);

    return AlertDialog(
      title: Row(
        children: [
          const Icon(Icons.person_add_outlined, size: 22),
          const SizedBox(width: 10),
          Text(l10n.petShareTitle),
        ],
      ),
      content: Form(
        key: _formKey,
        child: TextFormField(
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
