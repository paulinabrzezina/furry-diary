import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:firebase_auth_mocks/firebase_auth_mocks.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:furry_diary/core/constants/app_constants.dart';
import 'package:furry_diary/features/weight/data/weight_repository.dart';

void main() {
  late FakeFirebaseFirestore firestore;
  late WeightRepository repo;

  setUp(() {
    firestore = FakeFirebaseFirestore();
    repo = WeightRepository(
      firestore: firestore,
      auth: MockFirebaseAuth(signedIn: true, mockUser: MockUser(uid: 'u1')),
    );
  });

  test('updateWeight edits value, date and note but not pet or author',
      () async {
    await repo.addWeight(
        petId: 'p1', weight: 33.1, date: DateTime(2026, 10, 1), note: null);
    final id = (await firestore.collection(AppConstants.weightsCollection).get())
        .docs
        .single
        .id;

    await repo.updateWeight(
        id: id, weight: 33.4, date: DateTime(2026, 10, 2), note: 'after walk');

    final data = (await firestore
            .collection(AppConstants.weightsCollection)
            .doc(id)
            .get())
        .data()!;
    expect(data['weight'], 33.4);
    expect(data['note'], 'after walk');
    expect(data['petId'], 'p1');
    expect(data['userId'], 'u1');
  });
}
