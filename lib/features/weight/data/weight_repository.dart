import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:uuid/uuid.dart';

import '../../../core/constants/app_constants.dart';
import '../domain/i_weight_repository.dart';
import '../domain/weight_entry.dart';

part 'weight_repository.g.dart';

@riverpod
// ignore: deprecated_member_use_from_same_package
WeightRepository weightRepository(WeightRepositoryRef ref) =>
    WeightRepository();

class WeightRepository implements IWeightRepository {
  final _firestore = FirebaseFirestore.instance;
  final _auth = FirebaseAuth.instance;
  final _uuid = const Uuid();

  String get _userId {
    final uid = _auth.currentUser?.uid;
    if (uid == null) throw StateError('User not authenticated');
    return uid;
  }

  CollectionReference<Map<String, dynamic>> get _collection =>
      _firestore
          .collection(AppConstants.usersCollection)
          .doc(_userId)
          .collection(AppConstants.weightsCollection);

  Stream<List<WeightEntry>> watchWeightsForPet(String petId) => _collection
      .where('petId', isEqualTo: petId)
      .snapshots()
      .map((snap) {
        final list = snap.docs.map(WeightEntry.fromFirestore).toList();
        list.sort((a, b) => a.date.compareTo(b.date));
        return list;
      });

  Future<void> addWeight({
    required String petId,
    required double weight,
    required DateTime date,
    String? note,
  }) async {
    final id = _uuid.v4();
    final entry = WeightEntry(
      id: id,
      petId: petId,
      weight: weight,
      date: date,
      note: note,
    );
    await _collection.doc(id).set(entry.toFirestore());
  }

  Future<void> deleteWeight(String id) async {
    await _collection.doc(id).delete();
  }
}
