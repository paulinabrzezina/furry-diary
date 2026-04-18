import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../l10n/app_localizations.dart';
import '../../pets/data/pet_repository.dart';
import '../../pets/domain/pet_model.dart';
import '../../products/data/product_repository.dart';
import '../../products/domain/product_entry.dart';
import '../data/event_repository.dart';
import '../domain/event_model.dart';
import '../domain/event_type.dart';
import '../domain/recurrence_config.dart';
import '../../../shared/widgets/gradient_app_bar.dart';
import '../../../shared/widgets/gradient_button.dart';
import 'recurrence_section.dart';

final _petsForFormProvider = StreamProvider.autoDispose<List<Pet>>(
  (ref) => ref.watch(petRepositoryProvider).watchPets(),
);

final _recentEventsProvider = StreamProvider.autoDispose<List<PetEvent>>(
  (ref) => ref.watch(eventRepositoryProvider).watchRecentEvents(),
);

class EventFormScreen extends ConsumerStatefulWidget {
  const EventFormScreen({
    super.key,
    this.initialEvent,
    this.preselectedPetId,
    this.preselectedDate,
  });

  /// Przekazywane przy edycji — dane od razu dostępne, bez ładowania z Firestore.
  final PetEvent? initialEvent;
  final String? preselectedPetId;
  final DateTime? preselectedDate;

  @override
  ConsumerState<EventFormScreen> createState() => _EventFormScreenState();
}

class _EventFormScreenState extends ConsumerState<EventFormScreen> {
  final _formKey = GlobalKey<FormState>();
  final _titleCtrl = TextEditingController();
  final _productCtrl = TextEditingController();
  final _diseaseCtrl = TextEditingController();
  final _notesCtrl = TextEditingController();
  final _productFocusNode = FocusNode();

  EventType _type = EventType.vet;
  DateTime _date = DateTime.now();
  TimeOfDay _time = TimeOfDay.now();
  int? _reminderMinutes;
  String? _selectedPetId;
  RecurrenceConfig? _recurrence;
  bool _loading = false;
  bool _showValidationError = false;
  PetEvent? _event;

  bool get _isEditing => widget.initialEvent != null;

  bool get _hasProduct =>
      _type == EventType.medication ||
      _type == EventType.vaccination ||
      _type == EventType.deworming;

  bool get _hasDisease => _type == EventType.vaccination;

  @override
  void initState() {
    super.initState();
    _date = widget.preselectedDate ?? DateTime.now();
    _selectedPetId = widget.preselectedPetId;
    if (widget.initialEvent != null) {
      _populateFromEvent(widget.initialEvent!);
    }
  }

  void _populateFromEvent(PetEvent event) {
    _event = event;
    _titleCtrl.text = event.title;
    _notesCtrl.text = event.notes ?? '';
    _productCtrl.text = event.product ?? '';
    _diseaseCtrl.text = event.disease ?? '';
    _type = event.type;
    _date = event.dateTime;
    _time = TimeOfDay.fromDateTime(event.dateTime);
    _reminderMinutes = event.reminderMinutes;
    _selectedPetId = event.petId;
    _recurrence = event.recurrence;
  }

  @override
  void dispose() {
    _titleCtrl.dispose();
    _productCtrl.dispose();
    _diseaseCtrl.dispose();
    _notesCtrl.dispose();
    _productFocusNode.dispose();
    super.dispose();
  }

  Future<void> _submit(AppLocalizations l10n) async {
    final valid = _formKey.currentState!.validate();
    if (!valid) {
      setState(() => _showValidationError = true);
      return;
    }
    setState(() => _showValidationError = false);

    setState(() => _loading = true);
    final repo = ref.read(eventRepositoryProvider);
    final dateTime = DateTime(
      _date.year, _date.month, _date.day, _time.hour, _time.minute,
    );
    final product =
        _productCtrl.text.trim().isEmpty ? null : _productCtrl.text.trim();
    final disease =
        _diseaseCtrl.text.trim().isEmpty ? null : _diseaseCtrl.text.trim();

    final title = _titleCtrl.text.trim().isEmpty
        ? _type.label(l10n)
        : _titleCtrl.text.trim();

    try {
      if (_isEditing) {
        if (_event != null) {
          await repo.updateEvent(_event!.copyWith(
            title: title,
            type: _type,
            dateTime: dateTime,
            notes: _notesCtrl.text.trim().isEmpty
                ? null
                : _notesCtrl.text.trim(),
            reminderMinutes: _reminderMinutes,
            recurrence: _recurrence,
            product: product,
            disease: disease,
          ));
        }
      } else {
        await repo.addEvent(
          petId: _selectedPetId,
          title: title,
          type: _type,
          dateTime: dateTime,
          notes: _notesCtrl.text.trim().isEmpty
              ? null
              : _notesCtrl.text.trim(),
          reminderMinutes: _reminderMinutes,
          recurrence: _recurrence,
          product: product,
          disease: disease,
        );
      }
      if (mounted) context.pop();
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _confirmDelete(
      BuildContext context, AppLocalizations l10n) async {
    if (_event == null) return;
    final isPl = l10n.localeName == 'pl';

    // Szablon serii fixed → pokaż 3 opcje
    if (_event!.isTemplate) {
      final repo = ref.read(eventRepositoryProvider);
      await showModalBottomSheet<void>(
        context: context,
        builder: (ctx) => SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                leading: const Icon(Icons.delete_forever_outlined),
                title: Text(isPl ? 'Usuń całą serię' : 'Delete entire series'),
                onTap: () async {
                  Navigator.pop(ctx);
                  await repo.deleteSeries(_event!.id);
                  if (mounted) context.pop();
                },
              ),
            ],
          ),
        ),
      );
      return;
    }

    // Zwykłe wydarzenie — standardowy dialog
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(l10n.commonConfirmDelete),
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
    if (confirm == true && mounted) {
      await ref.read(eventRepositoryProvider).deleteEvent(_event!);
      if (mounted) context.pop();
    }
  }

  /// Scala produkty z globalnej bazy (priorytet) z historią własnych wydarzeń.
  Map<String, String?> _buildProductMap(
      List<PetEvent> events, EventType type, List<ProductEntry> dbProducts) {
    final map = <String, String?>{};
    // Baza preparatów — disease z bazy ma priorytet
    for (final p in dbProducts) {
      map[p.name] = p.disease;
    }
    // Historia — uzupełnia produkty spoza bazy; nie nadpisuje disease z bazy
    for (final e in events) {
      if (e.type == type && (e.product?.isNotEmpty ?? false)) {
        map.putIfAbsent(e.product!, () => e.disease);
      }
    }
    return map;
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);

    final petsAsync = ref.watch(_petsForFormProvider);
    if (!_isEditing && _selectedPetId == null) {
      petsAsync.whenData((pets) {
        if (pets.length == 1) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted && _selectedPetId == null) {
              setState(() => _selectedPetId = pets.first.id);
            }
          });
        }
      });
    }

    final allEvents = ref.watch(_recentEventsProvider).valueOrNull ?? [];
    final dbProducts = _hasProduct
        ? (ref.watch(productsByTypeProvider(_type)).valueOrNull ?? <ProductEntry>[])
        : <ProductEntry>[];
    final productMap = _buildProductMap(allEvents, _type, dbProducts);

    return Scaffold(
      appBar: GradientAppBar(
        title: Text(
            _isEditing ? l10n.eventFormEditTitle : l10n.eventFormAddTitle),
        actions: [
          if (_isEditing)
            IconButton(
              icon: const Icon(Icons.delete_outlined),
              onPressed: () => _confirmDelete(context, l10n),
            ),
        ],
      ),
      body: SafeArea(
        top: false,
        child: Form(
          key: _formKey,
          child: ListView(
            padding: const EdgeInsets.all(16),
          children: [
            // Typ
            DropdownButtonFormField<EventType>(
              value: _type,
              decoration: InputDecoration(labelText: l10n.eventFieldType),
              items: EventType.values
                  .map((t) => DropdownMenuItem(
                        value: t,
                        child: Text(t.label(l10n)),
                      ))
                  .toList(),
              onChanged: (v) {
                setState(() {
                  _type = v!;
                  if (!_hasProduct) _productCtrl.clear();
                  if (!_hasDisease) _diseaseCtrl.clear();
                });
              },
            ),
            const SizedBox(height: 16),

            // Zwierzę
            petsAsync.when(
              loading: () => const LinearProgressIndicator(),
              error: (_, __) => const SizedBox(),
              data: (pets) => DropdownButtonFormField<String>(
                value: _selectedPetId,
                decoration: InputDecoration(labelText: l10n.eventFieldPet),
                items: [
                  DropdownMenuItem<String>(
                    value: null,
                    child: Text(l10n.localeName == 'pl' ? 'Brak' : 'None'),
                  ),
                  ...pets.map((p) => DropdownMenuItem(
                        value: p.id,
                        child: Text(p.name),
                      )),
                ],
                onChanged: (v) => setState(() => _selectedPetId = v),
              ),
            ),
            const SizedBox(height: 16),

            // Tytuł (opcjonalny — fallback: nazwa typu)
            TextFormField(
              controller: _titleCtrl,
              maxLength: 100,
              decoration: InputDecoration(labelText: l10n.eventFieldTitle),
            ),
            const SizedBox(height: 16),

            // Preparat (leczenie / szczepienie / odrobaczanie)
            if (_hasProduct) ...[
              _ProductAutocomplete(
                controller: _productCtrl,
                focusNode: _productFocusNode,
                label: l10n.eventFieldProduct,
                productMap: productMap,
                onSelected: (product) {
                  if (_hasDisease) {
                    final disease = productMap[product];
                    if (disease != null && disease.isNotEmpty) {
                      setState(() => _diseaseCtrl.text = disease);
                    }
                  }
                },
              ),
              const SizedBox(height: 16),
            ],

            // Choroba (tylko szczepienie)
            if (_hasDisease) ...[
              TextFormField(
                controller: _diseaseCtrl,
                maxLength: 100,
                decoration: InputDecoration(labelText: l10n.eventFieldDisease),
              ),
              const SizedBox(height: 16),
            ],

            // Data
            _PickerField(
              label: l10n.eventFieldDate,
              value: _date.toLocal().toString().split(' ')[0],
              icon: Icons.calendar_today_outlined,
              onTap: () async {
                final picked = await showDatePicker(
                  context: context,
                  initialDate: _date,
                  firstDate: DateTime(2020),
                  lastDate: DateTime(2100),
                );
                if (picked != null) setState(() => _date = picked);
              },
            ),
            const SizedBox(height: 16),

            // Godzina
            _PickerField(
              label: l10n.eventFieldTime,
              value: _time.format(context),
              icon: Icons.access_time_outlined,
              onTap: () async {
                final picked = await _showWheelTimePicker(context, _time);
                if (picked != null) setState(() => _time = picked);
              },
            ),
            const SizedBox(height: 16),

            // Przypomnienie
            DropdownButtonFormField<int?>(
              value: _reminderMinutes,
              decoration:
                  InputDecoration(labelText: l10n.eventFieldReminder),
              items: [
                DropdownMenuItem(
                    value: null, child: Text(l10n.eventReminderNone)),
                DropdownMenuItem(
                    value: 15, child: Text(l10n.eventReminder15min)),
                DropdownMenuItem(
                    value: 30, child: Text(l10n.eventReminder30min)),
                DropdownMenuItem(
                    value: 60, child: Text(l10n.eventReminder1h)),
                DropdownMenuItem(
                    value: 120, child: Text(l10n.eventReminder2h)),
                DropdownMenuItem(
                    value: 1440, child: Text(l10n.eventReminder1day)),
              ],
              onChanged: (v) => setState(() => _reminderMinutes = v),
            ),
            const SizedBox(height: 16),

            // Notatki
            TextFormField(
              controller: _notesCtrl,
              maxLines: 3,
              maxLength: 1000,
              decoration: InputDecoration(labelText: l10n.eventFieldNotes),
            ),
            const SizedBox(height: 16),

            const Divider(),
            // Powtarzanie
            RecurrenceSection(
              value: _recurrence,
              onChanged: (v) => setState(() => _recurrence = v),
            ),

            const SizedBox(height: 24),

            if (_showValidationError)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: Text(
                  l10n.formValidationRequired,
                  style: TextStyle(
                    color: Theme.of(context).colorScheme.error,
                    fontSize: 13,
                  ),
                  textAlign: TextAlign.center,
                ),
              ),

            GradientButton(
              onPressed: _loading ? null : () => _submit(l10n),
              child: _loading
                  ? const SizedBox(
                      height: 20,
                      width: 20,
                      child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                    )
                  : Text(l10n.commonSave),
            ),
          ],
        ),
      ),
      ),
    );
  }
}

class _PickerField extends StatelessWidget {
  const _PickerField({
    required this.label,
    required this.value,
    required this.icon,
    required this.onTap,
  });

  final String label;
  final String value;
  final IconData icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(6),
      child: InputDecorator(
        decoration: InputDecoration(
          labelText: label,
          suffixIcon: Icon(icon),
        ),
        child: Text(value, style: theme.textTheme.bodyLarge),
      ),
    );
  }
}

Future<TimeOfDay?> _showWheelTimePicker(
    BuildContext context, TimeOfDay initial) async {
  TimeOfDay result = initial;
  final confirmed = await showModalBottomSheet<bool>(
    context: context,
    builder: (ctx) {
      return SafeArea(
        child: SizedBox(
          height: 260,
          child: Column(
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  TextButton(
                    onPressed: () => Navigator.pop(ctx, false),
                    child: Text(MaterialLocalizations.of(context).cancelButtonLabel),
                  ),
                  TextButton(
                    onPressed: () => Navigator.pop(ctx, true),
                    child: Text(MaterialLocalizations.of(context).okButtonLabel),
                  ),
                ],
              ),
              Expanded(
                child: CupertinoDatePicker(
                  mode: CupertinoDatePickerMode.time,
                  use24hFormat: true,
                  initialDateTime: DateTime(
                    2000, 1, 1, initial.hour, initial.minute),
                  onDateTimeChanged: (dt) {
                    result = TimeOfDay(hour: dt.hour, minute: dt.minute);
                  },
                ),
              ),
            ],
          ),
        ),
      );
    },
  );
  return confirmed == true ? result : null;
}

/// Pole "Preparat" z podpowiedziami z historii.
class _ProductAutocomplete extends StatelessWidget {
  const _ProductAutocomplete({
    required this.controller,
    required this.focusNode,
    required this.label,
    required this.productMap,
    required this.onSelected,
  });

  final TextEditingController controller;
  final FocusNode focusNode;
  final String label;
  final Map<String, String?> productMap;
  final ValueChanged<String> onSelected;

  @override
  Widget build(BuildContext context) {
    final options = productMap.keys.toList();

    return RawAutocomplete<String>(
      textEditingController: controller,
      focusNode: focusNode,
      optionsBuilder: (textEditingValue) {
        if (textEditingValue.text.isEmpty) return const [];
        final query = textEditingValue.text.toLowerCase();
        return options
            .where((o) => o.toLowerCase().contains(query))
            .toList();
      },
      onSelected: (selection) {
        controller.text = selection;
        onSelected(selection);
      },
      fieldViewBuilder: (context, ctrl, fn, onFieldSubmitted) {
        return TextFormField(
          controller: ctrl,
          focusNode: fn,
          maxLength: 100,
          decoration: InputDecoration(labelText: label, counterText: ''),
          onFieldSubmitted: (_) => onFieldSubmitted(),
        );
      },
      optionsViewBuilder: (context, onSelected, options) {
        return Align(
          alignment: Alignment.topLeft,
          child: Material(
            elevation: 4,
            borderRadius: BorderRadius.circular(8),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 200),
              child: ListView.builder(
                padding: EdgeInsets.zero,
                shrinkWrap: true,
                itemCount: options.length,
                itemBuilder: (context, index) {
                  final option = options.elementAt(index);
                  return ListTile(
                    dense: true,
                    title: Text(option),
                    onTap: () => onSelected(option),
                  );
                },
              ),
            ),
          ),
        );
      },
    );
  }
}
