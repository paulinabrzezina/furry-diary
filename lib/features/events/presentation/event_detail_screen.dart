import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/providers/auth_provider.dart';
import '../../../core/router/app_router.dart';
import '../../../core/services/error_reporter.dart';
import '../../../core/utils/network_error.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/date_utils.dart';
import '../../../core/utils/save_with_timeout.dart';
import '../../../l10n/app_localizations.dart';
import '../../../shared/widgets/dialog_actions.dart';
import '../../../shared/widgets/gradient_app_bar.dart';
import '../../../shared/widgets/gradient_button.dart';
import '../../../shared/widgets/pet_avatar.dart';
import '../../../shared/widgets/time_picker.dart';
import '../data/event_providers.dart';
import '../data/event_repository.dart';
import '../domain/event_model.dart';
import '../domain/event_type.dart';
import '../../clinics/data/clinic_repository.dart';
import '../../clinics/domain/clinic_address.dart';
import '../../clinics/domain/vet_clinic.dart';
import '../../products/domain/product_entry.dart';
import '../domain/recurrence_config.dart';
import '../../pets/data/pet_providers.dart';
import 'assignee_label.dart';

class EventDetailScreen extends ConsumerStatefulWidget {
  const EventDetailScreen({
    super.key,
    required this.eventId,
    this.event,
    this.occurrenceAt,
  });

  final String eventId;
  final PetEvent? event;

  /// Occurrence of a series template to show when there is no [event]
  /// (a reminder tap passes it in the route's `at` query parameter).
  final DateTime? occurrenceAt;

  @override
  ConsumerState<EventDetailScreen> createState() => _EventDetailScreenState();
}

class _EventDetailScreenState extends ConsumerState<EventDetailScreen> {
  bool _deleting = false;
  bool _togglingDone = false;

  /// Occurrence picked for a template opened without `at` (reminders
  /// scheduled before the parameter existed). Kept once picked, so marking it
  /// done doesn't jump the screen to the next occurrence.
  DateTime? _fallbackOccurrence;

  /// The occurrence a bare series template stands for, or null when [e] is
  /// not a series template.
  DateTime? _templateOccurrence(PetEvent e) {
    final rec = e.recurrence;
    if (!e.isTemplate || rec == null) return null;
    if (widget.occurrenceAt != null) return widget.occurrenceAt;
    final now = DateTime.now();
    return _fallbackOccurrence ??= rec.nextOccurrenceFrom(
      templateDateTime: e.dateTime,
      from: DateTime(now.year, now.month, now.day),
      exceptions: [...e.recurrenceExceptions, ...e.recurrenceCompletions],
    );
  }

  /// Shared delete confirmation – the same modal for events, series and occurrences.
  Future<bool> _confirmDeletion() async {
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
    return confirmed == true;
  }

  /// Date + time pickers for when the event was actually done. Null when
  /// cancelled or when the picked moment is in the future.
  Future<DateTime?> _pickDoneAt(DateTime initial) async {
    final l10n = AppLocalizations.of(context);
    final now = DateTime.now();
    final start = initial.isAfter(now) ? now : initial;
    final date = await showDatePicker(
      context: context,
      initialDate: start,
      firstDate: DateTime(2000),
      lastDate: now,
    );
    if (date == null || !mounted) return null;
    // The same wheel as the event form (was the Material clock dialog).
    final time =
        await showWheelTimePicker(context, TimeOfDay.fromDateTime(start));
    if (time == null || !mounted) return null;
    final picked =
        DateTime(date.year, date.month, date.day, time.hour, time.minute);
    if (picked.isAfter(now)) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(l10n.eventDoneAtFuture),
        behavior: SnackBarBehavior.floating,
      ));
      return null;
    }
    return picked;
  }

  /// Corrects the completion time of a done event.
  Future<void> _changeDoneAt(PetEvent e) async {
    final picked = await _pickDoneAt(e.doneAt ?? e.dateTime);
    if (picked == null || !mounted) return;
    await _runSave(() => ref.read(eventRepositoryProvider).setDoneAt(e, picked));
  }

  /// Marks a pending event done at a picked past moment (done earlier and
  /// only recorded now).
  Future<void> _markDoneEarlier(PetEvent e) async {
    final picked = await _pickDoneAt(e.dateTime);
    if (picked == null || !mounted) return;
    await _toggleDone(e, doneAt: picked);
  }

  /// Runs a write, reporting a failure.
  Future<void> _runSave(Future<void> Function() save) async {
    final l10n = AppLocalizations.of(context);
    try {
      await saveWithTimeout(save());
    } catch (err, st) {
      reportError(err, st, 'event done-time save failed');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(errorMessage(l10n, err)),
          behavior: SnackBarBehavior.floating,
        ));
      }
    }
  }

  /// Runs a delete and leaves the screen. Offline Firestore applies the delete
  /// locally but never confirms it, so awaiting it directly kept the spinner
  /// (and the screen) stuck – wait at most [saveWithTimeout]'s timeout.
  Future<void> _runDelete(Future<void> Function() delete) async {
    if (!mounted) return;
    final l10n = AppLocalizations.of(context);
    setState(() => _deleting = true);
    try {
      await saveWithTimeout(delete());
      if (mounted) context.pop();
    } catch (e, st) {
      reportError(e, st, 'event delete failed');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(errorMessage(l10n, e)),
          behavior: SnackBarBehavior.floating,
        ));
      }
    } finally {
      if (mounted) setState(() => _deleting = false);
    }
  }

  /// Marks the event done / not done and leaves the screen. Completing an
  /// after-done series runs a transaction, which needs the server – offline
  /// it fails (it used to be fire-and-forget, so the failure crashed the app
  /// and the user never learned the event wasn't marked). Same handling as
  /// the list checkbox.
  ///
  /// [doneAt] – when it was actually done (an archival completion); now by
  /// default.
  Future<void> _toggleDone(PetEvent e, {DateTime? doneAt}) async {
    final l10n = AppLocalizations.of(context);
    final repo = ref.read(eventRepositoryProvider);
    setState(() => _togglingDone = true);
    try {
      await saveWithTimeout(e.isDone
          ? repo.markAsUndone(e)
          : repo.markAsDone(e, doneAt: doneAt));
      if (mounted) context.pop();
    } catch (err, st) {
      reportError(err, st, 'toggle done failed');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(errorMessage(l10n, err)),
          behavior: SnackBarBehavior.floating,
        ));
      }
    } finally {
      if (mounted) setState(() => _togglingDone = false);
    }
  }

  /// Delete options for one occurrence of a series.
  Future<void> _showOccurrenceDeleteOptions(PetEvent e) async {
    final l10n = AppLocalizations.of(context);
    final repo = ref.read(eventRepositoryProvider);
    await showModalBottomSheet<void>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.delete_outline),
              title: Text(l10n.eventDeleteOccurrence),
              onTap: () async {
                Navigator.pop(ctx);
                if (!await _confirmDeletion()) return;
                await _runDelete(() => repo.deleteOccurrence(e));
              },
            ),
            ListTile(
              leading: const Icon(Icons.remove_circle_outline),
              title: Text(l10n.eventDeleteFromHere),
              onTap: () async {
                Navigator.pop(ctx);
                if (!await _confirmDeletion()) return;
                await _runDelete(
                    () => repo.deleteSeriesFromDate(e.templateId!, e.dateTime));
              },
            ),
            ListTile(
              leading: const Icon(Icons.delete_forever_outlined),
              title: Text(l10n.eventDeleteSeries),
              onTap: () async {
                Navigator.pop(ctx);
                if (!await _confirmDeletion()) return;
                await _runDelete(() => repo.deleteSeries(e.templateId!));
              },
            ),
          ],
        ),
      ),
    );
  }

  /// Edits the event – for a series occurrence, the whole series (template).
  Future<void> _edit(PetEvent e) async {
    if (!e.isVirtual) {
      return _openForm(AppRoutes.eventEdit.replaceFirst(':eventId', e.id), e);
    }
    // Pass the loaded template as extra so the form has the data. Without it
    // the form opened in "add" mode and saving created a new event, so wait
    // for it (and give up if the series is gone, e.g. a co-owner deleted it).
    final l10n = AppLocalizations.of(context);
    PetEvent? template;
    try {
      template = ref.read(eventByIdProvider(e.templateId!)).valueOrNull ??
          await ref
              .read(eventByIdProvider(e.templateId!).future)
              .timeout(const Duration(seconds: 10));
    } catch (err, st) {
      reportError(err, st, 'loading series template failed');
    }
    if (!mounted) return;
    if (template == null) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(l10n.commonError),
        behavior: SnackBarBehavior.floating,
      ));
      return;
    }
    // The occurrence goes along, so the form's delete can offer "this
    // occurrence" and "from here" too.
    final at = Uri.encodeQueryComponent(e.dateTime.toIso8601String());
    return _openForm(
      '${AppRoutes.eventEdit.replaceFirst(':eventId', e.templateId!)}?at=$at',
      template,
    );
  }

  /// Opens the edit form. Deleted there → this screen would show what is
  /// gone, so it closes too.
  Future<void> _openForm(String location, PetEvent event) async {
    final deleted = await context.push<bool>(location, extra: event);
    if (deleted == true && mounted) context.pop();
  }

  Future<void> _delete(PetEvent e) async {
    if (e.isVirtual) return _showOccurrenceDeleteOptions(e);
    if (e.isTemplate) {
      if (!await _confirmDeletion()) return;
      final repo = ref.read(eventRepositoryProvider);
      return _runDelete(() => repo.deleteSeries(e.id));
    }
    if (!await _confirmDeletion()) return;
    final repo = ref.read(eventRepositoryProvider);
    return _runDelete(() => repo.deleteEvent(e));
  }

  @override
  Widget build(BuildContext context) {
    // eventByIdProvider always points to the Firestore document by widget.eventId.
    // For virtual occurrences widget.eventId = templateId → loadedEvent is the template.
    final loadedEvent = ref.watch(eventByIdProvider(widget.eventId)).valueOrNull;

    // A series template opened without an occurrence (a reminder tap) stands
    // for one occurrence: marking the template itself done never reached the
    // calendar, which reads `recurrenceCompletions`.
    final occurrence = widget.event?.isVirtual == true
        ? widget.event!.dateTime
        : widget.event == null && loadedEvent != null
            ? _templateOccurrence(loadedEvent)
            : null;

    final PetEvent? resolved;
    if (occurrence != null && loadedEvent != null) {
      // Virtual occurrence: the template's current data at the occurrence's
      // date. Series changes (e.g. removing recurrence) and the done state /
      // done time of this occurrence show up immediately.
      final rec = loadedEvent.recurrence;
      // Day-based series take the time of day from the template, so an
      // edited time shows at once (the passed occurrence still has the old
      // one). Hourly keys carry their own time and stay as they are.
      final date = rec != null
          ? RecurrenceConfig.dateTimeFromKey(
                  rec.occurrenceKey(occurrence), loadedEvent.dateTime) ??
              occurrence
          : occurrence;
      final isDone = rec != null
          ? rec.keyListContains(loadedEvent.recurrenceCompletions, date)
          : widget.event?.isDone ?? false;
      resolved = loadedEvent.copyWith(
        dateTime: date,
        isDone: isDone,
        doneAt: isDone && rec != null
            ? rec.doneAtFor(loadedEvent.recurrenceDoneAt, date)
            : null,
        templateId: widget.event?.templateId ?? loadedEvent.id,
        isTemplate: false,
      );
    } else if (widget.event?.isVirtual == true) {
      resolved = widget.event;
    } else {
      resolved = loadedEvent ?? widget.event;
    }

    if (resolved == null) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    // Separate non-nullable variable – Dart doesn't narrow types in closures for variables
    // assigned across multiple if/else branches.
    final e = resolved;

    // The clinic's address and phone from the admin clinic database
    // (suggestions show names only).
    final clinicName = e.clinic;
    final clinic = clinicName == null || e.type != EventType.vet
        ? null
        : (ref.watch(vetClinicsProvider).valueOrNull ?? const <VetClinic>[])
            .where((p) =>
                normalizeProductName(p.name) ==
                normalizeProductName(clinicName))
            .firstOrNull;
    final hasContact = clinic != null &&
        (clinic.address != null || (clinic.phone?.isNotEmpty ?? false));

    final l10n = AppLocalizations.of(context);
    final pet = e.petId != null
        ? ref.watch(eventPetProvider(e.petId!)).valueOrNull
        : null;

    return Scaffold(
      appBar: GradientAppBar(
        title: Text(e.title),
        // Same two actions for every event (a series used to get a "⋮" menu
        // instead): edit, and delete – which for a series occurrence asks
        // what to delete.
        actions: [
          IconButton(
            icon: const Icon(Icons.edit_outlined),
            tooltip: l10n.commonEdit,
            onPressed: () => _edit(e),
          ),
          IconButton(
            tooltip: l10n.commonDelete,
            icon: _deleting
                ? const SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                  )
                : const Icon(Icons.delete_outlined),
            onPressed: _deleting ? null : () => _delete(e),
          ),
        ],
      ),
      body: SafeArea(
        top: false,
        child: ListView(
          padding: const EdgeInsets.symmetric(
              horizontal: AppTheme.screenGutter, vertical: 16),
          children: [
            // Pet avatar at the top
            if (pet != null) ...[
              Center(
                child: Column(
                  children: [
                    PetAvatar(pet: pet, radius: 44),
                    const SizedBox(height: 8),
                    Text(
                      pet.name,
                      style: Theme.of(context).textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w600,
                          ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
            ],

            // Title + details – single card
            Card(
              elevation: 3,
              shadowColor: Colors.black.withValues(alpha: 0.12),
              child: Column(
                children: [
                  // Title
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: Text(
                        e.title,
                        style: Theme.of(context).textTheme.titleMedium?.copyWith(
                              fontWeight: FontWeight.bold,
                            ),
                      ),
                    ),
                  ),

                  Divider(
                    height: 1,
                    indent: 16,
                    endIndent: 16,
                    color: Theme.of(context).colorScheme.outlineVariant.withValues(alpha: 0.45),
                  ),

                  // Details
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: Column(
                      children: [
                        // Event type – first item
                        _DetailRow(
                          icon: Icon(e.type.icon, size: 18, color: e.type.color),
                          child: Text(
                            e.type.label(l10n),
                            style: Theme.of(context).textTheme.bodyMedium,
                          ),
                        ),

                        // Date and time
                        _DetailRow(
                          icon: Icon(Icons.calendar_today_outlined, size: 18, color: Theme.of(context).colorScheme.secondary),
                          child: Text(
                            '${AppDateUtils.formatDate(e.dateTime)}'
                            '  ·  ${AppDateUtils.formatTime(e.dateTime)}',
                            style: Theme.of(context).textTheme.bodyMedium,
                          ),
                        ),

                        // Product
                        if (e.product != null && e.product!.isNotEmpty)
                          _DetailRow(
                            icon: Icon(Icons.medical_services_outlined, size: 18, color: Theme.of(context).colorScheme.secondary),
                            child: Text(e.product!,
                                style: Theme.of(context).textTheme.bodyMedium),
                          ),

                        // Disease
                        if (e.disease != null && e.disease!.isNotEmpty)
                          _DetailRow(
                            icon: Icon(Icons.sick_outlined, size: 18, color: Theme.of(context).colorScheme.secondary),
                            child: Text(e.disease!,
                                style: Theme.of(context).textTheme.bodyMedium),
                          ),

                        // Vet visit details – labelled, they are free text;
                        // the clinic's name speaks for itself.
                        for (final (icon, label, value, isClinic) in <(IconData, String?, String?, bool)>[
                          (Icons.location_on_outlined, null, clinicName, true),
                          // One visit's outcome – not on a fixed series, whose
                          // single document stands for all its visits.
                          if (!e.isTemplate && !e.isVirtual) ...[
                            (Icons.help_outline, l10n.eventFieldVisitReason, e.visitReason, false),
                            (Icons.assignment_outlined, l10n.eventFieldRecommendations, e.recommendations, false),
                            (Icons.medication_outlined, l10n.eventFieldMedicationsGiven, e.medicationsGiven, false),
                            (Icons.healing_outlined, l10n.eventFieldProceduresPerformed, e.proceduresPerformed, false),
                          ],
                        ])
                          // vet only, like the form – a value left by an
                          // older version after a type change can't be edited
                          if (e.type == EventType.vet &&
                              value != null &&
                              value.isNotEmpty)
                            _DetailRow(
                              icon: Icon(icon, size: 18, color: Theme.of(context).colorScheme.secondary),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  if (label != null) ...[
                                    Text(
                                      label,
                                      style: Theme.of(context).textTheme.labelMedium?.copyWith(
                                            color: Theme.of(context).colorScheme.onSurfaceVariant,
                                          ),
                                    ),
                                    const SizedBox(height: 2),
                                  ],
                                  Text(value, style: Theme.of(context).textTheme.bodyMedium),
                                  // The clinic's address and phone (clinic
                                  // database): directions, call.
                                  if (isClinic && hasContact)
                                    _ClinicContactInfo(clinic: clinic),
                                ],
                              ),
                            ),

                        // Notes
                        if (e.notes != null && e.notes!.isNotEmpty)
                          _DetailRow(
                            icon: Icon(Icons.notes_outlined, size: 18, color: Theme.of(context).colorScheme.secondary),
                            child: Text(e.notes!,
                                style: Theme.of(context).textTheme.bodyMedium),
                          ),

                        // Completion date – tap to correct it (ticked in
                        // the evening for a dose given at noon).
                        if (e.isDone)
                          InkWell(
                            onTap: () => _changeDoneAt(e),
                            child: _DetailRow(
                              icon: Icon(Icons.check_circle_outline, size: 18, color: Theme.of(context).colorScheme.secondary),
                              child: Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      e.doneAt != null
                                          ? '${AppDateUtils.formatDate(e.doneAt!)}'
                                              '  ·  ${AppDateUtils.formatTime(e.doneAt!)}'
                                          : l10n.eventChangeDoneTime,
                                      style: Theme.of(context).textTheme.bodyMedium,
                                    ),
                                  ),
                                  Icon(Icons.edit_outlined,
                                      size: 18,
                                      semanticLabel: l10n.eventChangeDoneTime,
                                      color: Theme.of(context).colorScheme.onSurfaceVariant),
                                ],
                              ),
                            ),
                          ),

                        // Recurrence
                        if (e.recurrence != null)
                          _DetailRow(
                            icon: Icon(Icons.repeat, size: 18, color: Theme.of(context).colorScheme.secondary),
                            child: Text(
                              e.recurrence!.describe(l10n),
                              style: Theme.of(context).textTheme.bodyMedium,
                            ),
                          ),

                        // Assignee (shared pets only)
                        if (pet != null && pet.ownerIds.length > 1)
                          _DetailRow(
                            icon: Icon(Icons.person_outline, size: 18, color: Theme.of(context).colorScheme.secondary),
                            child: Text(
                              l10n.eventAssignedTo(assigneeLabel(
                                l10n,
                                pet,
                                e.assigneeId,
                                ref.watch(petOwnerEmailsProvider(pet.id)).valueOrNull ??
                                    const {},
                                ref.watch(authUserProvider).valueOrNull?.uid,
                              )),
                              style: Theme.of(context).textTheme.bodyMedium,
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),

            // Done / undone button
            if (e.isDone)
              OutlinedButton.icon(
                onPressed: _togglingDone ? null : () => _toggleDone(e),
                icon: const Icon(Icons.undo, size: 18),
                label: Text(l10n.eventMarkUndone),
                // Same secondary pill as the other outlined buttons (shape
                // from the theme).
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size(double.infinity, 52),
                  side: BorderSide(color: AppColors.of(context).outlineSoft),
                  textStyle: Theme.of(context)
                      .textTheme
                      .titleSmall
                      ?.copyWith(fontWeight: FontWeight.w700),
                ),
              )
            else
              GradientButton(
                onPressed: _togglingDone ? null : () => _toggleDone(e),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    const Icon(Icons.check_circle_outline),
                    const SizedBox(width: 8),
                    Text(l10n.eventIsDone),
                  ],
                ),
              ),
            if (!e.isDone) ...[
              const SizedBox(height: 8),
              TextButton.icon(
                onPressed:
                    _togglingDone ? null : () => _markDoneEarlier(e),
                icon: const Icon(Icons.history, size: 18),
                label: Text(l10n.eventMarkDoneEarlier),
                style: TextButton.styleFrom(
                  minimumSize: const Size(double.infinity, 44),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Google Maps directions to [address] (the Maps app if installed, else the
/// browser) – the URL form needs no API key.
Uri directionsUri(String address) => Uri.https('www.google.com', '/maps/dir/', {
      'api': '1',
      'destination': address,
    });

/// The clinic's address and phone from the clinic database, as plain text
/// like the other details, with small pill buttons: route in Google Maps,
/// call.
class _ClinicContactInfo extends StatelessWidget {
  const _ClinicContactInfo({required this.clinic});

  final VetClinic clinic;

  Future<void> _launch(BuildContext context, Uri uri, String reason) async {
    final l10n = AppLocalizations.of(context);
    final messenger = ScaffoldMessenger.of(context);
    var opened = false;
    try {
      opened = await launchUrl(uri, mode: LaunchMode.externalApplication);
    } catch (e, st) {
      reportError(e, st, reason);
    }
    if (!opened) {
      messenger.showSnackBar(SnackBar(
        content: Text(l10n.commonError),
        behavior: SnackBarBehavior.floating,
      ));
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final l10n = AppLocalizations.of(context);
    final address = clinic.address;
    final phone = clinic.phone;
    final secondary = theme.textTheme.bodyMedium?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    final buttonStyle = OutlinedButton.styleFrom(
      visualDensity: VisualDensity.compact,
      padding: const EdgeInsets.symmetric(horizontal: 14),
      side: BorderSide(color: AppColors.of(context).outlineSoft),
      textStyle:
          theme.textTheme.labelLarge?.copyWith(fontWeight: FontWeight.w700),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: 2),
        if (address != null) Text(address, style: secondary),
        if (phone != null && phone.isNotEmpty) Text(phone, style: secondary),
        const SizedBox(height: 10),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            if (address != null)
              OutlinedButton.icon(
                onPressed: () => _launch(context, directionsUri(address),
                    'opening clinic directions failed'),
                icon: const Icon(Icons.directions_outlined, size: 18),
                label: Text(l10n.eventClinicDirections),
                style: buttonStyle,
              ),
            if (phone != null && phone.isNotEmpty)
              OutlinedButton.icon(
                onPressed: () => _launch(
                    context, phoneUri(phone), 'calling the clinic failed'),
                icon: const Icon(Icons.phone_outlined, size: 18),
                label: Text(l10n.eventClinicCall),
                style: buttonStyle,
              ),
          ],
        ),
      ],
    );
  }
}

class _DetailRow extends StatelessWidget {
  const _DetailRow({required this.icon, required this.child});

  final Widget icon;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          icon,
          const SizedBox(width: 12),
          Expanded(child: child),
        ],
      ),
    );
  }
}
