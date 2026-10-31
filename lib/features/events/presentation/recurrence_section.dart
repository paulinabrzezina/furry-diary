import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';

import '../../../core/theme/app_theme.dart';
import '../../../l10n/app_localizations.dart';
import '../../../shared/widgets/filter_pills.dart';
import '../domain/recurrence_config.dart' show RecurrenceConfig, RecurrencePreset, RecurrenceType, RecurrenceUnit;

class RecurrenceSection extends StatefulWidget {
  const RecurrenceSection({
    super.key,
    required this.value,
    required this.onChanged,
  });

  final RecurrenceConfig? value;
  final ValueChanged<RecurrenceConfig?> onChanged;

  @override
  State<RecurrenceSection> createState() => _RecurrenceSectionState();
}

class _RecurrenceSectionState extends State<RecurrenceSection> {
  bool _enabled = false;
  RecurrenceType _type = RecurrenceType.fixed;
  int _selectedPreset = 5; // default 1 month
  bool _custom = false;
  final _customIntervalCtrl = TextEditingController(text: '1');
  RecurrenceUnit _customUnit = RecurrenceUnit.months;
  DateTime? _endDate;

  @override
  void initState() {
    super.initState();
    final v = widget.value;
    if (v != null) {
      _enabled = true;
      _type = v.type;
      _endDate = v.endDate;
      final idx = RecurrencePreset.all
          .indexWhere((p) => p.config.interval == v.interval && p.config.unit == v.unit);
      if (idx >= 0) {
        _selectedPreset = idx;
        _custom = false;
      } else {
        _custom = true;
        _customIntervalCtrl.text = v.interval.toString();
        _customUnit = v.unit;
      }
    }
  }

  @override
  void dispose() {
    _customIntervalCtrl.dispose();
    super.dispose();
  }

  RecurrenceConfig _buildConfig() {
    final preset = _custom
        ? RecurrenceConfig(
            type: _type,
            // At least 1 – an interval of 0 would make occurrence generation loop forever.
            interval: (int.tryParse(_customIntervalCtrl.text) ?? 1).clamp(1, 999),
            unit: _customUnit,
            endDate: _endDate,
          )
        : RecurrenceConfig(
            type: _type,
            interval: RecurrencePreset.all[_selectedPreset].config.interval,
            unit: RecurrencePreset.all[_selectedPreset].config.unit,
            endDate: _endDate,
          );
    return preset;
  }

  void _notify() {
    widget.onChanged(_enabled ? _buildConfig() : null);
  }

  void _setEnabled(bool v) {
    setState(() => _enabled = v);
    _notify();
  }

  Future<void> _pickEndDate(BuildContext context) async {
    final l10n = AppLocalizations.of(context);
    final today = DateUtils.dateOnly(DateTime.now());
    final initial = _endDate ?? today.add(const Duration(days: 30));
    final picked = await showDatePicker(
      context: context,
      initialDate: initial,
      // An ended series (or one cut with "delete from here") keeps a past
      // end date – the picker asserts when it is before firstDate.
      firstDate: initial.isBefore(today) ? DateUtils.dateOnly(initial) : today,
      lastDate: DateTime(2100),
      helpText: l10n.recurrenceSeriesEndDate,
    );
    if (picked != null) {
      setState(() => _endDate = picked);
      _notify();
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final colors = AppColors.of(context);

    // Inputs inside the card sit on the page ground so they stand out from
    // the card's surface.
    final fieldDecoration = InputDecoration(fillColor: colors.ground);

    return Material(
      color: scheme.surface,
      borderRadius: BorderRadius.circular(20),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Main toggle – the whole header row is tappable
          InkWell(
            onTap: () => _setEnabled(!_enabled),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(14, 10, 8, 10),
              child: Row(
                children: [
                  Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(
                      color: scheme.primaryContainer,
                      shape: BoxShape.circle,
                    ),
                    child: Icon(Icons.repeat_rounded,
                        size: 22, color: scheme.onPrimaryContainer),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      l10n.recurrenceRepeat,
                      style: theme.textTheme.titleSmall
                          ?.copyWith(fontWeight: FontWeight.w700),
                    ),
                  ),
                  Switch(value: _enabled, onChanged: _setEnabled),
                ],
              ),
            ),
          ),

          AnimatedSize(
            duration: const Duration(milliseconds: 200),
            curve: Curves.easeOut,
            alignment: Alignment.topCenter,
            child: !_enabled
                ? const SizedBox(width: double.infinity)
                : Padding(
                    padding: const EdgeInsets.fromLTRB(14, 0, 14, 16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Divider(height: 1, color: colors.line),
                        const SizedBox(height: 14),

                        // Recurrence type
                        _Label(l10n.recurrenceType),
                        SegmentedPills<RecurrenceType>(
                          options: {
                            RecurrenceType.fixed: l10n.recurrenceFixed,
                            RecurrenceType.afterDone: l10n.recurrenceAfterDone,
                          },
                          selected: _type,
                          onChanged: (t) {
                            setState(() => _type = t);
                            _notify();
                          },
                        ),
                        const SizedBox(height: 8),
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 4),
                          child: Text(
                            _type == RecurrenceType.afterDone
                                ? l10n.recurrenceAfterDoneDesc
                                : l10n.recurrenceFixedDesc,
                            style: theme.textTheme.bodySmall
                                ?.copyWith(color: scheme.onSurfaceVariant),
                          ),
                        ),
                        const SizedBox(height: 18),

                        // Presets
                        _Label(l10n.recurrenceEvery),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            for (var i = 0; i < RecurrencePreset.all.length; i++)
                              _IntervalPill(
                                label: RecurrencePreset.all[i].label(l10n),
                                selected: !_custom && _selectedPreset == i,
                                onTap: () {
                                  setState(() {
                                    _selectedPreset = i;
                                    _custom = false;
                                  });
                                  _notify();
                                },
                              ),
                            _IntervalPill(
                              label: l10n.recurrenceCustom,
                              icon: Icons.tune_rounded,
                              selected: _custom,
                              onTap: () {
                                setState(() => _custom = true);
                                _notify();
                              },
                            ),
                          ],
                        ),

                        // Custom interval
                        if (_custom) ...[
                          const SizedBox(height: 12),
                          Row(
                            children: [
                              SizedBox(
                                width: 80,
                                child: TextFormField(
                                  controller: _customIntervalCtrl,
                                  keyboardType: TextInputType.number,
                                  textAlign: TextAlign.center,
                                  inputFormatters: [
                                    FilteringTextInputFormatter.digitsOnly
                                  ],
                                  decoration: fieldDecoration,
                                  onChanged: (_) => _notify(),
                                ),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: DropdownButtonFormField<RecurrenceUnit>(
                                  value: _customUnit,
                                  borderRadius: BorderRadius.circular(16),
                                  decoration: fieldDecoration,
                                  items: RecurrenceUnit.values.map((u) {
                                    return DropdownMenuItem(
                                        value: u, child: Text(u.label(l10n)));
                                  }).toList(),
                                  onChanged: (u) {
                                    setState(() => _customUnit = u!);
                                    _notify();
                                  },
                                ),
                              ),
                            ],
                          ),
                        ],
                        const SizedBox(height: 18),

                        // Series end date (optional)
                        _Label(l10n.recurrenceSeriesEnd),
                        InkWell(
                          onTap: () => _pickEndDate(context),
                          borderRadius: BorderRadius.circular(14),
                          child: InputDecorator(
                            decoration: fieldDecoration.copyWith(
                              suffixIcon: _endDate != null
                                  ? IconButton(
                                      icon: const Icon(Icons.close_rounded),
                                      tooltip: l10n.recurrenceClearEndDate,
                                      onPressed: () {
                                        setState(() => _endDate = null);
                                        _notify();
                                      },
                                    )
                                  : const Icon(Icons.event_outlined),
                            ),
                            child: Text(
                              _endDate != null
                                  ? DateFormat('d.MM.yyyy').format(_endDate!)
                                  : l10n.recurrenceNoEnd,
                              style: theme.textTheme.bodyLarge?.copyWith(
                                color: _endDate != null
                                    ? null
                                    : scheme.onSurfaceVariant,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
          ),
        ],
      ),
    );
  }
}

class _Label extends StatelessWidget {
  const _Label(this.text);
  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(left: 4, bottom: 8),
      child: Text(
        text,
        style: Theme.of(context)
            .textTheme
            .labelLarge
            ?.copyWith(fontWeight: FontWeight.w700),
      ),
    );
  }
}

/// Interval choice: inactive pills sit on the track colour, the selected one
/// is filled with the primary colour. Labels may span two lines (the hour
/// presets show "×/day" below).
class _IntervalPill extends StatelessWidget {
  const _IntervalPill({
    required this.label,
    required this.selected,
    required this.onTap,
    this.icon,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final fg = selected ? scheme.onPrimary : scheme.onSurface;
    return Semantics(
      button: true,
      selected: selected,
      child: Material(
        color: selected ? scheme.primary : AppColors.of(context).track,
        borderRadius: BorderRadius.circular(14),
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 40, minWidth: 64),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  if (icon != null) ...[
                    Icon(icon, size: 16, color: fg),
                    const SizedBox(width: 4),
                  ],
                  Text(
                    label,
                    textAlign: TextAlign.center,
                    style: theme.textTheme.labelLarge?.copyWith(
                      fontWeight: FontWeight.w700,
                      color: fg,
                      height: 1.2,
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
}
