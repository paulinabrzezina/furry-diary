import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:uuid/uuid.dart';

import '../../../core/constants/app_constants.dart';
import '../domain/pet_model.dart';
import '../domain/pet_sex.dart';
import '../domain/pet_species.dart';

part 'pet_repository.g.dart';

@riverpod
// ignore: deprecated_member_use_from_same_package
PetRepository petRepository(PetRepositoryRef ref) => PetRepository();

/// Globalny stream zwierząt — keepAlive, preładowany podczas splash screena.
final petsStreamProvider = StreamProvider<List<Pet>>((ref) {
  ref.keepAlive();
  final user = FirebaseAuth.instance.currentUser;
  if (user == null) return const Stream.empty();
  return ref.read(petRepositoryProvider).watchPets();
});

class PetRepository {
  final _firestore = FirebaseFirestore.instance;
  final _auth = FirebaseAuth.instance;
  final _uuid = const Uuid();

  String get _userId {
    final uid = _auth.currentUser?.uid;
    if (uid == null) throw StateError('User not authenticated');
    return uid;
  }

  CollectionReference<Map<String, dynamic>> get _collection =>
      _firestore.collection(AppConstants.usersCollection)
          .doc(_userId)
          .collection(AppConstants.petsCollection);

  Stream<List<Pet>> watchPets() => _collection
      .snapshots()
      .map((snap) {
        final pets = snap.docs.map(Pet.fromFirestore).toList();
        pets.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
        return pets;
      });

  Stream<Pet?> watchPet(String petId) => _collection
      .doc(petId)
      .snapshots()
      .map((doc) => doc.exists ? Pet.fromFirestore(doc) : null);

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
    Map<String, dynamic> extraFields = const {},
  }) async {
    final id = _uuid.v4();
    final pet = Pet(
      id: id,
      userId: _userId,
      name: name,
      species: species,
      photoUrl: photoUrl,
      birthDate: birthDate,
      sex: sex,
      breed: breed,
      color: color,
      coatType: coatType,
      distinguishingMarks: distinguishingMarks,
      chipNumber: chipNumber,
      extraFields: extraFields,
    );
    await _collection.doc(id).set(pet.toFirestore());
    return pet;
  }

  Future<void> updatePet(Pet pet) async {
    await _collection.doc(pet.id).update(pet.toFirestore());
  }

  Future<void> deletePet(String petId) async {
    final userDoc = _firestore
        .collection(AppConstants.usersCollection)
        .doc(_userId);

    final events = await userDoc
        .collection(AppConstants.eventsCollection)
        .where('petId', isEqualTo: petId)
        .get();

    final weights = await userDoc
        .collection(AppConstants.weightsCollection)
        .where('petId', isEqualTo: petId)
        .get();

    final batch = _firestore.batch();
    for (final doc in events.docs) {
      batch.delete(doc.reference);
    }
    for (final doc in weights.docs) {
      batch.delete(doc.reference);
    }
    batch.delete(_collection.doc(petId));
    await batch.commit();
  }
}
