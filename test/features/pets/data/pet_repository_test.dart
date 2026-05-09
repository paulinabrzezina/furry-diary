import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:firebase_auth_mocks/firebase_auth_mocks.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:furry_diary/core/constants/app_constants.dart';
import 'package:furry_diary/features/pets/data/pet_repository.dart';
import 'package:furry_diary/features/pets/domain/pet_model.dart';
import 'package:furry_diary/features/pets/domain/pet_sex.dart';
import 'package:furry_diary/features/pets/domain/pet_species.dart';

void main() {
  late FakeFirebaseFirestore firestore;
  late MockFirebaseAuth auth;
  late PetRepository repo;

  const uid = 'user-1';

  setUp(() {
    firestore = FakeFirebaseFirestore();
    auth = MockFirebaseAuth(
      signedIn: true,
      mockUser: MockUser(uid: uid, email: 'owner@test.com'),
    );
    repo = PetRepository(firestore: firestore, auth: auth);
  });

  // ── helpers ────────────────────────────────────────────────────────────────

  Future<void> seedPet(Pet pet) async {
    await firestore
        .collection(AppConstants.petsCollection)
        .doc(pet.id)
        .set(pet.toFirestore());
  }

  Future<Pet> readPet(String id) async {
    final doc = await firestore
        .collection(AppConstants.petsCollection)
        .doc(id)
        .get();
    return Pet.fromFirestore(doc);
  }

  Pet basePet({
    String id = 'pet-1',
    String name = 'Whiskers',
    PetSpecies species = PetSpecies.cat,
    List<String>? ownerIds,
  }) =>
      Pet(
        id: id,
        userId: uid,
        ownerIds: ownerIds ?? [uid],
        name: name,
        species: species,
      );

  // ── addPet ─────────────────────────────────────────────────────────────────

  group('addPet', () {
    test('saves required fields to Firestore', () async {
      final pet = await repo.addPet(name: 'Whiskers', species: PetSpecies.cat);
      final saved = await readPet(pet.id);

      expect(saved.name, 'Whiskers');
      expect(saved.species, PetSpecies.cat);
      expect(saved.userId, uid);
      expect(saved.ownerIds, [uid]);
    });

    test('saves all optional fields', () async {
      final birth = DateTime(2020, 6, 15);
      final pet = await repo.addPet(
        name: 'Max',
        species: PetSpecies.dog,
        birthDate: birth,
        sex: PetSex.male,
        breed: 'Labrador',
        color: 'Yellow',
        coatType: 'Short',
        distinguishingMarks: 'Scar on left ear',
        chipNumber: '9876543210',
      );
      final saved = await readPet(pet.id);

      expect(saved.birthDate, birth);
      expect(saved.sex, PetSex.male);
      expect(saved.breed, 'Labrador');
      expect(saved.color, 'Yellow');
      expect(saved.coatType, 'Short');
      expect(saved.distinguishingMarks, 'Scar on left ear');
      expect(saved.chipNumber, '9876543210');
    });
  });

  // ── updatePet ──────────────────────────────────────────────────────────────

  group('updatePet', () {
    late Pet base;

    setUp(() async {
      base = basePet();
      await seedPet(base);
    });

    test('updates name', () async {
      await repo.updatePet(base.copyWith(name: 'Luna'));
      expect((await readPet(base.id)).name, 'Luna');
    });

    test('updates species', () async {
      await repo.updatePet(base.copyWith(species: PetSpecies.rabbit));
      expect((await readPet(base.id)).species, PetSpecies.rabbit);
    });

    test('updates birthDate', () async {
      final date = DateTime(2021, 3, 20);
      await repo.updatePet(base.copyWith(birthDate: date));
      expect((await readPet(base.id)).birthDate, date);
    });

    test('updates sex', () async {
      await repo.updatePet(base.copyWith(sex: PetSex.female));
      expect((await readPet(base.id)).sex, PetSex.female);
    });

    test('updates breed', () async {
      await repo.updatePet(base.copyWith(breed: 'Persian'));
      expect((await readPet(base.id)).breed, 'Persian');
    });

    test('updates color', () async {
      await repo.updatePet(base.copyWith(color: 'Orange'));
      expect((await readPet(base.id)).color, 'Orange');
    });

    test('updates coatType', () async {
      await repo.updatePet(base.copyWith(coatType: 'Long'));
      expect((await readPet(base.id)).coatType, 'Long');
    });

    test('updates distinguishingMarks', () async {
      await repo.updatePet(base.copyWith(distinguishingMarks: 'White paw'));
      expect((await readPet(base.id)).distinguishingMarks, 'White paw');
    });

    test('updates chipNumber', () async {
      await repo.updatePet(base.copyWith(chipNumber: '1112223334'));
      expect((await readPet(base.id)).chipNumber, '1112223334');
    });

    test('throws StateError when pet does not exist', () async {
      final ghost = basePet(id: 'ghost');
      await expectLater(
        repo.updatePet(ghost),
        throwsA(isA<StateError>()),
      );
    });

    test('throws StateError when user is not an owner', () async {
      await seedPet(basePet(id: 'other-pet', ownerIds: ['other-user']));
      final other = Pet(
        id: 'other-pet',
        userId: 'other-user',
        ownerIds: ['other-user'],
        name: 'Stranger',
        species: PetSpecies.cat,
      );
      await expectLater(
        repo.updatePet(other),
        throwsA(isA<StateError>()),
      );
    });
  });

  // ── deletePet ──────────────────────────────────────────────────────────────

  group('deletePet', () {
    test('deletes the pet document', () async {
      await seedPet(basePet());
      await repo.deletePet('pet-1');

      final doc = await firestore
          .collection(AppConstants.petsCollection)
          .doc('pet-1')
          .get();
      expect(doc.exists, isFalse);
    });

    test('cascade deletes events for the pet', () async {
      await seedPet(basePet());
      final eventsCol = firestore
          .collection(AppConstants.usersCollection)
          .doc(uid)
          .collection(AppConstants.eventsCollection);
      await eventsCol.add({'petId': 'pet-1', 'title': 'Vet'});
      await eventsCol.add({'petId': 'pet-1', 'title': 'Checkup'});
      await eventsCol.add({'petId': 'other-pet', 'title': 'Other'});

      await repo.deletePet('pet-1');

      final remaining = await eventsCol
          .where('petId', isEqualTo: 'pet-1')
          .get();
      expect(remaining.docs, isEmpty);

      final unrelated = await eventsCol
          .where('petId', isEqualTo: 'other-pet')
          .get();
      expect(unrelated.docs.length, 1);
    });

    test('cascade deletes weights for the pet', () async {
      await seedPet(basePet());
      final weightsCol = firestore
          .collection(AppConstants.usersCollection)
          .doc(uid)
          .collection(AppConstants.weightsCollection);
      await weightsCol.add({'petId': 'pet-1', 'weight': 4.5});
      await weightsCol.add({'petId': 'pet-1', 'weight': 4.8});

      await repo.deletePet('pet-1');

      final remaining = await weightsCol
          .where('petId', isEqualTo: 'pet-1')
          .get();
      expect(remaining.docs, isEmpty);
    });

    test('throws StateError when user is not owner', () async {
      await seedPet(basePet(ownerIds: ['other-user']));
      await expectLater(
        repo.deletePet('pet-1'),
        throwsA(isA<StateError>()),
      );
    });
  });

  // ── leavePet ───────────────────────────────────────────────────────────────

  group('leavePet', () {
    test('removes current user from ownerIds', () async {
      await seedPet(basePet(ownerIds: [uid, 'co-owner']));
      await repo.leavePet('pet-1');

      final saved = await readPet('pet-1');
      expect(saved.ownerIds, isNot(contains(uid)));
      expect(saved.ownerIds, contains('co-owner'));
    });
  });

  // ── sharePet ───────────────────────────────────────────────────────────────

  group('sharePet', () {
    const targetUid = 'user-target';
    const targetEmail = 'target@test.com';

    setUp(() async {
      await firestore
          .collection(AppConstants.usersCollection)
          .doc(targetUid)
          .set({'email': targetEmail, 'role': 'user'});
    });

    test('adds target user to ownerIds', () async {
      await seedPet(basePet(name: 'Fluffy'));
      await repo.sharePet('pet-1', targetEmail);

      final saved = await readPet('pet-1');
      expect(saved.ownerIds, containsAll([uid, targetUid]));
    });

    test('creates a petShared notification for the target user', () async {
      await seedPet(basePet(name: 'Fluffy'));
      await repo.sharePet('pet-1', targetEmail);

      final notifs = await firestore
          .collection(AppConstants.usersCollection)
          .doc(targetUid)
          .collection(AppConstants.notificationsCollection)
          .get();
      expect(notifs.docs.length, 1);
      expect(notifs.docs.first.data()['type'], 'petShared');
      expect(notifs.docs.first.data()['petId'], 'pet-1');
    });

    test('does nothing silently when email is not registered', () async {
      await seedPet(basePet());
      await expectLater(
        repo.sharePet('pet-1', 'nobody@test.com'),
        completes,
      );
      final saved = await readPet('pet-1');
      expect(saved.ownerIds, [uid]);
    });

    test('does nothing when target user is already an owner', () async {
      await seedPet(basePet(ownerIds: [uid, targetUid]));
      await repo.sharePet('pet-1', targetEmail);

      final notifs = await firestore
          .collection(AppConstants.usersCollection)
          .doc(targetUid)
          .collection(AppConstants.notificationsCollection)
          .get();
      expect(notifs.docs, isEmpty);
    });
  });
}
