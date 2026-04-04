import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../l10n/app_localizations.dart';
import '../domain/recurrence_config.dart';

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
  // index wybranego presetu, -1 = własny
  int _selectedPreset = 4; // domyślnie 1 miesiąc
  bool _custom = false;
  final _customIntervalCtrl = TextEditingController(text: '1');
  final _maxOccurrencesCtrl = TextEditingController();
  RecurrenceUnit _customUnit = RecurrenceUnit.months;

  @override
  void initState() {
    super.initState();
    final v = widget.value;
    if (v != null) {
      _enabled = true;
      _type = v.type;
      if (v.maxOccurrences != null) {
        _maxOccurrencesCtrl.text = v.maxOccurrences.toString();
      }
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
    _maxOccurrencesCtrl.dispose();
    super.dispose();
  }

  RecurrenceConfig _buildConfig() {
    final maxOcc = _type == RecurrenceType.fixed
        ? int.tryParse(_maxOccurrencesCtrl.text)
        : null;
    final preset = _custom
        ? RecurrenceConfig(
            type: _type,
            interval: int.tryParse(_customIntervalCtrl.text) ?? 1,
            unit: _customUnit,
            maxOccurrences: maxOcc,
          )
        : RecurrencePreset.all[_selectedPreset].config.copyWith(
            type: _type, maxOccurrences: maxOcc);
    return preset;
  }

  void _notify() {
    widget.onChanged(_enabled ? _buildConfig() : null);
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
                final label =
                    isPl ? preset.labelPl : preset.labelEn;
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
              // Własny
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
          const SizedBox(height: 8),

          // Liczba powtórzeń (tylko stały typ)
          if (_type == RecurrenceType.fixed) ...[
            const SizedBox(height: 12),
            TextFormField(
              controller: _maxOccurrencesCtrl,
              keyboardType: TextInputType.number,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
              decoration: InputDecoration(
                labelText: isPl ? 'Liczba powtórzeń (puste = bez limitu)' : 'Repetitions (empty = unlimited)',
              ),
              onChanged: (_) => _notify(),
            ),
          ],
          const SizedBox(height: 8),
        ],
      ],
    );
  }
}

extension on RecurrenceConfig {
  RecurrenceConfig copyWith({RecurrenceType? type, int? maxOccurrences}) =>
      RecurrenceConfig(
        type: type ?? this.type,
        interval: interval,
        unit: unit,
        maxOccurrences: maxOccurrences ?? this.maxOccurrences,
      );
}
