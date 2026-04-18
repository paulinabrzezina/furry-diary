import 'pet_model.dart';
import 'pet_sex.dart';
import 'pet_species.dart';

abstract class IPetRepository {
  Stream<List<Pet>> watchPets();
  Stream<Pet?> watchPet(String petId);

  Future<Pet> addPet({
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
    Map<String, dynamic> extraFields,
  });

  Future<void> updatePet(Pet pet);
  Future<void> deletePet(String petId);
  Future<void> leavePet(String petId);
  Future<void> sharePet(String petId, String email);
  Future<void> markNotificationRead(String docId);
}
