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
  WeightRepository({FirebaseFirestore? firestore, FirebaseAuth? auth})
      : _firestore = firestore ?? FirebaseFirestore.instance,
        _auth = auth ?? FirebaseAuth.instance;

  final FirebaseFirestore _firestore;
  final FirebaseAuth _auth;
  final _uuid = const Uuid();

  String get _userId {
    final uid = _auth.currentUser?.uid;
    if (uid == null) throw StateError('User not authenticated');
    return uid;
  }

  /// Shared, top-level weights collection. Access is enforced by the rules via
  /// the pet document (ownerIds), so co-owners can see and edit the entries.
  CollectionReference<Map<String, dynamic>> get _collection =>
      _firestore.collection(AppConstants.weightsCollection);

  /// Measurements for a pet – a query by petId returns the entries of all
  /// co-owners (the rules allow read access to every owner).
  @override
  Stream<List<WeightEntry>> watchWeightsForPet(String petId) => _collection
      .where('petId', isEqualTo: petId)
      .snapshots()
      .map((snap) {
        final list = snap.docs.map(WeightEntry.fromFirestore).toList();
        list.sort((a, b) => a.date.compareTo(b.date));
        return list;
      });

  @override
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
      userId: _userId,
    );
    await _collection.doc(id).set(entry.toFirestore());
  }

  /// Edits a measurement's value, date and note (petId/author stay – the
  /// rules require them unchanged).
  @override
  Future<void> updateWeight({
    required String id,
    required double weight,
    required DateTime date,
    String? note,
  }) async {
    await _collection.doc(id).update({
      'weight': weight,
      'date': Timestamp.fromDate(date),
      'note': note,
    });
  }

  @override
  Future<void> deleteWeight(String id) async {
    await _collection.doc(id).delete();
  }
}
