import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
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

/// Globalny stream zwierząt.
/// Nasłuchuje zmian auth — resetuje się przy każdej zmianie użytkownika.
final petsStreamProvider = StreamProvider<List<Pet>>((ref) {
  // Reaguj na zmiany stanu auth — provider się przebuduje gdy user się zaloguje
  final authState = ref.watch(authUserProvider);
  final user = authState.valueOrNull;
  if (user == null) return const Stream.empty();
  return ref.read(petRepositoryProvider).watchPets();
});

/// Wspólny provider stanu auth — używany przez petsStreamProvider i upcomingEventsProvider.
final authUserProvider = StreamProvider<User?>((ref) =>
    FirebaseAuth.instance.authStateChanges());

/// Stream nieprzeczytanych powiadomień bieżącego użytkownika.
final pendingNotificationsProvider =
    StreamProvider<List<Map<String, dynamic>>>((ref) {
  ref.keepAlive();
  final uid = FirebaseAuth.instance.currentUser?.uid;
  if (uid == null) return const Stream.empty();
  return FirebaseFirestore.instance
      .collection(AppConstants.usersCollection)
      .doc(uid)
      .collection(AppConstants.notificationsCollection)
      .where('read', isEqualTo: false)
      .orderBy('createdAt', descending: true)
      .snapshots()
      .map((snap) => snap.docs
          .map((d) => <String, dynamic>{...d.data(), '_docId': d.id})
          .toList());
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

  /// Top-level kolekcja zwierząt (dostępna dla współwłaścicieli).
  CollectionReference<Map<String, dynamic>> get _collection =>
      _firestore.collection(AppConstants.petsCollection);

  CollectionReference<Map<String, dynamic>> get _userEvents =>
      _firestore
          .collection(AppConstants.usersCollection)
          .doc(_userId)
          .collection(AppConstants.eventsCollection);

  CollectionReference<Map<String, dynamic>> get _userWeights =>
      _firestore
          .collection(AppConstants.usersCollection)
          .doc(_userId)
          .collection(AppConstants.weightsCollection);

  Stream<List<Pet>> watchPets() => _collection
      .where('ownerIds', arrayContains: _userId)
      .snapshots()
      .map((snap) {
        final pets = snap.docs.map(Pet.fromFirestore).toList();
        pets.sort(
            (a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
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
      ownerIds: [_userId],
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
    final events = await _userEvents.where('petId', isEqualTo: petId).get();
    final weights = await _userWeights.where('petId', isEqualTo: petId).get();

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

  /// Usuwa bieżącego użytkownika z listy właścicieli (nie kasuje zwierzaka).
  Future<void> leavePet(String petId) async {
    await _collection.doc(petId).update({
      'ownerIds': FieldValue.arrayRemove([_userId]),
    });
  }

  /// Udostępnia zwierzaka użytkownikowi o podanym emailu.
  ///
  /// Zwraca `true` jeśli użytkownik został znaleziony i dodany.
  /// Jeśli email nie istnieje w bazie — zwraca `false` (brak efektów).
  Future<bool> sharePet(String petId, String email) async {
    final petDoc = await _collection.doc(petId).get();
    if (!petDoc.exists) return false;

    final petData = petDoc.data()!;
    final petName = petData['name'] as String? ?? '';

    // Szukaj użytkownika po emailu
    final userQuery = await _firestore
        .collection(AppConstants.usersCollection)
        .where('email', isEqualTo: email.trim().toLowerCase())
        .limit(1)
        .get();

    if (userQuery.docs.isEmpty) return false;

    final targetUid = userQuery.docs.first.id;

    // Nie dodawaj samego siebie ponownie
    final ownerIds =
        (petData['ownerIds'] as List<dynamic>?)?.cast<String>() ?? [];
    if (ownerIds.contains(targetUid)) return true;

    // Dodaj współwłaściciela
    await _collection.doc(petId).update({
      'ownerIds': FieldValue.arrayUnion([targetUid]),
    });

    // Zapisz powiadomienie do odebrania przez drugiego użytkownika
    final fromEmail = _auth.currentUser?.email ?? '';
    await _firestore
        .collection(AppConstants.usersCollection)
        .doc(targetUid)
        .collection(AppConstants.notificationsCollection)
        .add({
      'type': 'petShared',
      'petId': petId,
      'petName': petName,
      'fromEmail': fromEmail,
      'read': false,
      'createdAt': FieldValue.serverTimestamp(),
    });

    return true;
  }

  /// Oznacza powiadomienie jako przeczytane.
  Future<void> markNotificationRead(String docId) async {
    await _firestore
        .collection(AppConstants.usersCollection)
        .doc(_userId)
        .collection(AppConstants.notificationsCollection)
        .doc(docId)
        .update({'read': true});
  }
}
