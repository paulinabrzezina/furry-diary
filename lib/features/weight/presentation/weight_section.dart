import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../../core/utils/input_sanitizer.dart';
import '../../../l10n/app_localizations.dart';
import '../../../shared/widgets/dialog_actions.dart';
import '../../../shared/widgets/gradient_button.dart';
import '../data/weight_providers.dart';
import '../data/weight_repository.dart';
import '../domain/weight_entry.dart';

Future<void> showAddWeightSheet(BuildContext context, String petId) async {
  await showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (_) => _AddWeightSheet(petId: petId),
  );
}

class WeightTabContent extends ConsumerWidget {
  const WeightTabContent({super.key, required this.petId});

  final String petId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final entries = ref.watch(weightProvider(petId)).valueOrNull ?? [];

    final bottomPadding = MediaQuery.of(context).padding.bottom + 24;
    return Padding(
      padding: EdgeInsets.fromLTRB(16, 16, 16, bottomPadding),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (entries.isEmpty)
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
            if (entries.length >= 2) ...[
              _WeightChart(entries: entries),
              const SizedBox(height: 12),
            ],
            _WeightList(
              entries: entries.reversed.toList(),
              onDelete: (id) =>
                  ref.read(weightRepositoryProvider).deleteWeight(id),
            ),
          ],
          const SizedBox(height: 12),
          Align(
            alignment: Alignment.centerLeft,
            child: FractionallySizedBox(
              widthFactor: 0.5,
              child: GradientButton(
                onPressed: () => showAddWeightSheet(context, petId),
                child: Text(l10n.weightAddButton),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class WeightSection extends ConsumerWidget {
  const WeightSection({super.key, required this.petId});

  final String petId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final entriesAsync = ref.watch(weightProvider(petId));
    final entries = entriesAsync.valueOrNull ?? [];

    final latestLabel = entries.isNotEmpty
        ? '${entries.last.weight.toStringAsFixed(2)} kg  •  '
          '${DateFormat('d.MM.yyyy').format(entries.last.date)}'
        : null;

    return Theme(
      data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
      child: ExpansionTile(
        tilePadding: EdgeInsets.zero,
        childrenPadding: EdgeInsets.zero,
        initiallyExpanded: false,
        leading: Icon(Icons.monitor_weight_outlined,
            size: 18, color: Theme.of(context).colorScheme.primary),
        title: Text(
          l10n.weightTitle,
          style: Theme.of(context).textTheme.titleSmall?.copyWith(
                color: Theme.of(context).colorScheme.primary,
                fontWeight: FontWeight.bold,
              ),
        ),
        subtitle: latestLabel != null
            ? Text(latestLabel,
                style: Theme.of(context).textTheme.bodySmall)
            : null,
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            IconButton(
              icon: Icon(Icons.add,
                  size: 20, color: Theme.of(context).colorScheme.primary),
              tooltip: l10n.weightAddButton,
              visualDensity: VisualDensity.compact,
              onPressed: () => _showAddSheet(context),
            ),
            const Icon(Icons.expand_more),
          ],
        ),
        children: [
          const SizedBox(height: 8),
          if (entries.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 12),
              child: Text(
                l10n.weightEmpty,
                style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                      color: Theme.of(context).colorScheme.outline,
                    ),
              ),
            )
          else ...[
            if (entries.length >= 2) ...[
              _WeightChart(entries: entries),
              const SizedBox(height: 12),
            ],
            _WeightList(
              entries: entries.reversed.take(10).toList(),
              onDelete: (id) =>
                  ref.read(weightRepositoryProvider).deleteWeight(id),
            ),
          ],
          const SizedBox(height: 8),
        ],
      ),
    );
  }

  Future<void> _showAddSheet(BuildContext context) async {
    await showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => _AddWeightSheet(petId: petId),
    );
  }
}

// ── Wykres ────────────────────────────────────────────────────────────────────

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
    final spots = _spots;
    final minY = _minY;
    final maxY = _maxY;
    final padding = _padding;

    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(8, 16, 16, 8),
        child: SizedBox(
          height: 180,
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
                    reservedSize: 40,
                    getTitlesWidget: (value, meta) => Text(
                      '${value.toStringAsFixed(1)} kg',
                      style: TextStyle(
                        fontSize: 10,
                        color: Theme.of(context).colorScheme.outline,
                      ),
                    ),
                  ),
                ),
                bottomTitles: AxisTitles(
                  sideTitles: SideTitles(
                    showTitles: true,
                    reservedSize: 28,
                    interval: _dateInterval(widget.entries),
                    getTitlesWidget: (value, meta) {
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
                    color: color.withValues(alpha: 0.08),
                  ),
                ),
              ],
              lineTouchData: LineTouchData(
                touchTooltipData: LineTouchTooltipData(
                  getTooltipItems: (spots) => [
                    for (final s in spots)
                      LineTooltipItem(
                        '${s.y.toStringAsFixed(2)} kg',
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
    return (last - first) / (entries.length > 4 ? 4 : entries.length - 1);
  }
}

// ── Lista pomiarów ────────────────────────────────────────────────────────────

class _WeightList extends StatelessWidget {
  const _WeightList({required this.entries, required this.onDelete});

  final List<WeightEntry> entries;
  final void Function(String id) onDelete;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [for (final e in entries) _WeightTile(entry: e, onDelete: onDelete)],
    );
  }
}

class _WeightTile extends StatelessWidget {
  const _WeightTile({required this.entry, required this.onDelete});

  final WeightEntry entry;
  final void Function(String id) onDelete;

  @override
  Widget build(BuildContext context) {
    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: CircleAvatar(
        radius: 20,
        backgroundColor: Theme.of(context)
            .colorScheme
            .primaryContainer,
        child: Text(
          entry.weight.toStringAsFixed(1),
          style: TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.bold,
            color: Theme.of(context).colorScheme.onPrimaryContainer,
          ),
        ),
      ),
      title: Text(
        '${entry.weight.toStringAsFixed(2)} kg',
        style: Theme.of(context)
            .textTheme
            .bodyMedium
            ?.copyWith(fontWeight: FontWeight.w600),
      ),
      subtitle: Text(
        DateFormat('d.MM.yyyy').format(entry.date),
        style: Theme.of(context).textTheme.bodySmall,
      ),
      trailing: IconButton(
        icon: Icon(Icons.delete_outline,
            size: 18, color: Theme.of(context).colorScheme.outline),
        onPressed: () async {
          final l10n = AppLocalizations.of(context);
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
    );
  }
}

// ── Formularz dodawania ───────────────────────────────────────────────────────

class _AddWeightSheet extends ConsumerStatefulWidget {
  const _AddWeightSheet({required this.petId});

  final String petId;

  @override
  ConsumerState<_AddWeightSheet> createState() => _AddWeightSheetState();
}

class _AddWeightSheetState extends ConsumerState<_AddWeightSheet> {
  final _formKey = GlobalKey<FormState>();
  final _weightCtrl = TextEditingController();
  final _noteCtrl = TextEditingController();
  DateTime _date = DateTime.now();
  bool _loading = false;

  @override
  void dispose() {
    _weightCtrl.dispose();
    _noteCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;
    final weight = double.tryParse(_weightCtrl.text.replaceAll(',', '.'));
    if (weight == null) return;

    setState(() => _loading = true);
    try {
      await ref.read(weightRepositoryProvider).addWeight(
            petId: widget.petId,
            weight: weight,
            date: _date,
            note: InputSanitizer.sanitize(_noteCtrl.text, maxLength: 200),
          );
      if (mounted) Navigator.of(context).pop();
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);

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
            Text(l10n.weightAddButton,
                style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 20),

            TextFormField(
              controller: _weightCtrl,
              autofocus: true,
              keyboardType:
                  const TextInputType.numberWithOptions(decimal: true),
              decoration: InputDecoration(
                labelText: l10n.weightFieldWeight,
                suffixText: 'kg',
              ),
              validator: (v) {
                if (v == null || v.trim().isEmpty) return '!';
                final val = double.tryParse(v.replaceAll(',', '.'));
                if (val == null || val <= 0) return '!';
                return null;
              },
            ),
            const SizedBox(height: 16),

            ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(l10n.weightFieldDate),
              subtitle: Text(
                  DateFormat('d.MM.yyyy').format(_date)),
              trailing: const Icon(Icons.calendar_today_outlined),
              onTap: () async {
                final picked = await showDatePicker(
                  context: context,
                  initialDate: _date,
                  firstDate: DateTime(2000),
                  lastDate: DateTime.now(),
                );
                if (picked != null) setState(() => _date = picked);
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
              onPressed: _loading ? null : _submit,
              child: _loading
                  ? const SizedBox(
                      height: 20,
                      width: 20,
                      child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                  : Text(l10n.commonSave),
            ),
          ],
        ),
      ),
    );
  }
}
