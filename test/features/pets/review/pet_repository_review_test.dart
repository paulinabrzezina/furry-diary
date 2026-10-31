import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:firebase_auth_mocks/firebase_auth_mocks.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:furry_diary/core/constants/app_constants.dart';
import 'package:furry_diary/features/pets/data/pet_repository.dart';

/// Review tests: edge cases of PetRepository's sharing flows.
void main() {
  const uid = 'user-1';
  late FakeFirebaseFirestore firestore;
  late PetRepository repo;

  setUp(() {
    firestore = FakeFirebaseFirestore();
    repo = PetRepository(
      firestore: firestore,
      auth: MockFirebaseAuth(signedIn: true, mockUser: MockUser(uid: uid)),
    );
  });

  // Regression (was a bug): the last owner "leaving" strips viewerIds before the rules reject it
  test(
      'leavePet by the last remaining owner fails without touching the '
      "events' viewerIds", () async {
    // Reachable from the pet screen: the delete dialog decides "shared" from
    // the shown pet (ownerIds.length > 1). If the co-owner left while this
    // device was offline, "Leave only" runs for the last owner.
    await firestore.collection(AppConstants.petsCollection).doc('p1').set({
      'userId': uid,
      'name': 'Rex',
      'ownerIds': [uid],
    });
    await firestore.collection(AppConstants.eventsCollection).doc('e1').set({
      'petId': 'p1',
      'userId': uid,
      'viewerIds': [uid],
    });

    // In production the ownerIds update is rejected by the rules
    // (ownerIds.size() > 0) – but only after the viewerIds batch committed.
    // onPetOwnersChanged never re-syncs (owners didn't change), so the events
    // vanish for good from home / calendar / reminders (viewerIds queries).
    await expectLater(repo.leavePet('p1'), throwsA(anything));
    final event = await firestore
        .collection(AppConstants.eventsCollection)
        .doc('e1')
        .get();
    expect(event.data()!['viewerIds'], [uid]);
  });

  test('cancelInvites keeps the owners and drops every pending invitee',
      () async {
    await firestore.collection(AppConstants.petsCollection).doc('p1').set({
      'userId': uid,
      'name': 'Rex',
      'ownerIds': [uid, 'co'],
      'invitedIds': ['a', 'b'],
      'inviters': {'a': 'x@test.com', 'b': 'x@test.com'},
    });

    await repo.cancelInvites('p1');

    final data = (await firestore
            .collection(AppConstants.petsCollection)
            .doc('p1')
            .get())
        .data()!;
    expect(data['ownerIds'], [uid, 'co']);
    expect(data['invitedIds'], isEmpty);
    expect(data.containsKey('inviters'), isFalse);
  });
}
