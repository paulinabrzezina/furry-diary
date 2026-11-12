import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../core/providers/auth_provider.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/services/error_reporter.dart';
import '../../../core/utils/network_error.dart';
import '../../../core/utils/input_sanitizer.dart';
import '../../../core/utils/save_with_timeout.dart';
import '../../../l10n/app_localizations.dart';
import '../../products/data/product_repository.dart';
import '../../products/domain/product_entry.dart';
import '../../products/presentation/product_autocomplete_field.dart';
import '../data/event_providers.dart';
import '../data/event_repository.dart';
import '../domain/assignment.dart';
import '../domain/event_model.dart';
import '../domain/event_type.dart';
import '../domain/recurrence_config.dart';
import '../../../shared/widgets/dialog_actions.dart';
import '../../../shared/widgets/gradient_app_bar.dart';
import '../../../shared/widgets/gradient_button.dart';
import '../../../shared/widgets/pet_cards.dart';
import '../../pets/data/pet_providers.dart';
import '../../pets/domain/pet_model.dart';
import 'assignee_label.dart';
import 'recurrence_section.dart';

class EventFormScreen extends ConsumerStatefulWidget {
  const EventFormScreen({
    super.key,
    this.initialEvent,
    this.preselectedPetId,
    this.preselectedDate,
    this.occurrenceAt,
  });

  /// Passed when editing – data immediately available, without loading from Firestore.
  final PetEvent? initialEvent;
  final String? preselectedPetId;
  final DateTime? preselectedDate;

  /// The occurrence a series was opened from (route `at` parameter) – lets
  /// delete offer "this occurrence" and "from here", not only the series.
  final DateTime? occurrenceAt;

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

  /// Co-owner responsible for the event (null = everyone).
  String? _assigneeId;
  RecurrenceConfig? _recurrence;
  bool _loading = false;
  bool _showValidationError = false;
  PetEvent? _event;

  bool get _isEditing => widget.initialEvent != null;

  Future<void> _onReminderChanged(int? value) async {
    if (value == null) {
      setState(() => _reminderMinutes = null);
      return;
    }
    var status = await Permission.notification.status;
    // Ask the system only when it makes sense – on permanent denial the system
    // won't show the dialog anyway, so we go straight to settings.
    if (!status.isGranted && !status.isPermanentlyDenied) {
      status = await Permission.notification.request();
    }
    if (!mounted) return;
    if (status.isGranted) {
      setState(() => _reminderMinutes = value);
      return;
    }
    // No permission – revert the reminder choice.
    setState(() => _reminderMinutes = null);
    if (status.isPermanentlyDenied) {
      await _promptNotificationSettings();
    } else {
      final l10n = AppLocalizations.of(context);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(l10n.notificationsBlocked),
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  /// Notifications permanently denied – explain and offer to open the system
  /// settings (instead of jumping abruptly to settings).
  Future<void> _promptNotificationSettings() async {
    if (!mounted) return;
    final l10n = AppLocalizations.of(context);
    final open = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(l10n.notificationsDisabledTitle),
        content: Text(l10n.notificationsDisabledBody),
        actions: [
          DialogActions(
            cancelLabel: l10n.commonCancel,
            actionLabel: l10n.notificationsOpenSettings,
            onCancel: () => Navigator.pop(ctx, false),
            onAction: () => Navigator.pop(ctx, true),
          ),
        ],
      ),
    );
    if (open == true) await openAppSettings();
  }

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
    } else {
      _applyNewEventDefaults();
    }
  }

  /// Sensible defaults for a new event: the next full hour (09:00 on another
  /// day) instead of the current minute, a reminder 1 h before (reminders
  /// are the point of the app; permission is asked on save), and the pet
  /// used last time – "no pet" by default made accidental personal events.
  void _applyNewEventDefaults() {
    final now = DateTime.now();
    final isToday = _date.year == now.year &&
        _date.month == now.month &&
        _date.day == now.day;
    if (isToday) {
      // Full hour at least an hour ahead, so the default 1 h reminder is
      // still in the future (14:20 → 16:00, reminder 15:00). With the next
      // full hour the reminder had already passed and never fired.
      final next = DateTime(now.year, now.month, now.day, now.hour + 2);
      _date = next; // may roll over to tomorrow late in the evening
      _time = TimeOfDay(hour: next.hour, minute: 0);
    } else {
      _time = const TimeOfDay(hour: 9, minute: 0);
    }
    _reminderMinutes = 60;
    if (_selectedPetId == null) {
      SharedPreferences.getInstance().then((prefs) {
        final last = prefs.getString(_lastPetPrefKey);
        if (mounted && last != null) setState(() => _rememberedPetId = last);
      }).catchError((_) {});
    }
  }

  /// Pet used for the previous new event – applied only once the pet list
  /// confirms it still exists (a deleted or left pet made saving fail).
  String? _rememberedPetId;
  bool _petChosenByUser = false;

  /// The pet avatar row – scrolled to the selected pet once, so a pet far
  /// right in the list isn't cut off when editing.
  final _petRowScroll = ScrollController();
  bool _scrolledToPet = false;

  static const _lastPetPrefKey = 'last_event_pet_id';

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
    _assigneeId = event.assigneeId;
    _recurrence = event.recurrence;
  }

  @override
  void dispose() {
    _titleCtrl.dispose();
    _productCtrl.dispose();
    _diseaseCtrl.dispose();
    _notesCtrl.dispose();
    _productFocusNode.dispose();
    _petRowScroll.dispose();
    super.dispose();
  }

  /// The selected pet among [pets] (null for a personal event or while the
  /// pets are loading).
  Pet? _petIn(List<Pet>? pets, String? id) =>
      pets?.where((p) => p.id == id).firstOrNull;

  /// The assignee to save: what the field shows ([effectiveAssignee]).
  String? get _assigneeToSave {
    final pet =
        _petIn(ref.read(petsForFormProvider).valueOrNull, _selectedPetId);
    if (pet == null) return _assigneeId; // not loaded – the repository checks
    return effectiveAssignee(pet, _assigneeId);
  }

  Future<void> _submit(AppLocalizations l10n) async {
    final valid = _formKey.currentState!.validate();
    if (!valid) {
      setState(() => _showValidationError = true);
      return;
    }
    setState(() => _showValidationError = false);

    setState(() => _loading = true);
    var synced = true;
    final repo = ref.read(eventRepositoryProvider);
    final dateTime = DateTime(
      _date.year, _date.month, _date.day, _time.hour, _time.minute,
    );
    final title = InputSanitizer.sanitize(_titleCtrl.text, maxLength: 100) ??
        _type.label(l10n);
    final product = InputSanitizer.sanitize(_productCtrl.text, maxLength: 100);
    final disease = InputSanitizer.sanitize(_diseaseCtrl.text, maxLength: 100);
    final notes = InputSanitizer.sanitize(_notesCtrl.text, maxLength: 1000);

    try {
      if (_isEditing) {
        if (_event != null) {
          synced = await saveWithTimeout(repo.updateEvent(_event!.copyWith(
            title: title,
            type: _type,
            dateTime: dateTime,
            notes: notes,
            reminderMinutes: _reminderMinutes,
            recurrence: _recurrence,
            product: product,
            disease: disease,
            petId: _selectedPetId,
            assigneeId: _assigneeToSave,
          ), original: _event));
        }
      } else {
        synced = await saveWithTimeout(repo.addEvent(
          petId: _selectedPetId,
          title: title,
          type: _type,
          dateTime: dateTime,
          notes: notes,
          reminderMinutes: _reminderMinutes,
          recurrence: _recurrence,
          product: product,
          disease: disease,
          assigneeId: _assigneeToSave,
        ));
      }
      if (!synced && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(l10n.commonSavedOffline),
          behavior: SnackBarBehavior.floating,
        ));
      }
      // The event has a reminder, but permission was (permanently) revoked –
      // the reminder won't appear, so direct the user to settings.
      if (mounted && _reminderMinutes != null) {
        final status = await Permission.notification.status;
        if (status.isPermanentlyDenied) await _promptNotificationSettings();
      }
      if (!_isEditing && _selectedPetId != null) {
        SharedPreferences.getInstance()
            .then((p) => p.setString(_lastPetPrefKey, _selectedPetId!))
            .catchError((_) => false);
      }
      if (mounted) context.pop();
    } catch (e, st) {
      // Used to escape unhandled (no message) – e.g. a pet the user no
      // longer owns, or a rules rejection.
      reportError(e, st, 'event save failed');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(errorMessage(l10n, e)),
          behavior: SnackBarBehavior.floating,
        ));
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _confirmDelete(
      BuildContext context, AppLocalizations l10n) async {
    if (_event == null) return;
    // Fixed series template → the same options as on an occurrence's screen;
    // "this one" and "from here" need the occurrence the form was opened from.
    if (_event!.isTemplate) {
      final repo = ref.read(eventRepositoryProvider);
      final template = _event!;
      final at = widget.occurrenceAt;
      Widget option(BuildContext sheet, IconData icon, String label,
              Future<void> Function() delete) =>
          ListTile(
            leading: Icon(icon),
            title: Text(label),
            onTap: () async {
              Navigator.pop(sheet);
              final confirm = await showDialog<bool>(
                context: context,
                builder: (dCtx) => AlertDialog(
                  title: Text(l10n.commonConfirmDelete),
                  actions: [
                    DialogActions(
                      cancelLabel: l10n.commonCancel,
                      actionLabel: l10n.commonDelete,
                      onCancel: () => Navigator.pop(dCtx, false),
                      onAction: () => Navigator.pop(dCtx, true),
                    ),
                  ],
                ),
              );
              if (confirm != true || !mounted) return;
              await _runDelete(l10n, delete);
            },
          );
      await showModalBottomSheet<void>(
        context: context,
        builder: (ctx) => SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (at != null) ...[
                option(
                  ctx,
                  Icons.delete_outline,
                  l10n.eventDeleteOccurrence,
                  () => repo.deleteOccurrence(template.copyWith(
                      dateTime: at, templateId: template.id, isTemplate: false)),
                ),
                option(
                  ctx,
                  Icons.remove_circle_outline,
                  l10n.eventDeleteFromHere,
                  () => repo.deleteSeriesFromDate(template.id, at),
                ),
              ],
              option(
                ctx,
                Icons.delete_forever_outlined,
                l10n.eventDeleteSeries,
                () => repo.deleteSeries(template.id),
              ),
            ],
          ),
        ),
      );
      return;
    }

    // Regular event – standard dialog
    final confirm = await showDialog<bool>(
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
    if (confirm == true && mounted) {
      final repo = ref.read(eventRepositoryProvider);
      await _runDelete(l10n, () => repo.deleteEvent(_event!));
    }
  }

  /// Deletes and leaves the form. Offline Firestore never confirms the delete
  /// (it is applied locally), so awaiting it directly kept the screen stuck.
  Future<void> _runDelete(
      AppLocalizations l10n, Future<void> Function() delete) async {
    try {
      await saveWithTimeout(delete());
      // true = deleted: the event's screen below closes too.
      if (mounted) context.pop(true);
    } catch (e, st) {
      reportError(e, st, 'event delete failed');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(errorMessage(l10n, e)),
          behavior: SnackBarBehavior.floating,
        ));
      }
    }
  }

  static bool _isSharedType(EventType t) =>
      t == EventType.medication || t == EventType.deworming;

  /// Merges products from the global database (priority) with the user's own event history.
  Map<String, String?> _buildProductMap(
      List<PetEvent> events, EventType type, List<ProductEntry> dbProducts) {
    final map = <String, String?>{};
    // Names already suggested, compared like the admin duplicate check, so
    // "bravecto" typed in an event doesn't show next to "Bravecto" from the
    // database (or twice with different case from the history).
    final seen = <String>{};
    // Product database – disease from the database takes priority
    for (final p in dbProducts) {
      if (seen.add(normalizeProductName(p.name))) map[p.name] = p.disease;
    }
    // History – fills in products not in the database; doesn't overwrite disease from the database.
    // Treatment and deworming share a common history.
    for (final e in events) {
      final typeMatch = _isSharedType(type)
          ? _isSharedType(e.type)
          : e.type == type;
      final product = e.product?.trim() ?? '';
      if (typeMatch &&
          product.isNotEmpty &&
          seen.add(normalizeProductName(product))) {
        map[product] = e.disease;
      }
    }
    return map;
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);

    final petsAsync = ref.watch(petsForFormProvider);
    if (!_isEditing && _selectedPetId == null && !_petChosenByUser) {
      petsAsync.whenData((pets) {
        final remembered = pets.any((p) => p.id == _rememberedPetId)
            ? _rememberedPetId
            : null;
        final pick = remembered ?? (pets.length == 1 ? pets.first.id : null);
        if (pick != null) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted && _selectedPetId == null) {
              setState(() => _selectedPetId = pick);
            }
          });
        }
      });
    }

    final myUid = ref.watch(authUserProvider).valueOrNull?.uid;
    final selectedPet = _petIn(petsAsync.valueOrNull, _selectedPetId);
    final shared = selectedPet != null && selectedPet.ownerIds.length > 1;
    final ownerEmails = shared
        ? ref.watch(petOwnerEmailsProvider(selectedPet.id)).valueOrNull ??
            const <String, String>{}
        : const <String, String>{};

    final allEvents = ref.watch(recentEventsProvider).valueOrNull ?? [];
    final dbProducts = _hasProduct
        ? (_isSharedType(_type)
            ? (ref.watch(sharedMedicationProductsProvider).valueOrNull ?? <ProductEntry>[])
            : (ref.watch(productsByTypeProvider(_type)).valueOrNull ?? <ProductEntry>[]))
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
            padding: const EdgeInsets.symmetric(
                horizontal: AppTheme.screenGutter, vertical: 16),
          children: [
            // Type – coloured pills with the type icon (same look as the
            // event tiles)
            _FieldLabel(l10n.eventFieldType),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final t in EventType.values)
                  _TypePill(
                    type: t,
                    selected: t == _type,
                    onTap: () => setState(() {
                      _type = t;
                      if (!_hasProduct) _productCtrl.clear();
                      if (!_hasDisease) _diseaseCtrl.clear();
                    }),
                  ),
              ],
            ),
            const SizedBox(height: 20),

            // Pet – avatars in a sideways-scrolling row, "None" first
            _FieldLabel(l10n.eventFieldPet),
            petsAsync.when(
              loading: () => const LinearProgressIndicator(),
              error: (_, __) => const SizedBox(),
              data: (pets) {
                // A remembered pet that no longer exists selects nothing.
                final selected = pets.any((p) => p.id == _selectedPetId)
                    ? _selectedPetId
                    : null;
                void choose(String? id) => setState(() {
                      _selectedPetId = id;
                      // an explicit "None" must not be auto-replaced again
                      _petChosenByUser = true;
                      // the assignee must be an owner of the chosen pet
                      final pet = _petIn(pets, id);
                      _assigneeId = pet == null
                          ? null
                          : effectiveAssignee(pet, _assigneeId);
                    });
                if (!_scrolledToPet && selected != null) {
                  _scrolledToPet = true;
                  // "None" comes first, then the pets, each
                  // _PetChoice.extent wide. Centre the selected one (only
                  // this row scrolls, not the form).
                  final index = pets.indexWhere((p) => p.id == selected) + 1;
                  WidgetsBinding.instance.addPostFrameCallback((_) {
                    if (!_petRowScroll.hasClients) return;
                    final pos = _petRowScroll.position;
                    final target = index * _PetChoice.extent -
                        (pos.viewportDimension - _PetChoice.extent) / 2;
                    _petRowScroll
                        .jumpTo(target.clamp(0.0, pos.maxScrollExtent));
                  });
                }
                return SizedBox(
                  height: 90,
                  child: ListView(
                    controller: _petRowScroll,
                    scrollDirection: Axis.horizontal,
                    children: [
                      _PetChoice(
                        label: l10n.commonNone,
                        selected: selected == null,
                        onTap: () => choose(null),
                        picture: Icon(Icons.block_rounded,
                            color: Theme.of(context)
                                .colorScheme
                                .onSurfaceVariant),
                      ),
                      for (final p in pets)
                        _PetChoice(
                          label: p.name,
                          selected: selected == p.id,
                          onTap: () => choose(p.id),
                          picture: PetPicture(pet: p, iconSize: 26),
                        ),
                    ],
                  ),
                );
              },
            ),
            const SizedBox(height: 16),

            // Assignee – only for a pet with several owners
            if (shared) ...[
              DropdownButtonFormField<String?>(
                // An assignee who has left the pet shows (and saves) as
                // "everyone".
                value: effectiveAssignee(selectedPet, _assigneeId),
                borderRadius: BorderRadius.circular(16),
                decoration: InputDecoration(
                  labelText: l10n.eventFieldAssignee,
                  helperText: l10n.eventAssigneeHint,
                  helperMaxLines: 2,
                ),
                items: [
                  DropdownMenuItem(
                      value: null, child: Text(l10n.eventAssigneeEveryone)),
                  for (final id in ownersMeFirst(selectedPet, myUid))
                    DropdownMenuItem(
                      value: id,
                      child: Text(
                        ownerLabel(l10n, ownerEmails, id, myUid),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                ],
                onChanged: (v) => setState(() => _assigneeId = v),
              ),
              const SizedBox(height: 16),
            ],

            // Title (optional – fallback: type name)
            TextFormField(
              controller: _titleCtrl,
              maxLength: 100,
              decoration: InputDecoration(labelText: l10n.eventFieldTitle),
            ),
            const SizedBox(height: 16),

            // Product (treatment / vaccination / deworming)
            if (_hasProduct) ...[
              ProductAutocompleteField(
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

            // Disease (vaccination only)
            if (_hasDisease) ...[
              TextFormField(
                controller: _diseaseCtrl,
                maxLength: 100,
                decoration: InputDecoration(labelText: l10n.eventFieldDisease),
              ),
              const SizedBox(height: 16),
            ],

            // Date
            _PickerField(
              label: l10n.eventFieldDate,
              // same date format as everywhere else in the app (was ISO)
              value: DateFormat('d.MM.yyyy').format(_date),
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

            // Time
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

            // Reminder
            DropdownButtonFormField<int?>(
              value: _reminderMinutes,
              borderRadius: BorderRadius.circular(16),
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
              onChanged: (v) => _onReminderChanged(v),
            ),
            const SizedBox(height: 16),

            // Notes
            TextFormField(
              controller: _notesCtrl,
              maxLines: 3,
              maxLength: 1000,
              decoration: InputDecoration(labelText: l10n.eventFieldNotes),
            ),
            const SizedBox(height: 16),

            // Recurrence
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

/// "Product" field with suggestions from history.

class _FieldLabel extends StatelessWidget {
  const _FieldLabel(this.text);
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

/// Event-type choice: the type icon on a tint of its colour; the selected
/// one gets a stronger tint and a border in the type colour.
class _TypePill extends StatelessWidget {
  const _TypePill({
    required this.type,
    required this.selected,
    required this.onTap,
  });

  final EventType type;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final base = type.color;
    // The raw type colours are too light for text/icons on their tint.
    final fg = isDark ? base : Color.lerp(base, Colors.black, 0.35)!;
    return Semantics(
      button: true,
      selected: selected,
      child: Material(
        color: selected
            ? base.withValues(alpha: isDark ? 0.3 : 0.2)
            : theme.colorScheme.surface,
        shape: StadiumBorder(
          side: BorderSide(
            color: selected ? fg : Colors.transparent,
            width: 1.5,
          ),
        ),
        child: InkWell(
          customBorder: const StadiumBorder(),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(10, 8, 14, 8),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(type.icon, size: 18, color: fg),
                const SizedBox(width: 6),
                Text(
                  type.label(AppLocalizations.of(context)),
                  style: theme.textTheme.labelLarge?.copyWith(
                    fontWeight: FontWeight.w700,
                    color: selected ? fg : theme.colorScheme.onSurface,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Round pet (or "None") choice with the name below; the selected one gets
/// an accent ring.
class _PetChoice extends StatelessWidget {
  const _PetChoice({
    required this.label,
    required this.selected,
    required this.onTap,
    required this.picture,
  });

  /// Width of one choice including the gap after it.
  static const extent = 80.0;

  final String label;
  final bool selected;
  final VoidCallback onTap;
  final Widget picture;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = AppColors.of(context);
    return Semantics(
      button: true,
      selected: selected,
      label: label,
      excludeSemantics: true,
      child: GestureDetector(
        onTap: onTap,
        child: Container(
          width: 72,
          margin: const EdgeInsets.only(right: 8),
          child: Column(
            children: [
              Container(
                width: 60,
                height: 60,
                padding: const EdgeInsets.all(3),
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: selected
                        ? theme.colorScheme.primary
                        : colors.outlineSoft,
                    width: selected ? 3 : 1.5,
                  ),
                ),
                child: ClipOval(
                  child: ColoredBox(
                    color: colors.track,
                    child: Center(child: picture),
                  ),
                ),
              ),
              const SizedBox(height: 6),
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.labelMedium?.copyWith(
                  fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
                  color: selected
                      ? theme.colorScheme.primary
                      : theme.colorScheme.onSurface,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
