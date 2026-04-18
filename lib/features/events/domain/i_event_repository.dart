import 'event_model.dart';
import 'event_type.dart';
import 'recurrence_config.dart';

abstract class IEventRepository {
  Stream<List<PetEvent>> watchTemplates();
  Stream<List<PetEvent>> watchEventsForPet(String petId);
  Stream<List<PetEvent>> watchUpcomingEvents();
  Stream<List<PetEvent>> watchEventsForMonth(int year, int month);
  Stream<List<PetEvent>> watchEventsForDay(DateTime day);
  Stream<List<PetEvent>> watchRecentEvents({int limit});
  Stream<PetEvent?> watchEvent(String id);
  Stream<List<PetEvent>> watchAllUserEvents();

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
  });

  Future<void> updateEvent(PetEvent event);
  Future<void> markAsDone(PetEvent event);
  Future<void> markAsUndone(PetEvent event);
  Future<void> deleteOccurrence(PetEvent virtualEvent);
  Future<void> deleteSeries(String templateId);
  Future<void> deleteSeriesFromDate(String templateId, DateTime fromDate);
  Future<void> deleteEvent(PetEvent event);
}
