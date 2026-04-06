import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';

import '../../../l10n/app_localizations.dart';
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
  RecurrenceType _type = RecurrenceType.afterDone;
  int _selectedPreset = 4; // domyślnie 1 miesiąc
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
            interval: int.tryParse(_customIntervalCtrl.text) ?? 1,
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

  Future<void> _pickEndDate(BuildContext context) async {
    final isPl = AppLocalizations.of(context).localeName == 'pl';
    final picked = await showDatePicker(
      context: context,
      initialDate: _endDate ?? DateTime.now().add(const Duration(days: 30)),
      firstDate: DateTime.now(),
      lastDate: DateTime(2100),
      helpText: isPl ? 'Data końcowa serii' : 'Series end date',
    );
    if (picked != null) {
      setState(() => _endDate = picked);
      _notify();
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final isPl = l10n.localeName == 'pl';
    final theme = Theme.of(context);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Przełącznik główny
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: Text(isPl ? 'Powtarzaj' : 'Repeat'),
          value: _enabled,
          onChanged: (v) {
            setState(() => _enabled = v);
            _notify();
          },
        ),

        if (_enabled) ...[
          // Typ powtarzania
          Text(isPl ? 'Typ:' : 'Type:',
              style: theme.textTheme.labelMedium
                  ?.copyWith(color: theme.colorScheme.outline)),
          const SizedBox(height: 4),
          SegmentedButton<RecurrenceType>(
            segments: [
              ButtonSegment(
                value: RecurrenceType.afterDone,
                label: Text(isPl ? 'Po wykonaniu' : 'After done',
                    style: const TextStyle(fontSize: 12)),
                icon: const Icon(Icons.check_circle_outline, size: 16),
              ),
              ButtonSegment(
                value: RecurrenceType.fixed,
                label: Text(isPl ? 'Co ustalony czas' : 'Fixed schedule',
                    style: const TextStyle(fontSize: 12)),
                icon: const Icon(Icons.schedule, size: 16),
              ),
            ],
            selected: {_type},
            onSelectionChanged: (s) {
              setState(() => _type = s.first);
              _notify();
            },
          ),
          const SizedBox(height: 4),
          Text(
            _type == RecurrenceType.afterDone
                ? (isPl
                    ? 'Następne wydarzenie zaplanowane od momentu oznaczenia jako wykonane'
                    : 'Next event scheduled from when marked as done')
                : (isPl
                    ? 'Następne wydarzenie zaplanowane od pierwotnej daty'
                    : 'Next event scheduled from the original date'),
            style: theme.textTheme.bodySmall
                ?.copyWith(color: theme.colorScheme.outline),
          ),
          const SizedBox(height: 12),

          // Presety
          Text(isPl ? 'Co ile:' : 'Every:',
              style: theme.textTheme.labelMedium
                  ?.copyWith(color: theme.colorScheme.outline)),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              ...List.generate(RecurrencePreset.all.length, (i) {
                final preset = RecurrencePreset.all[i];
                final label = isPl ? preset.labelPl : preset.labelEn;
                final selected = !_custom && _selectedPreset == i;
                return ChoiceChip(
                  label: Text(label,
                      textAlign: TextAlign.center,
                      style: const TextStyle(fontSize: 12)),
                  selected: selected,
                  onSelected: (_) {
                    setState(() {
                      _selectedPreset = i;
                      _custom = false;
                    });
                    _notify();
                  },
                );
              }),
              ChoiceChip(
                label: Text(isPl ? 'Własny' : 'Custom',
                    style: const TextStyle(fontSize: 12)),
                selected: _custom,
                onSelected: (_) {
                  setState(() => _custom = true);
                  _notify();
                },
              ),
            ],
          ),

          // Własny interwał
          if (_custom) ...[
            const SizedBox(height: 12),
            Row(
              children: [
                SizedBox(
                  width: 72,
                  child: TextFormField(
                    controller: _customIntervalCtrl,
                    keyboardType: TextInputType.number,
                    inputFormatters: [
                      FilteringTextInputFormatter.digitsOnly
                    ],
                    decoration: const InputDecoration(
                      contentPadding:
                          EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                      isDense: true,
                    ),
                    onChanged: (_) => _notify(),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: DropdownButtonFormField<RecurrenceUnit>(
                    value: _customUnit,
                    items: RecurrenceUnit.values.map((u) {
                      final label = isPl ? u.labelPl(1) : u.labelEn(1);
                      return DropdownMenuItem(value: u, child: Text(label));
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
          const SizedBox(height: 12),

          // Data końcowa serii (opcjonalna)
          Text(isPl ? 'Koniec serii:' : 'Series end:',
              style: theme.textTheme.labelMedium
                  ?.copyWith(color: theme.colorScheme.outline)),
          const SizedBox(height: 4),
          Row(
            children: [
              Expanded(
                child: InkWell(
                  onTap: () => _pickEndDate(context),
                  borderRadius: BorderRadius.circular(8),
                  child: InputDecorator(
                    decoration: InputDecoration(
                      isDense: true,
                      filled: true,
                      fillColor: Colors.white,
                      contentPadding: const EdgeInsets.symmetric(
                          horizontal: 12, vertical: 10),
                      suffixIcon:
                          const Icon(Icons.calendar_today, size: 18),
                    ),
                    child: Text(
                      _endDate != null
                          ? DateFormat('dd.MM.yyyy').format(_endDate!)
                          : (isPl ? 'Bez końca' : 'No end'),
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: _endDate != null
                            ? null
                            : theme.colorScheme.outline,
                      ),
                    ),
                  ),
                ),
              ),
              if (_endDate != null) ...[
                const SizedBox(width: 8),
                IconButton(
                  icon: const Icon(Icons.clear),
                  tooltip: isPl ? 'Usuń datę końcową' : 'Clear end date',
                  onPressed: () {
                    setState(() => _endDate = null);
                    _notify();
                  },
                ),
              ],
            ],
          ),
          const SizedBox(height: 8),
        ],
      ],
    );
  }
}
