import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../../core/theme/app_theme.dart';
import '../../../core/services/error_reporter.dart';
import '../../../core/utils/network_error.dart';
import '../../../core/utils/input_sanitizer.dart';
import '../../../l10n/app_localizations.dart';
import '../../../shared/widgets/dialog_actions.dart';
import '../../../shared/widgets/error_view.dart';
import '../../../shared/widgets/gradient_button.dart';
import '../data/weight_providers.dart';
import '../data/weight_repository.dart';
import '../domain/weight_entry.dart';

/// Upper bound for a measurement – catches typos like "334" for "33,4".
const _maxWeightKg = 200.0;

/// "33,1 kg" (pl) / "33.1 kg" (en); up to 2 decimals for small animals.
String formatKg(double kg, String locale) =>
    '${NumberFormat('0.0#', locale).format(kg)} kg';

/// Opens the add (or, with [entry], edit) measurement sheet.
Future<void> showAddWeightSheet(BuildContext context, String petId,
    {WeightEntry? entry}) async {
  await showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (_) => _WeightSheet(petId: petId, entry: entry),
  );
}

/// Chart time window.
enum _Range { m3, m6, y1, all }

/// Suggest a new measurement when the last one is older than this.
const _staleAfterDays = 30;

/// "+0,5" / "−0,3" / "0" – the change says more than repeating the value.
String? _deltaLabel(double? d, String locale) {
  if (d == null) return null;
  if (d.abs() < 0.005) return '0';
  final text = NumberFormat('0.0#', locale).format(d.abs());
  return d > 0 ? '+$text' : '−$text';
}

class WeightTabContent extends ConsumerStatefulWidget {
  const WeightTabContent({super.key, required this.petId});

  final String petId;

  @override
  ConsumerState<WeightTabContent> createState() => _WeightTabContentState();
}

class _WeightTabContentState extends ConsumerState<WeightTabContent> {
  _Range _range = _Range.m6;

  List<WeightEntry> _inRange(List<WeightEntry> entries) {
    final months = switch (_range) {
      _Range.m3 => 3,
      _Range.m6 => 6,
      _Range.y1 => 12,
      _Range.all => null,
    };
    if (months == null) return entries;
    final now = DateTime.now();
    final from = DateTime(now.year, now.month - months, now.day);
    return entries.where((e) => !e.date.isBefore(from)).toList();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final async = ref.watch(weightProvider(widget.petId));
    final entries = async.valueOrNull ?? const <WeightEntry>[];

    // Room for the floating "Add measurement" button below the last row.
    final bottomPadding = MediaQuery.of(context).padding.bottom + 100;
    return Padding(
      padding: EdgeInsets.fromLTRB(AppTheme.screenGutter, 4, AppTheme.screenGutter, bottomPadding),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // An error is not "loading" – the spinner used to spin forever.
          if (async.hasError && !async.hasValue)
            SizedBox(height: 200, child: ErrorView(error: async.error!))
          // Loading is not "empty" – the empty text used to flash first.
          else if (!async.hasValue)
            const SizedBox(
              height: 200,
              child: Center(child: CircularProgressIndicator()),
            )
          else if (entries.isEmpty)
            ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 200),
              child: Center(
                child: Text(
                  l10n.weightEmpty,
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                        color: Theme.of(context).colorScheme.outline,
                      ),
                ),
              ),
            )
          else ...[
            _SummaryCard(
              entries: entries,
              chartEntries: _inRange(entries),
              range: _range,
              onRange: (r) => setState(() => _range = r),
            ),
            _StaleHint(last: entries.last),
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 18, 4, 8),
              child: Text(
                l10n.weightMeasurements,
                style: Theme.of(context)
                    .textTheme
                    .titleMedium
                    ?.copyWith(fontWeight: FontWeight.w700),
              ),
            ),
            _WeightList(
              petId: widget.petId,
              entries: entries.reversed.toList(),
              // Not awaited (queued offline) – catch errors so a failure
              // isn't an uncaught exception, i.e. a fatal crash.
              onDelete: (id) => ref
                  .read(weightRepositoryProvider)
                  .deleteWeight(id)
                  .catchError((Object e, StackTrace st) =>
                      reportError(e, st, 'delete weight failed')),
            ),
          ],
        ],
      ),
    );
  }
}

/// Last measurement, its change against the previous one, the chart and
/// the chart's time-window pills.
class _SummaryCard extends StatelessWidget {
  const _SummaryCard({
    required this.entries,
    required this.chartEntries,
    required this.range,
    required this.onRange,
  });

  /// All measurements, oldest → newest.
  final List<WeightEntry> entries;

  /// The ones inside the selected window.
  final List<WeightEntry> chartEntries;
  final _Range range;
  final ValueChanged<_Range> onRange;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final colors = AppColors.of(context);
    final locale = Localizations.localeOf(context).toString();
    final last = entries.last;
    final delta = entries.length >= 2
        ? _deltaLabel(last.weight - entries[entries.length - 2].weight, locale)
        : null;

    return Container(
      padding: const EdgeInsets.fromLTRB(16, 18, 16, 14),
      decoration: BoxDecoration(
        color: scheme.surface,
        borderRadius: BorderRadius.circular(28),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${l10n.weightLatest} · ${DateFormat('d.MM.yyyy').format(last.date)}',
                      style: theme.textTheme.labelMedium?.copyWith(
                        color: scheme.onSurfaceVariant,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    Text(
                      formatKg(last.weight, locale),
                      style: theme.textTheme.displaySmall?.copyWith(
                        fontWeight: FontWeight.w800,
                        letterSpacing: -1,
                      ),
                    ),
                  ],
                ),
              ),
              if (delta != null)
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  decoration: BoxDecoration(
                    color: colors.track,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Text(
                    l10n.weightSincePrevious(delta),
                    style: theme.textTheme.labelMedium
                        ?.copyWith(fontWeight: FontWeight.w700),
                  ),
                ),
            ],
          ),
          if (chartEntries.length >= 2) ...[
            const SizedBox(height: 16),
            _WeightChart(entries: chartEntries),
          ],
          if (entries.length >= 2) ...[
            const SizedBox(height: 12),
            Row(
              children: [
                for (final (r, label) in [
                  (_Range.m3, l10n.weightRange3m),
                  (_Range.m6, l10n.weightRange6m),
                  (_Range.y1, l10n.weightRange1y),
                  (_Range.all, l10n.commonAll),
                ]) ...[
                  if (r != _Range.m3) const SizedBox(width: 6),
                  Expanded(
                    child: _RangePill(
                      label: label,
                      selected: r == range,
                      onTap: () => onRange(r),
                    ),
                  ),
                ],
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _RangePill extends StatelessWidget {
  const _RangePill({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Semantics(
      selected: selected,
      button: true,
      child: Material(
        color: selected ? scheme.onSurface : AppColors.of(context).track,
        borderRadius: BorderRadius.circular(12),
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: onTap,
          child: Container(
            height: 36,
            alignment: Alignment.center,
            child: Text(
              label,
              style: Theme.of(context).textTheme.labelLarge?.copyWith(
                    fontWeight: FontWeight.w700,
                    color: selected ? scheme.surface : scheme.onSurfaceVariant,
                  ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Nudge to weigh again when the last measurement is old.
class _StaleHint extends StatelessWidget {
  const _StaleHint({required this.last});

  final WeightEntry last;

  @override
  Widget build(BuildContext context) {
    final days = DateTime.now().difference(last.date).inDays;
    if (days <= _staleAfterDays) return const SizedBox.shrink();
    final scheme = Theme.of(context).colorScheme;
    return Container(
      margin: const EdgeInsets.only(top: 12),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: scheme.primaryContainer,
        borderRadius: BorderRadius.circular(18),
      ),
      child: Row(
        children: [
          Icon(Icons.schedule_rounded,
              size: 20, color: scheme.onPrimaryContainer),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              AppLocalizations.of(context).weightReminder(days),
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                    color: scheme.onPrimaryContainer,
                    fontWeight: FontWeight.w600,
                  ),
            ),
          ),
        ],
      ),
    );
  }
}

class _WeightChart extends StatefulWidget {
  const _WeightChart({required this.entries});

  final List<WeightEntry> entries;

  @override
  State<_WeightChart> createState() => _WeightChartState();
}

class _WeightChartState extends State<_WeightChart> {
  late List<FlSpot> _spots;
  late double _minY;
  late double _maxY;
  late double _padding;

  @override
  void initState() {
    super.initState();
    _compute(widget.entries);
  }

  @override
  void didUpdateWidget(_WeightChart old) {
    super.didUpdateWidget(old);
    if (!identical(old.entries, widget.entries)) _compute(widget.entries);
  }

  void _compute(List<WeightEntry> entries) {
    _spots = List.generate(entries.length, (i) {
      final e = entries[i];
      return FlSpot(e.date.millisecondsSinceEpoch.toDouble(), e.weight);
    });
    var minY = entries[0].weight;
    var maxY = minY;
    for (final e in entries) {
      if (e.weight < minY) minY = e.weight;
      if (e.weight > maxY) maxY = e.weight;
    }
    _minY = minY;
    _maxY = maxY;
    _padding = (maxY - minY) < 0.5 ? 0.5 : (maxY - minY) * 0.2;
  }

  @override
  Widget build(BuildContext context) {
    final color = Theme.of(context).colorScheme.primary;
    final locale = Localizations.localeOf(context).toString();
    final spots = _spots;
    final minY = _minY;
    final maxY = _maxY;
    final padding = _padding;

    // Sits inside the summary card, so no card of its own.
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: SizedBox(
          height: 170,
          child: LineChart(
            LineChartData(
              minY: minY - padding,
              maxY: maxY + padding,
              clipData: const FlClipData.all(),
              gridData: FlGridData(
                show: true,
                drawVerticalLine: false,
                horizontalInterval: _niceInterval(minY, maxY),
                getDrawingHorizontalLine: (v) => FlLine(
                  color: Theme.of(context)
                      .colorScheme
                      .outline
                      .withValues(alpha: 0.2),
                  strokeWidth: 1,
                ),
              ),
              borderData: FlBorderData(show: false),
              titlesData: FlTitlesData(
                leftTitles: AxisTitles(
                  sideTitles: SideTitles(
                    showTitles: true,
                    reservedSize: 44,
                    getTitlesWidget: (value, meta) {
                      // fl_chart also labels the (padded, non-round) min and
                      // max; drop them when they would overlap the nearest
                      // grid label ("31,0 kg" over "30,8 kg").
                      final interval = meta.appliedInterval;
                      if (value == meta.min || value == meta.max) {
                        final rem = value % interval;
                        final toGrid =
                            rem < interval - rem ? rem : interval - rem;
                        if (toGrid > 1e-6 && toGrid < interval * 0.6) {
                          return const SizedBox.shrink();
                        }
                      }
                      return Text(
                        // one decimal on the axis (its min/max are not round)
                        '${NumberFormat('0.0', locale).format(value)} kg',
                        style: TextStyle(
                          fontSize: 10,
                          color: Theme.of(context).colorScheme.outline,
                        ),
                      );
                    },
                  ),
                ),
                bottomTitles: AxisTitles(
                  sideTitles: SideTitles(
                    showTitles: true,
                    reservedSize: 28,
                    interval: _dateInterval(widget.entries),
                    getTitlesWidget: (value, meta) {
                      // fl_chart always labels the axis max too; skip an
                      // interval label that would collide with it
                      // ("11.1024.10").
                      // Same at the min end (fl_chart labels min too, and the
                      // first interval label can land right next to it).
                      if (value != meta.min &&
                          value - meta.min < meta.appliedInterval * 0.6) {
                        return const SizedBox.shrink();
                      }
                      if (value != meta.max &&
                          meta.max - value < meta.appliedInterval * 0.6) {
                        return const SizedBox.shrink();
                      }
                      final dt = DateTime.fromMillisecondsSinceEpoch(
                          value.toInt());
                      return Padding(
                        padding: const EdgeInsets.only(top: 4),
                        child: Text(
                          DateFormat('d.MM').format(dt),
                          style: TextStyle(
                            fontSize: 10,
                            color: Theme.of(context).colorScheme.outline,
                          ),
                        ),
                      );
                    },
                  ),
                ),
                rightTitles: const AxisTitles(
                    sideTitles: SideTitles(showTitles: false)),
                topTitles: const AxisTitles(
                    sideTitles: SideTitles(showTitles: false)),
              ),
              lineBarsData: [
                LineChartBarData(
                  spots: spots,
                  isCurved: true,
                  curveSmoothness: 0.3,
                  color: color,
                  barWidth: 2.5,
                  dotData: FlDotData(
                    show: true,
                    getDotPainter: (spot, percent, bar, index) =>
                        FlDotCirclePainter(
                      radius: 4,
                      color: color,
                      strokeWidth: 2,
                      strokeColor: Colors.white,
                    ),
                  ),
                  belowBarData: BarAreaData(
                    show: true,
                    color: color.withValues(alpha: 0.12),
                  ),
                ),
              ],
              lineTouchData: LineTouchData(
                touchTooltipData: LineTouchTooltipData(
                  getTooltipItems: (spots) => [
                    for (final s in spots)
                      LineTooltipItem(
                        formatKg(s.y, locale),
                        const TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.bold,
                          fontSize: 12,
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
      ),
    );
  }

  double _niceInterval(double min, double max) {
    final range = max - min;
    if (range <= 1) return 0.2;
    if (range <= 5) return 1;
    if (range <= 20) return 5;
    return 10;
  }

  double _dateInterval(List<WeightEntry> entries) {
    if (entries.length < 2) return 1;
    final first = entries.first.date.millisecondsSinceEpoch.toDouble();
    final last = entries.last.date.millisecondsSinceEpoch.toDouble();
    // Same timestamp for all points → a 0 interval made fl_chart divide by
    // zero and the pet screen crash.
    if (last <= first) return 1;
    return (last - first) / (entries.length > 4 ? 4 : entries.length - 1);
  }
}

// ── Measurement list ──────────────────────────────────────────────────────────

class _WeightList extends StatelessWidget {
  const _WeightList({
    required this.petId,
    required this.entries,
    required this.onDelete,
  });

  final String petId;

  /// Newest first.
  final List<WeightEntry> entries;
  final void Function(String id) onDelete;

  @override
  Widget build(BuildContext context) {
    final line = AppColors.of(context).line;
    return Container(
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surface,
        borderRadius: BorderRadius.circular(24),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          for (var i = 0; i < entries.length; i++) ...[
            if (i > 0)
              Divider(height: 1, indent: 14, endIndent: 14, color: line),
            _WeightTile(
              petId: petId,
              entry: entries[i],
              // change against the previous (older) measurement
              delta: i + 1 < entries.length
                  ? entries[i].weight - entries[i + 1].weight
                  : null,
              onDelete: onDelete,
            ),
          ],
        ],
      ),
    );
  }
}

class _WeightTile extends StatelessWidget {
  const _WeightTile({
    required this.petId,
    required this.entry,
    required this.delta,
    required this.onDelete,
  });

  final String petId;
  final WeightEntry entry;
  final double? delta;
  final void Function(String id) onDelete;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final locale = Localizations.localeOf(context).toString();
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final deltaText = _deltaLabel(delta, locale) ?? l10n.weightFirstMeasurement;
    final note = entry.note;
    return InkWell(
      // Tap to edit (measurements could only be deleted before).
      onTap: () => showAddWeightSheet(context, petId, entry: entry),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 6, 2, 6),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    DateFormat('d.MM.yyyy').format(entry.date),
                    style: theme.textTheme.bodyMedium?.copyWith(
                      fontWeight: FontWeight.w600,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                  if (note != null && note.isNotEmpty)
                    Text(
                      note,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodySmall
                          ?.copyWith(color: scheme.onSurfaceVariant),
                    ),
                ],
              ),
            ),
            Text(
              deltaText,
              style: theme.textTheme.labelMedium?.copyWith(
                color: scheme.onSurfaceVariant,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(width: 12),
            Text(
              formatKg(entry.weight, locale),
              style: theme.textTheme.titleSmall
                  ?.copyWith(fontWeight: FontWeight.w800),
            ),
            IconButton(
              icon: Icon(Icons.delete_outline,
                  size: 20, color: scheme.onSurfaceVariant),
              tooltip: l10n.commonDelete,
              onPressed: () async {
                final confirmed = await showDialog<bool>(
                  context: context,
                  builder: (ctx) => AlertDialog(
                    title: Text(l10n.commonConfirmDelete),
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
                if (confirmed == true) onDelete(entry.id);
              },
            ),
          ],
        ),
      ),
    );
  }
}

// ── Add / edit form ───────────────────────────────────────────────────────────

class _WeightSheet extends ConsumerStatefulWidget {
  const _WeightSheet({required this.petId, this.entry});

  final String petId;

  /// Set when editing an existing measurement.
  final WeightEntry? entry;

  @override
  ConsumerState<_WeightSheet> createState() => _WeightSheetState();
}

class _WeightSheetState extends ConsumerState<_WeightSheet> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _weightCtrl;
  late final TextEditingController _noteCtrl;
  late DateTime _date;

  bool get _editing => widget.entry != null;

  @override
  void initState() {
    super.initState();
    final e = widget.entry;
    _weightCtrl = TextEditingController(
        text: e == null ? '' : e.weight.toString().replaceAll('.', ','));
    _noteCtrl = TextEditingController(text: e?.note ?? '');
    _date = e?.date ?? DateTime.now();
  }

  @override
  void dispose() {
    _weightCtrl.dispose();
    _noteCtrl.dispose();
    super.dispose();
  }

  /// Null also for "NaN" / "Infinity", which `double.tryParse` accepts – NaN
  /// passed every range check (all comparisons with it are false).
  static double? _parse(String? v) {
    final d = v == null ? null : double.tryParse(v.trim().replaceAll(',', '.'));
    return d != null && d.isFinite ? d : null;
  }

  void _submit() {
    if (!_formKey.currentState!.validate()) return;
    final weight = _parse(_weightCtrl.text)!;
    final note = InputSanitizer.sanitize(_noteCtrl.text, maxLength: 200);
    final repo = ref.read(weightRepositoryProvider);
    final messenger = ScaffoldMessenger.of(context);
    final l10n = AppLocalizations.of(context);

    // Not awaited: Firestore applies the write locally at once and finishes
    // it when online. Awaiting the server left the sheet spinning offline.
    final write = _editing
        ? repo.updateWeight(
            id: widget.entry!.id, weight: weight, date: _date, note: note)
        : repo.addWeight(
            petId: widget.petId, weight: weight, date: _date, note: note);
    write.catchError((Object e, StackTrace st) {
      reportError(e, st, 'weight save failed');
      messenger.showSnackBar(SnackBar(
        content: Text(errorMessage(l10n, e)),
        behavior: SnackBarBehavior.floating,
      ));
    });
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final locale = Localizations.localeOf(context).toString();
    // Latest measurement (list is sorted oldest → newest) as a reference.
    final last =
        ref.watch(weightProvider(widget.petId)).valueOrNull?.lastOrNull?.weight;

    return Padding(
      padding: EdgeInsets.only(
        left: 24,
        right: 24,
        top: 24,
        bottom: MediaQuery.of(context).viewInsets.bottom + 24,
      ),
      child: Form(
        key: _formKey,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(_editing ? l10n.weightEditTitle : l10n.weightAddButton,
                style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 20),

            TextFormField(
              controller: _weightCtrl,
              autofocus: !_editing,
              keyboardType:
                  const TextInputType.numberWithOptions(decimal: true),
              decoration: InputDecoration(
                labelText: l10n.weightFieldWeight,
                suffixText: 'kg',
                hintText: !_editing && last != null
                    ? NumberFormat('0.0#', locale).format(last)
                    : null,
              ),
              validator: (v) {
                if (v == null || v.trim().isEmpty) {
                  return l10n.weightErrorRequired;
                }
                final val = _parse(v);
                if (val == null || val <= 0 || val > _maxWeightKg) {
                  return l10n.weightErrorInvalid;
                }
                return null;
              },
            ),
            const SizedBox(height: 16),

            ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(l10n.weightFieldDate),
              subtitle: Text(DateFormat('d.MM.yyyy').format(_date)),
              trailing: const Icon(Icons.calendar_today_outlined),
              onTap: () async {
                final picked = await showDatePicker(
                  context: context,
                  initialDate: _date,
                  firstDate: DateTime(2000),
                  lastDate: DateTime.now(),
                );
                if (picked == null) return;
                // Keep a time of day: two measurements on the same picked
                // day must not share one timestamp (it crashed the chart).
                final now = DateTime.now();
                setState(() => _date = DateTime(picked.year, picked.month,
                    picked.day, now.hour, now.minute, now.second));
              },
            ),
            const Divider(height: 1),
            const SizedBox(height: 16),

            TextFormField(
              controller: _noteCtrl,
              maxLength: 200,
              decoration: InputDecoration(labelText: l10n.weightFieldNote),
            ),
            const SizedBox(height: 24),

            GradientButton(
              onPressed: _submit,
              child: Text(l10n.commonSave),
            ),
          ],
        ),
      ),
    );
  }
}
