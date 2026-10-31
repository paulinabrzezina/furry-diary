import '../../pets/domain/pet_model.dart';
import 'event_model.dart';

/// [assigneeId] as it counts for an event of a pet owned by [ownerIds]: kept
/// only for a pet with several owners that include them, otherwise null
/// (everyone). The one assignment rule – the form, the event screen, the
/// repository, the reminders and the calendar sync all go through it (the
/// server's `keepsAssignee` mirrors it).
String? effectiveAssigneeAmong(List<String> ownerIds, String? assigneeId) =>
    ownerIds.length > 1 && ownerIds.contains(assigneeId) ? assigneeId : null;

/// [effectiveAssigneeAmong] for an event of [pet]. The event form shows and
/// saves this value – an assignment it can't show (a single-owner pet, an
/// assignee who left) must not survive a save.
String? effectiveAssignee(Pet pet, String? assigneeId) =>
    effectiveAssigneeAmong(pet.ownerIds, assigneeId);

/// Filter for the events [uid] is responsible for: assigned to everyone or
/// to [uid], judged by the current owners of [pets] ([effectiveAssignee]).
/// An event of a pet missing from [pets] goes by its stored assignee.
/// Shared by the reminders and the calendar sync so both follow the same
/// rule.
bool Function(PetEvent) assignedTo(String uid, Iterable<Pet> pets) {
  final owners = {for (final p in pets) p.id: p.ownerIds};
  return (e) {
    final petOwners = owners[e.petId];
    final assignee = petOwners == null
        ? e.assigneeId
        : effectiveAssigneeAmong(petOwners, e.assigneeId);
    return assignee == null || assignee == uid;
  };
}
