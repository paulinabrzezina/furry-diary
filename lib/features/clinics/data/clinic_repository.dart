import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../../../core/constants/app_constants.dart';
import '../../../core/providers/auth_provider.dart';
import '../domain/vet_clinic.dart';

final clinicRepositoryProvider =
    Provider<ClinicRepository>((ref) => ClinicRepository());

/// The admin clinic database, by name – suggested in vet visits, listed in
/// the admin panel. Readable by any signed-in user (rules).
final vetClinicsProvider = StreamProvider.autoDispose<List<VetClinic>>((ref) {
  if (ref.watch(authUserProvider).valueOrNull == null) {
    return Stream.value(const []);
  }
  return ref.watch(clinicRepositoryProvider).watchAll();
});

/// Vet clinics (`/clinics`): everyone reads, only an admin writes.
class ClinicRepository {
  ClinicRepository({FirebaseFirestore? firestore})
      : _firestore = firestore ?? FirebaseFirestore.instance;

  final FirebaseFirestore _firestore;
  final _uuid = const Uuid();

  CollectionReference<Map<String, dynamic>> get _col =>
      _firestore.collection(AppConstants.clinicsCollection);

  Stream<List<VetClinic>> watchAll() => _col.snapshots().map((s) {
        final list = s.docs.map(VetClinic.fromFirestore).toList()
          ..sort(
              (a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
        return list;
      });

  Future<void> addClinic(VetClinic clinic) {
    final id = _uuid.v4();
    final c = clinic.normalized();
    return _col.doc(id).set({
      ...c.toFirestore(),
      'createdAt': FieldValue.serverTimestamp(),
    });
  }

  Future<void> updateClinic(VetClinic clinic) =>
      _col.doc(clinic.id).update(clinic.normalized().toFirestore());

  Future<void> deleteClinic(String id) => _col.doc(id).delete();
}
