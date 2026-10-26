import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../../core/providers/locale_provider.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/date_utils.dart';
import '../../../core/widgets/main_shell.dart';
import '../../../l10n/app_localizations.dart';
import '../../../shared/widgets/error_view.dart';
import '../../../shared/widgets/event_tile.dart';
import '../../../shared/widgets/empty_pets.dart';
import '../../../shared/widgets/pet_cards.dart';
import '../../../shared/widgets/screen_header.dart';
import '../../events/data/event_repository.dart';
import '../../pets/data/pet_repository.dart';

class HomeScreen extends ConsumerStatefulWidget {
  const HomeScreen({super.key});

  @override
  ConsumerState<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends ConsumerState<HomeScreen> {
  final _petsScroll = ScrollController();

  @override
  void dispose() {
    _petsScroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // The tab stays alive between switches; put the pets strip back at the
    // start when the user leaves it, so it opens on the first pet again.
    ref.listen<int>(shellTabIndexProvider, (prev, next) {
      if (prev == 0 && next != 0 && _petsScroll.hasClients) {
        _petsScroll.jumpTo(0);
      }
    });
    final l10n = AppLocalizations.of(context);
    final locale = ref.watch(localeProvider).languageCode;
    final petsAsync = ref.watch(petsStreamProvider);
    final today = DateFormat.MMMMEEEEd(locale).format(DateTime.now());

    return Scaffold(
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ScreenHeader(title: l10n.homeGreeting, overline: today),
          Expanded(
            child: petsAsync.when(
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (e, _) => ErrorView(error: e),
              data: (pets) {
                if (pets.isEmpty) {
                  return const EmptyPets();
                }

                final upcoming = ref.watch(upcomingEventsProvider);
                final overdue = ref.watch(overdueEventsProvider);
                final overduePets = ref.watch(overduePetIdsProvider);
                final now = DateTime.now();
                final todayCount = upcoming
                    .where((e) => AppDateUtils.isSameDay(e.dateTime, now))
                    .length;
                final weekEnd =
                    AppDateUtils.dateOnly(now).add(const Duration(days: 7));
                final weekCount =
                    upcoming.where((e) => e.dateTime.isBefore(weekEnd)).length;

                // Horizontal padding per child (not on the list) so the pets
                // strip can run edge to edge.
                return ListView(
                  padding:
                      const EdgeInsets.fromLTRB(0, 12, 0, kFloatingNavClearance),
                  children: [
                    Padding(
                      padding: const EdgeInsets.symmetric(
                          horizontal: AppTheme.screenGutter),
                      child: _TodoCard(
                        overdue: overdue.length,
                        today: todayCount,
                        week: weekCount,
                      ),
                    ),
                    _SectionHeader(title: l10n.petsListTitle),
                    // One row that scrolls sideways, edge to edge – all pets
                    // are reachable here, so no "see all" link.
                    LayoutBuilder(builder: (context, constraints) {
                      // Size the avatars so the last visible one is cut in
                      // half at the right edge – the cue that the row
                      // scrolls. (Whole avatars ending flush at the edge
                      // looked like the complete list.)
                      const pad = AppTheme.screenGutter, gap = 14.0, minSize = 62.0;
                      final width = constraints.maxWidth - pad;
                      // Whole avatars that fit at minSize with room for
                      // the extra half.
                      final whole = (width / (minSize + gap) - 0.5)
                          .floor()
                          .clamp(1, 99);
                      final slot = width / (whole + 0.5);
                      final size = slot - gap;
                      return SizedBox(
                        height: size + 28,
                        child: ListView.separated(
                          controller: _petsScroll,
                          scrollDirection: Axis.horizontal,
                          padding: const EdgeInsets.symmetric(horizontal: pad),
                          itemCount: pets.length,
                          separatorBuilder: (_, __) =>
                              const SizedBox(width: gap),
                          itemBuilder: (_, i) => PetRingAvatar(
                            pet: pets[i],
                            size: size,
                            hasOverdue: overduePets.contains(pets[i].id),
                          ),
                        ),
                      );
                    }),
                    Padding(
                      padding: const EdgeInsets.symmetric(
                          horizontal: AppTheme.screenGutter),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          if (overdue.isNotEmpty) ...[
                            _SectionHeader(
                              title: l10n.eventsOverdue,
                              count: overdue.length,
                              padding: const EdgeInsets.fromLTRB(4, 20, 4, 10),
                            ),
                            ...overdue.map((e) => AppEventTile(event: e)),
                          ],
                          if (upcoming.isNotEmpty) ...[
                            _SectionHeader(
                              title: l10n.eventsUpcoming,
                              padding: const EdgeInsets.fromLTRB(4, 20, 4, 10),
                            ),
                            ...upcoming.map((e) => AppEventTile(event: e)),
                          ],
                        ],
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

/// Accent card with the three counters: overdue, today, next 7 days.
class _TodoCard extends StatelessWidget {
  const _TodoCard({
    required this.overdue,
    required this.today,
    required this.week,
  });

  final int overdue;
  final int today;
  final int week;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final textTheme = Theme.of(context).textTheme;

    Widget stat(int value, String label) => Expanded(
          child: Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.16),
              borderRadius: BorderRadius.circular(16),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '$value',
                  style: textTheme.headlineSmall?.copyWith(
                    color: Colors.white,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: textTheme.labelMedium?.copyWith(
                    color: Colors.white,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
        );

    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        gradient: AppTheme.gradientAccent,
        borderRadius: BorderRadius.circular(24),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            l10n.homeTodoTitle,
            style: textTheme.titleSmall?.copyWith(
              color: Colors.white.withValues(alpha: 0.9),
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              stat(overdue, l10n.homeStatOverdue),
              const SizedBox(width: 8),
              stat(today, l10n.homeStatToday),
              const SizedBox(width: 8),
              stat(week, l10n.homeStatWeek),
            ],
          ),
        ],
      ),
    );
  }
}

class _SectionHeader extends StatelessWidget {
  const _SectionHeader({
    required this.title,
    this.count,
    this.padding = const EdgeInsets.fromLTRB(
        AppTheme.screenGutter + 4, 20, AppTheme.screenGutter, 8),
  });

  final String title;

  /// Shown as a small danger badge (overdue count).
  final int? count;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final colors = AppColors.of(context);
    return Padding(
      padding: padding,
      child: Row(
        children: [
          Text(
            title,
            style: textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
          ),
          if (count != null) ...[
            const SizedBox(width: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
              decoration: BoxDecoration(
                color: colors.dangerBg,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Text(
                '$count',
                style: textTheme.labelMedium?.copyWith(
                  color: colors.dangerFg,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
