import '../../../l10n/app_localizations.dart';
import '../../pets/domain/pet_model.dart';
import '../domain/assignment.dart';

/// Name of one of a pet's owners in the "assign to" field: "Me" for the
/// current user, otherwise their e-mail ([emails], from the server's
/// `pets/{id}/private/owners`) or a generic "Co-owner" while it isn't known
/// (the server stores "" for an account without an e-mail).
String ownerLabel(AppLocalizations l10n, Map<String, String> emails,
    String ownerId, String? myUid) {
  if (ownerId == myUid) return l10n.eventAssigneeMe;
  final email = emails[ownerId];
  return email == null || email.isEmpty ? l10n.eventAssigneeCoOwner : email;
}

/// Who an event of [pet] is assigned to, as the UI names it: an assignee who
/// is no longer an owner (or none) means everyone – the same rule the form
/// and the reminders follow ([effectiveAssignee]).
String assigneeLabel(AppLocalizations l10n, Pet pet, String? assigneeId,
    Map<String, String> emails, String? myUid) {
  final assignee = effectiveAssignee(pet, assigneeId);
  return assignee == null
      ? l10n.eventAssigneeEveryone
      : ownerLabel(l10n, emails, assignee, myUid);
}

/// Owners of [pet] in the order the picker lists them: the current user
/// first, then the rest as stored.
List<String> ownersMeFirst(Pet pet, String? myUid) => [
      if (pet.ownerIds.contains(myUid)) myUid!,
      ...pet.ownerIds.where((id) => id != myUid),
    ];
