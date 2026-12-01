import 'event_model.dart';
import 'event_type.dart';
import 'recurrence_config.dart';

abstract class IEventRepository {
  /// Window of recent visible events (own + co-owners') – feeds the
  /// home screen; time-limited so as not to load the entire history.
  Stream<List<PetEvent>> watchRecentVisible({Duration window});

  /// Series templates visible to the user (a separate, full query).
  Stream<List<PetEvent>> watchTemplates();

  /// Regular events for a given month (calendar, any month).
  Stream<List<PetEvent>> watchEventsForMonth(int year, int month);

  /// All events of a single pet (full history, detail screen).
  Stream<List<PetEvent>> watchEventsForPet(String petId);

  Stream<PetEvent?> watchEvent(String id);

  /// Vet clinics the user has saved visits with (profile `vetClinics`).
  Stream<List<String>> watchVetClinics();

  Future<PetEvent> addEvent({
    String? petId,
    required String title,
    required EventType type,
    required DateTime dateTime,
    String? notes,
    int? reminderMinutes,
    RecurrenceConfig? recurrence,
    String? product,
    String? disease,
    /// Vet clinic – also remembered for later visits ([watchVetClinics]).
    String? clinic,
    String? visitReason,
    String? recommendations,
    String? medicationsGiven,
    String? proceduresPerformed,
    /// Co-owner responsible for the event (only they get the reminder);
    /// null = everyone.
    String? assigneeId,
    /// Added already done (e.g. a visit recorded afterwards) at [doneAt]
    /// (default: [dateTime]). For a fixed series its first occurrence is
    /// done; an afterDone series gets its next occurrence right away.
    bool isDone = false,
    DateTime? doneAt,
  });

  /// [original] – the event as the form loaded it; only fields changed
  /// since then are written (concurrent edits by co-owners survive).
  Future<void> updateEvent(PetEvent event, {PetEvent? original});
  /// [doneAt] – when it was actually done (default: now).
  Future<void> markAsDone(PetEvent event, {DateTime? doneAt});

  /// Changes when a done event was actually done.
  Future<void> setDoneAt(PetEvent event, DateTime doneAt);
  Future<void> markAsUndone(PetEvent event);
  Future<void> deleteOccurrence(PetEvent virtualEvent);
  Future<void> deleteSeries(String templateId);
  Future<void> deleteSeriesFromDate(String templateId, DateTime fromDate);
  Future<void> deleteEvent(PetEvent event);
}
