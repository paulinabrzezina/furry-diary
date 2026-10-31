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

    test("with the original, a co-owner's concurrent edit survives", () async {
      // The form shows `base`; meanwhile a co-owner sets the breed.
      await firestore
          .collection(AppConstants.petsCollection)
          .doc(base.id)
          .update({'breed': 'Maine Coon'});

      await repo.updatePet(base.copyWith(name: 'Luna'), original: base);

      final saved = await readPet(base.id);
      expect(saved.name, 'Luna');
      expect(saved.breed, 'Maine Coon');
    });

    test('does not overwrite ownerIds/invitedIds from a stale form', () async {
      // The form holds `base` (single owner). Meanwhile an invitee accepted
      // and another invite was sent – saving must not revert that.
      await firestore
          .collection(AppConstants.petsCollection)
          .doc(base.id)
          .update({
        'ownerIds': [uid, 'co-owner'],
        'invitedIds': ['someone'],
      });

      await repo.updatePet(base.copyWith(name: 'Luna'));

      final saved = await readPet(base.id);
      expect(saved.name, 'Luna');
      expect(saved.ownerIds, [uid, 'co-owner']);
      expect(saved.invitedIds, ['someone']);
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
      const other = Pet(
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
      final eventsCol = firestore.collection(AppConstants.eventsCollection);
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
      final weightsCol = firestore.collection(AppConstants.weightsCollection);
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

    test('removes current user from viewerIds of the pet events', () async {
      await seedPet(basePet(ownerIds: [uid, 'co-owner']));
      await firestore.collection(AppConstants.eventsCollection).doc('e1').set({
        'userId': uid,
        'petId': 'pet-1',
        'title': 'Vet',
        'type': 'vet',
        'dateTime': Timestamp.fromDate(DateTime(2025, 4, 10)),
        'viewerIds': [uid, 'co-owner'],
      });

      await repo.leavePet('pet-1');

      final e = await firestore
          .collection(AppConstants.eventsCollection)
          .doc('e1')
          .get();
      expect((e.data()!['viewerIds'] as List), isNot(contains(uid)));
      expect((e.data()!['viewerIds'] as List), contains('co-owner'));
    });
  });

  // ── sharePet ───────────────────────────────────────────────────────────────

  group('sharePet', () {
    // The e-mail lookup and the write live in the `invitePetCoOwner` Cloud
    // Function (decision logic tested in functions/test/logic.test.js);
    // the repository only checks ownership and delegates.
    late List<(String, String)> sent;

    setUp(() {
      sent = [];
      repo = PetRepository(
        firestore: firestore,
        auth: auth,
        inviteSender: (petId, email) async => sent.add((petId, email)),
      );
    });

    test('delegates to the server with a normalized e-mail', () async {
      await seedPet(basePet());
      await repo.sharePet('pet-1', '  Target@Test.com ');
      expect(sent, [('pet-1', 'target@test.com')]);
    });

    test('does not query other users from the client', () async {
      // Regular users may not list /users (rules) – a client-side lookup
      // made sharing fail for everyone except admins.
      await firestore
          .collection(AppConstants.usersCollection)
          .doc('user-target')
          .set({'email': 'target@test.com', 'role': 'user'});
      await seedPet(basePet());
      await repo.sharePet('pet-1', 'target@test.com');
      expect((await readPet('pet-1')).invitedIds, isEmpty);
    });

    test('throws StateError and sends nothing when not an owner', () async {
      await seedPet(basePet(ownerIds: ['other-user']));
      await expectLater(
        repo.sharePet('pet-1', 'target@test.com'),
        throwsA(isA<StateError>()),
      );
      expect(sent, isEmpty);
    });

    test('propagates server errors to the caller (UI shows them)', () async {
      repo = PetRepository(
        firestore: firestore,
        auth: auth,
        inviteSender: (_, __) async => throw Exception('unavailable'),
      );
      await seedPet(basePet());
      await expectLater(
        repo.sharePet('pet-1', 'target@test.com'),
        throwsA(isA<Exception>()),
      );
    });
  });

  group('cancelInvites', () {
    test('owner withdraws all pending invites', () async {
      await seedPet(basePet().copyWith(invitedIds: ['a', 'b']));
      await repo.cancelInvites('pet-1');
      expect((await readPet('pet-1')).invitedIds, isEmpty);
    });

    test('non-owner gets StateError', () async {
      await seedPet(basePet(ownerIds: ['other-user']));
      await expectLater(
          repo.cancelInvites('pet-1'), throwsA(isA<StateError>()));
    });
  });

  // ── invites ──────────────────────────────────────────────────────────────
  group('invites', () {
    const inviteeUid = 'user-invitee';
    late PetRepository inviteeRepo;

    setUp(() {
      inviteeRepo = PetRepository(
        firestore: firestore,
        auth: MockFirebaseAuth(
          signedIn: true,
          mockUser: MockUser(uid: inviteeUid, email: 'invitee@test.com'),
        ),
      );
    });

    test('acceptInvite moves user from invitedIds to ownerIds', () async {
      await seedPet(basePet(ownerIds: [uid]).copyWith(invitedIds: [inviteeUid]));
      await inviteeRepo.acceptInvite('pet-1');

      final saved = await readPet('pet-1');
      expect(saved.ownerIds, containsAll([uid, inviteeUid]));
      expect(saved.invitedIds, isNot(contains(inviteeUid)));
    });

    test('acceptInvite adds the user to viewerIds of the pet events', () async {
      await seedPet(basePet(ownerIds: [uid]).copyWith(invitedIds: [inviteeUid]));
      await firestore.collection(AppConstants.eventsCollection).doc('e1').set({
        'userId': uid,
        'petId': 'pet-1',
        'title': 'Vet',
        'type': 'vet',
        'dateTime': Timestamp.fromDate(DateTime(2025, 4, 10)),
        'viewerIds': [uid],
      });

      await inviteeRepo.acceptInvite('pet-1');

      final e = await firestore
          .collection(AppConstants.eventsCollection)
          .doc('e1')
          .get();
      expect((e.data()!['viewerIds'] as List), containsAll([uid, inviteeUid]));
    });

    test('declineInvite removes user from invitedIds without owning', () async {
      await seedPet(basePet(ownerIds: [uid]).copyWith(invitedIds: [inviteeUid]));
      await inviteeRepo.declineInvite('pet-1');

      final saved = await readPet('pet-1');
      expect(saved.invitedIds, isNot(contains(inviteeUid)));
      expect(saved.ownerIds, isNot(contains(inviteeUid)));
    });

    test('watchPendingInvites emits pets where user is invited', () async {
      await seedPet(basePet(ownerIds: [uid]).copyWith(invitedIds: [inviteeUid]));
      await seedPet(basePet(id: 'pet-2', ownerIds: [uid]));

      final invites = await inviteeRepo.watchPendingInvites().first;
      expect(invites.map((p) => p.id), ['pet-1']);
    });
  });
}
