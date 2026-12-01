import 'package:flutter_svg/flutter_svg.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/providers/locale_provider.dart';
import '../../core/services/error_reporter.dart';
import '../../core/utils/network_error.dart';
import '../../core/router/app_router.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/date_utils.dart';
import '../../core/utils/save_with_timeout.dart';
import '../../features/events/data/event_repository.dart';
import '../../features/events/domain/event_model.dart';
import '../../features/events/domain/event_type.dart';
import '../../features/pets/data/pet_repository.dart';
import '../../features/pets/domain/pet_model.dart';
import '../../l10n/app_localizations.dart';
import 'pet_photo.dart';

final _tilePetProvider =
    StreamProvider.autoDispose.family<Pet?, String>((ref, petId) =>
        ref.watch(petRepositoryProvider).watchPet(petId));


class AppEventTile extends ConsumerWidget {
  const AppEventTile({
    super.key,
    required this.event,
    this.showPhoto = true,
    this.muted = false,
    this.showVisitDetails = false,
  });

  final PetEvent event;
  final bool showPhoto;
  final bool muted;

  /// A vet visit's medications given and procedures performed below the
  /// date (the pet's history).
  final bool showVisitDetails;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final locale = ref.watch(localeProvider).languageCode;
    final pet = showPhoto && event.petId != null
        ? ref.watch(_tilePetProvider(event.petId!)).valueOrNull
        : null;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final colors = AppColors.of(context);
    final now = DateTime.now();
    final isToday = AppDateUtils.isSameDay(event.dateTime, now);
    final dateLabel = AppDateUtils.smartDate(event.dateTime, locale: locale);
    final timeLabel = AppDateUtils.formatTime(event.dateTime);
    // Whole days past the due date (0 while it is still the same day).
    final overdueDays = !muted && !event.isDone && !event.isTemplate
        ? AppDateUtils.daysBetween(event.dateTime, now)
        : 0;
    // Vet only, like the form – a value left after a type change is hidden.
    final l10n = AppLocalizations.of(context);
    final visitDetails = showVisitDetails && event.type == EventType.vet
        ? [
            (l10n.eventFieldMedicationsGiven, event.medicationsGiven?.trim()),
            (
              l10n.eventFieldProceduresPerformed,
              event.proceduresPerformed?.trim()
            ),
          ].where((d) => d.$2 != null && d.$2!.isNotEmpty).toList()
        : const <(String, String?)>[];

    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Material(
        color: muted ? Colors.transparent : scheme.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
          side: muted
              ? BorderSide(color: colors.outlineSoft, width: 1.5)
              : BorderSide.none,
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => context.push(
            AppRoutes.eventDetail.replaceFirst(':eventId', event.id),
            extra: event,
          ),
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Row(
              children: [
                // The type is told by the icon and its colour alone.
                _TypeIcon(
                  event: event,
                  badge: showPhoto && event.petId != null
                      ? _PetAvatar(pet: pet, size: 24)
                      : null,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        event.title,
                        style: theme.textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.w700,
                          color: muted ? scheme.onSurfaceVariant : null,
                        ),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                      const SizedBox(height: 3),
                      // Pet name first in mixed lists (home, calendar): two
                      // dogs have the same avatar, so the picture alone
                      // didn't tell which one the event is for.
                      Text(
                        [
                          if (pet != null) pet.name,
                          dateLabel,
                          timeLabel,
                        ].join(' · '),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: isToday && !muted
                              ? scheme.primary
                              : scheme.onSurfaceVariant,
                          fontWeight: isToday && !muted
                              ? FontWeight.w700
                              : FontWeight.w500,
                        ),
                      ),
                      for (final (label, value) in visitDetails) ...[
                        const SizedBox(height: 2),
                        Text(
                          '$label: $value',
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                      if (overdueDays > 0) ...[
                        const SizedBox(height: 2),
                        Text(
                          AppLocalizations.of(context)
                              .eventOverdueDays(overdueDays),
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: colors.dangerFg,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                _DoneCheckbox(event: event),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Event-type icon on a tint of the type colour, optionally with the pet's
/// avatar as a small badge in the corner.
class _TypeIcon extends StatelessWidget {
  const _TypeIcon({required this.event, this.badge});

  final PetEvent event;
  final Widget? badge;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final base = event.type.color;
    // The raw type colours are too light for an icon on their own tint.
    final fg = isDark ? base : Color.lerp(base, Colors.black, 0.35)!;
    return SizedBox.square(
      dimension: 52,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Container(
            width: 48,
            height: 48,
            decoration: BoxDecoration(
              color: base.withValues(alpha: isDark ? 0.22 : 0.18),
              borderRadius: BorderRadius.circular(16),
            ),
            child: Icon(
              event.type.icon,
              size: 24,
              color: fg,
              semanticLabel: event.type.label(AppLocalizations.of(context)),
            ),
          ),
          if (badge != null) Positioned(right: 0, bottom: 0, child: badge!),
        ],
      ),
    );
  }
}

/// "Done" checkbox with multi-tap protection.
///
/// Without it, frantic tapping (when the list doesn't refresh immediately) sent
/// several requests in a row – for afterDone series this created duplicate occurrences.
class _DoneCheckbox extends ConsumerStatefulWidget {
  const _DoneCheckbox({required this.event});
  final PetEvent event;

  @override
  ConsumerState<_DoneCheckbox> createState() => _DoneCheckboxState();
}

class _DoneCheckboxState extends ConsumerState<_DoneCheckbox> {
  bool _busy = false;

  Future<void> _toggle() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final repo = ref.read(eventRepositoryProvider);
      if (widget.event.isDone) {
        // Plain update: offline it is applied locally but never confirmed –
        // don't keep the checkbox spinning until the connection returns.
        await saveWithTimeout(repo.markAsUndone(widget.event));
      } else {
        // Awaited on purpose: an after-done series runs a transaction (no
        // duplicate next occurrences), which needs the server – offline it
        // fails instead of being queued, so tell the user. Everything else
        // is a plain update (queued offline), hence the timeout.
        await saveWithTimeout(repo.markAsDone(widget.event));
      }
    } catch (e, st) {
      reportError(e, st, 'toggle done failed');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(errorMessage(AppLocalizations.of(context), e)),
          behavior: SnackBarBehavior.floating,
        ));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final colors = AppColors.of(context);
    final done = widget.event.isDone;
    return Semantics(
      button: true,
      checked: done,
      child: Material(
        color: done ? scheme.primaryContainer : scheme.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: done
              ? BorderSide.none
              : BorderSide(color: colors.outlineSoft, width: 2),
        ),
        child: InkWell(
          customBorder: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
          ),
          onTap: _busy ? null : _toggle,
          child: SizedBox.square(
            dimension: 44,
            child: _busy
                ? Padding(
                    padding: const EdgeInsets.all(12),
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: scheme.onSurfaceVariant,
                    ),
                  )
                : Icon(
                    Icons.check_rounded,
                    size: 22,
                    color: done
                        ? scheme.onPrimaryContainer
                        : scheme.onSurfaceVariant.withValues(alpha: 0.6),
                  ),
          ),
        ),
      ),
    );
  }
}

class _PetAvatar extends ConsumerWidget {
  const _PetAvatar({required this.pet, required this.size});
  final Pet? pet;
  final double size;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    Widget inner;
    if (pet != null && petPhotoImage(ref, pet!) != null) {
      inner = PetPhoto(
        pet: pet!,
        placeholder: DecoratedBox(
          decoration: BoxDecoration(gradient: pet!.species.gradient),
        ),
      );
    } else {
      final svgAsset = pet?.species.svgAsset;
      // Blank (not "?") while the pet is still loading.
      final initial = pet != null && pet!.name.isNotEmpty
          ? pet!.name[0].toUpperCase()
          : '';
      inner = DecoratedBox(
        decoration: BoxDecoration(
          // Neutral placeholder until the pet arrives.
          color: pet == null ? AppColors.of(context).track : null,
          gradient: pet?.species.gradient,
        ),
        child: Center(
          child: svgAsset != null
              ? SvgPicture.asset(
                  svgAsset,
                  width: size * 0.52,
                  height: size * 0.52,
                  colorFilter: const ColorFilter.mode(
                    Colors.white,
                    BlendMode.srcIn,
                  ),
                )
              : Text(
                  initial,
                  style: const TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w600,
                    color: Colors.white,
                  ),
                ),
        ),
      );
    }

    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        border: Border.all(
          color: Theme.of(context).colorScheme.surface,
          width: 2,
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.12),
            blurRadius: 6,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: ClipOval(child: inner),
    );
  }
}
