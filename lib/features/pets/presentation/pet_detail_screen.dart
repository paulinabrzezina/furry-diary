import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/providers/locale_provider.dart';
import '../../../core/router/app_router.dart';
import '../../../core/utils/date_utils.dart';
import '../../../l10n/app_localizations.dart';
import 'package:cached_network_image/cached_network_image.dart';

import '../../../shared/widgets/event_badge.dart';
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

  Future<void> _confirmDelete(
    BuildContext context,
    Pet pet,
    AppLocalizations l10n,
  ) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(l10n.commonConfirmDelete),
        content: Text(l10n.petDeleteConfirm(pet.name)),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: Text(l10n.commonNo)),
          FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: Text(l10n.commonDelete)),
        ],
      ),
    );
    if (confirm == true && context.mounted) {
      context.go(AppRoutes.petsList);
      ref.read(petRepositoryProvider).deletePet(pet.id);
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
            appBar: AppBar(),
            body: const Center(child: Icon(Icons.error)),
          );
        }
        return Scaffold(
          appBar: AppBar(
            title: Text(pet.name),
            actions: [
              IconButton(
                icon: const Icon(Icons.edit_outlined),
                onPressed: () => context.push(
                  AppRoutes.petEdit.replaceFirst(':petId', pet.id),
                ),
              ),
              IconButton(
                icon: const Icon(Icons.delete_outlined),
                onPressed: () => _confirmDelete(context, pet, l10n),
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
          floatingActionButton: FloatingActionButton(
            onPressed: () {
              if (_tabIndex == 0) {
                context.push('${AppRoutes.eventAdd}?petId=${pet.id}');
              } else {
                showAddWeightSheet(context, pet.id);
              }
            },
            child: const Icon(Icons.add),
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

  static Color _speciesColor(PetSpecies species) => switch (species) {
        PetSpecies.cat => const Color(0xFF3D7DD8),
        PetSpecies.dog => const Color(0xFF4CAF82),
        PetSpecies.rabbit => const Color(0xFFE07B54),
        PetSpecies.hamster => const Color(0xFFD4A843),
        PetSpecies.other => const Color(0xFF78909C),
      };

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

    // Pary danych (label, value) — bez nazwy i gatunku (są wyżej)
    // (label, value, copyable)
    final cells = <(String, String, bool)>[
      if (pet.birthDate != null)
        (l10n.petFieldBirthDate, AppDateUtils.formatDate(pet.birthDate!, locale: locale), false),
      if (pet.birthDate != null)
        (l10n.petAge, _ageLabel(pet.birthDate!, l10n), false),
      if (pet.sex != null)
        (l10n.petFieldSex, pet.sex!.label(l10n), false),
      if (pet.color != null)
        (l10n.petFieldColor, pet.color!, false),
      if (pet.coatType != null)
        (l10n.petFieldCoatType, pet.coatType!, false),
      if (pet.chipNumber != null)
        (l10n.petFieldChipNumber, pet.chipNumber!, true),
    ];

    // Grupuj po 2 w wiersze
    final rows = <List<(String, String, bool)>>[];
    for (var i = 0; i < cells.length; i += 2) {
      rows.add(cells.sublist(i, i + 2 > cells.length ? cells.length : i + 2));
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Zdjęcie
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 0),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: AspectRatio(
              aspectRatio: 1.2,
              child: pet.photoUrl != null
                  ? CachedNetworkImage(
                      imageUrl: pet.photoUrl!,
                      fit: BoxFit.cover,
                    )
                  : ColoredBox(
                      color: _speciesColor(pet.species),
                      child: Center(
                        child: Text(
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
        ),

        // Gradient tła → białe (przezroczysty biały → biały, bez szarości)
        Container(
          height: 16,
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [
                Theme.of(context).colorScheme.surface.withValues(alpha: 0),
                Theme.of(context).colorScheme.surface,
              ],
            ),
          ),
        ),

        // Imię + podtytuł + dane — białe tło
        ColoredBox(
          color: Theme.of(context).colorScheme.surface,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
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
                            Expanded(child: _InfoCell(label: row[0].$1, value: row[0].$2, copyable: row[0].$3)),
                            if (row.length > 1)
                              Expanded(child: _InfoCell(label: row[1].$1, value: row[1].$2, copyable: row[1].$3))
                            else
                              const Expanded(child: SizedBox()),
                          ],
                        ),
                      )),
                  if (pet.distinguishingMarks != null)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: _InfoCell(
                        label: l10n.petFieldDistinguishingMarks,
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
  const _InfoCell({required this.label, required this.value, this.copyable = false});
  final String label;
  final String value;
  final bool copyable;

  @override
  Widget build(BuildContext context) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label.toUpperCase(),
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: Theme.of(context).colorScheme.outline,
                  letterSpacing: 0.5,
                ),
          ),
          const SizedBox(height: 2),
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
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
          ),
        ],
      );
}
