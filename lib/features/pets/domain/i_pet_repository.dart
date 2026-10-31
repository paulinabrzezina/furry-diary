import 'pet_model.dart';
import 'pet_sex.dart';
import 'pet_species.dart';

abstract class IPetRepository {
  Stream<List<Pet>> watchPets();
  Stream<Pet?> watchPet(String petId);
  Stream<List<Pet>> watchPendingInvites();

  /// Owner uid → e-mail of a shared pet ("" if unknown), kept by the server;
  /// empty until it is known. Readable by the pet's owners only.
  Stream<Map<String, String>> watchOwnerEmails(String petId);

  /// Asks the server to re-read the owners' e-mails (see [watchOwnerEmails]).
  Future<void> refreshOwnerEmails(String petId);

  Future<Pet> addPet({
    String? id,
    required String name,
    required PetSpecies species,
    String? photoUrl,
    DateTime? birthDate,
    PetSex? sex,
    String? breed,
    String? color,
    String? coatType,
    String? distinguishingMarks,
    String? chipNumber,
    String? registryLink,
    Map<String, dynamic> extraFields,
  });

  /// With [original] (the pet as the form showed it) only the fields changed
  /// in the form are written – a co-owner's concurrent edit of the others
  /// survives.
  Future<void> updatePet(Pet pet, {Pet? original});
  Future<void> deletePet(String petId);
  Future<void> leavePet(String petId);
  Future<void> sharePet(String petId, String email);
  Future<void> acceptInvite(String petId);
  Future<void> declineInvite(String petId);
  Future<void> cancelInvites(String petId);
}
