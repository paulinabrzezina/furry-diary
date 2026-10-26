import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:furry_diary/core/constants/app_constants.dart';
import 'package:furry_diary/core/services/migration_service.dart';

void main() {
  late FakeFirebaseFirestore firestore;
  late MigrationService service;

  const uid = 'user-1';

  setUp(() {
    firestore = FakeFirebaseFirestore();
    service = MigrationService(firestore: firestore);
  });

  CollectionReference<Map<String, dynamic>> oldEvents() => firestore
      .collection(AppConstants.usersCollection)
      .doc(uid)
      .collection(AppConstants.eventsCollection);

  CollectionReference<Map<String, dynamic>> oldWeights() => firestore
      .collection(AppConstants.usersCollection)
      .doc(uid)
      .collection(AppConstants.weightsCollection);

  CollectionReference<Map<String, dynamic>> newEvents() =>
      firestore.collection(AppConstants.eventsCollection);

  CollectionReference<Map<String, dynamic>> newWeights() =>
      firestore.collection(AppConstants.weightsCollection);

  Future<void> seedPet(String id, List<String> ownerIds) => firestore
      .collection(AppConstants.petsCollection)
      .doc(id)
      .set({'userId': ownerIds.first, 'ownerIds': ownerIds, 'name': 'Rex'});

  group('migrateIfNeeded', () {
    test('moves a pet event to /events with the pet ownerIds as viewerIds',
        () async {
      await seedPet('pet-1', [uid, 'co-owner']);
      await oldEvents().doc('e1').set({
        'userId': uid,
        'petId': 'pet-1',
        'title': 'Vet',
        'type': 'vet',
        'dateTime': Timestamp.fromDate(DateTime(2025, 4, 10)),
      });

      await service.migrateIfNeeded(uid);

      final moved = await newEvents().doc('e1').get();
      expect(moved.exists, isTrue);
      expect(moved.data()!['viewerIds'], containsAll([uid, 'co-owner']));
      expect(moved.data()!['userId'], uid);
      // Old document deleted.
      expect((await oldEvents().doc('e1').get()).exists, isFalse);
    });

    test('personal event (no pet) gets viewerIds = [creator]', () async {
      await oldEvents().doc('p1').set({
        'userId': uid,
        'title': 'Personal',
        'type': 'other',
        'dateTime': Timestamp.fromDate(DateTime(2025, 4, 10)),
      });

      await service.migrateIfNeeded(uid);

      expect((await newEvents().doc('p1').get()).data()!['viewerIds'], [uid]);
    });

    test('moves weights to /weights and stamps userId', () async {
      await oldWeights().doc('w1').set({
        'petId': 'pet-1',
        'weight': 4.5,
        'date': Timestamp.fromDate(DateTime(2025, 4, 10)),
      });

      await service.migrateIfNeeded(uid);

      final moved = await newWeights().doc('w1').get();
      expect(moved.exists, isTrue);
      expect(moved.data()!['userId'], uid);
      expect((await oldWeights().doc('w1').get()).exists, isFalse);
    });

    test('sets the dataMigratedV2 flag on the user doc', () async {
      await service.migrateIfNeeded(uid);

      final user = await firestore
          .collection(AppConstants.usersCollection)
          .doc(uid)
          .get();
      expect(user.data()!['dataMigratedV2'], isTrue);
    });

    test('is idempotent – a second run does not re-migrate', () async {
      await service.migrateIfNeeded(uid);

      // After the flag is set we add an old document – it should not be touched.
      await oldEvents().doc('late').set({
        'userId': uid,
        'title': 'Late',
        'type': 'other',
        'dateTime': Timestamp.fromDate(DateTime(2025, 4, 10)),
      });

      await service.migrateIfNeeded(uid);

      expect((await newEvents().doc('late').get()).exists, isFalse);
      expect((await oldEvents().doc('late').get()).exists, isTrue);
    });
  });
}
