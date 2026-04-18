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
import '../../../shared/widgets/gradient_app_bar.dart';
import '../../../shared/widgets/gradient_button.dart';
import '../../../shared/widgets/event_tile.dart';
import '../../../shared/widgets/pet_avatar.dart';
import '../../events/data/event_repository.dart';
import '../../events/domain/event_model.dart';
import '../../events/domain/event_type.dart';
import '../../weight/presentation/weight_section.dart';
import '../data/pet_repository.dart';
import '../domain/pet_model.dart';
import '../domain/pet_sex.dart';
import '../domain/pet_species.dart';

final _petDetailProvider =
    StreamProvider.autoDispose.family<Pet?, String>((ref, petId) =>
        ref.watch(petRepositoryProvider).watchPet(petId));

final _petEventsProvider =
    StreamProvider.autoDispose.family<List<PetEvent>, String>((ref, petId) =>
        ref.watch(eventRepositoryProvider).watchEventsForPet(petId));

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
          Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(double.infinity, 48),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(8),
                    ),
                  ),
                  onPressed: () => Navigator.pop(ctx, false),
                  child: Text(l10n.commonNo),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: GradientButton(
                  onPressed: () => Navigator.pop(ctx, true),
                  child: Text(l10n.commonDelete),
                ),
              ),
            ],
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
    final petAsync = ref.watch(_petDetailProvider(widget.petId));

    return petAsync.when(
      loading: () => const Scaffold(
          body: Center(child: CircularProgressIndicator())),
      error: (e, _) =>
          Scaffold(body: Center(child: Text(e.toString()))),
      data: (pet) {
        if (pet == null) {
          return Scaffold(
            appBar: GradientAppBar(),
            body: const Center(child: Icon(Icons.error)),
          );
        }
        return Scaffold(
          extendBodyBehindAppBar: true,
          appBar: AppBar(
            backgroundColor: Colors.transparent,
            elevation: 0,
            iconTheme: const IconThemeData(color: Colors.white),
            actionsIconTheme: const IconThemeData(color: Colors.white),
            actions: [
              Padding(
                padding: const EdgeInsets.only(right: 4),
                child: _CircleIconButton(
                  icon: Icons.person_add_outlined,
                  onPressed: () => _showShareDialog(context, pet),
                ),
              ),
              Padding(
                padding: const EdgeInsets.only(right: 4),
                child: _CircleIconButton(
                  icon: Icons.edit_outlined,
                  onPressed: () => context.push(
                    AppRoutes.petEdit.replaceFirst(':petId', pet.id),
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.only(right: 8),
                child: _CircleIconButton(
                  icon: Icons.delete_outlined,
                  onPressed: () => _confirmDelete(context, pet, l10n),
                ),
              ),
            ],
          ),
          body: SafeArea(
            top: false,
            child: NestedScrollView(
              headerSliverBuilder: (ctx, _) => [
                SliverToBoxAdapter(child: _PetInfoHeader(pet: pet)),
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
                  ),
                ),
              ],
              body: TabBarView(
                controller: _tabController,
                children: [
                  _EventsTab(pet: pet),
                  WeightTabContent(petId: pet.id),
                ],
              ),
            ),
          ),
          floatingActionButton: GestureDetector(
            onTap: () {
              if (_tabIndex == 0) {
                context.push('${AppRoutes.eventAdd}?petId=${pet.id}');
              } else {
                showAddWeightSheet(context, pet.id);
              }
            },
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
        );
      },
    );
  }
}

// ── Sticky tab bar ────────────────────────────────────────────────────────────

class _StickyTabBarDelegate extends SliverPersistentHeaderDelegate {
  const _StickyTabBarDelegate(this.tabBar);
  final TabBar tabBar;

  @override
  double get minExtent => tabBar.preferredSize.height;
  @override
  double get maxExtent => tabBar.preferredSize.height;

  @override
  Widget build(BuildContext context, double shrinkOffset, bool overlapsContent) {
    return ColoredBox(
      color: Theme.of(context).colorScheme.surface,
      child: tabBar,
    );
  }

  @override
  bool shouldRebuild(_StickyTabBarDelegate oldDelegate) => false;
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
                      fit: BoxFit.cover,
                    )
                  : DecoratedBox(
                      decoration: const BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                          colors: [Color(0xFFDDD8F8), Color(0xFF9480E0)],
                        ),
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

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final locale = ref.watch(localeProvider).languageCode;
    final eventsAsync = ref.watch(_petEventsProvider(widget.pet.id));
    final now = DateTime.now();

    final allEvents = eventsAsync.valueOrNull ?? [];

    final presentTypes = EventType.values
        .where((t) => allEvents.any((e) => e.type == t))
        .toList();

    final filtered = _filter == null
        ? allEvents
        : allEvents.where((e) => e.type == _filter).toList();

    final upcoming = <PetEvent>[];
    final past = <PetEvent>[];
    for (final e in filtered) {
      if (e.isTemplate || (!e.isDone && e.dateTime.isAfter(now))) {
        upcoming.add(e);
      } else {
        past.add(e);
      }
    }
    past.sort((a, b) => b.dateTime.compareTo(a.dateTime));

    final isPl = l10n.localeName == 'pl';

    return ListView(
      key: const PageStorageKey('events'),
      padding: const EdgeInsets.all(16),
      children: [
        // Chipy filtrowania
        if (allEvents.isNotEmpty && presentTypes.length > 1) ...[
          const SizedBox(height: 4),
          Wrap(
            spacing: 6,
            runSpacing: 4,
            children: [
              _TypeChip(
                label: isPl ? 'Wszystkie' : 'All',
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
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 16),
            child: Text(
              l10n.eventsEmpty,
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                    color: Theme.of(context).colorScheme.outline,
                  ),
            ),
          ),
      ],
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
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Icon(icon, size: 16, color: const Color(0xFF7925B8)),
          const SizedBox(width: 6),
          Expanded(
            child: Text(value, style: Theme.of(context).textTheme.bodyMedium),
          ),
          if (copyable)
            GestureDetector(
              onTap: () {
                Clipboard.setData(ClipboardData(text: value));
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(
                    content: Text('Skopiowano'),
                    duration: Duration(seconds: 2),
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
      const SnackBar(
        content: Text('Zwierzę zostało udostępnione.'),
        behavior: SnackBarBehavior.floating,
        duration: Duration(seconds: 3),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isPl = AppLocalizations.of(context).localeName == 'pl';

    return AlertDialog(
      title: Row(
        children: [
          const Icon(Icons.person_add_outlined, size: 22),
          const SizedBox(width: 10),
          Text(isPl ? 'Udostępnij zwierzaka' : 'Share pet'),
        ],
      ),
      content: Form(
        key: _formKey,
        child: TextFormField(
          controller: _emailCtrl,
          autofocus: true,
          keyboardType: TextInputType.emailAddress,
          decoration: InputDecoration(
            labelText: isPl ? 'Adres e-mail' : 'E-mail address',
            prefixIcon: const Icon(Icons.email_outlined),
          ),
          validator: (v) {
            if (v == null || v.trim().isEmpty) {
              return isPl ? 'Podaj adres e-mail' : 'Enter an e-mail address';
            }
            if (!RegExp(r'^[^@]+@[^@]+\.[^@]+').hasMatch(v.trim())) {
              return isPl ? 'Nieprawidłowy adres e-mail' : 'Invalid e-mail address';
            }
            return null;
          },
        ),
      ),
      actions: [
        TextButton(
          onPressed: _loading ? null : () => Navigator.of(context).pop(),
          child: Text(isPl ? 'Anuluj' : 'Cancel'),
        ),
        FilledButton(
          onPressed: _loading ? null : _submit,
          child: _loading
              ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: Colors.white,
                  ),
                )
              : Text(isPl ? 'Udostępnij' : 'Share'),
        ),
      ],
    );
  }
}
