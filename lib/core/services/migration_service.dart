import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../constants/app_constants.dart';
import '../providers/auth_provider.dart';

/// Runs a one-time migration of the current user's data to the new,
/// shared model (top-level /events and /weights collections).
/// Idempotent – sets a flag on the user document once finished.
final dataMigrationProvider = FutureProvider<void>((ref) async {
  final user = ref.watch(authUserProvider).valueOrNull;
  if (user == null) return;
  await MigrationService().migrateIfNeeded(user.uid);
});

/// Moves events and weights from the user's subcollections
/// (`/users/{uid}/events`, `/users/{uid}/weights`) into the shared top-level
/// collections (`/events`, `/weights`), filling in `viewerIds`/`userId`.
///
/// Each user migrates only their own documents. For a shared pet, `viewerIds`
/// takes the pet's `ownerIds`, so after both owners migrate their entries are
/// mutually visible and editable.
class MigrationService {
  MigrationService({FirebaseFirestore? firestore})
      : _firestore = firestore ?? FirebaseFirestore.instance;

  final FirebaseFirestore _firestore;

  static const String _flagField = 'dataMigratedV2';

  Future<void> migrateIfNeeded(String uid) async {
    final userRef =
        _firestore.collection(AppConstants.usersCollection).doc(uid);
    final userSnap = await userRef.get();
    if ((userSnap.data()?[_flagField] as bool?) ?? false) return;

    await _migrateEvents(userRef, uid);
    await _migrateWeights(userRef, uid);

    await userRef.set({_flagField: true}, SetOptions(merge: true));
  }

  Future<void> _migrateEvents(
      DocumentReference<Map<String, dynamic>> userRef, String uid) async {
    final old = await userRef.collection(AppConstants.eventsCollection).get();
    for (final doc in old.docs) {
      final data = Map<String, dynamic>.from(doc.data());
      data['userId'] ??= uid;
      data['viewerIds'] = await _viewerIdsFor(data['petId'] as String?, uid);

      final batch = _firestore.batch();
      batch.set(
        _firestore.collection(AppConstants.eventsCollection).doc(doc.id),
        data,
      );
      batch.delete(doc.reference);
      await batch.commit();
    }
  }

  Future<void> _migrateWeights(
      DocumentReference<Map<String, dynamic>> userRef, String uid) async {
    final old = await userRef.collection(AppConstants.weightsCollection).get();
    for (final doc in old.docs) {
      final data = Map<String, dynamic>.from(doc.data());
      data['userId'] ??= uid;

      final batch = _firestore.batch();
      batch.set(
        _firestore.collection(AppConstants.weightsCollection).doc(doc.id),
        data,
      );
      batch.delete(doc.reference);
      await batch.commit();
    }
  }

  Future<List<String>> _viewerIdsFor(String? petId, String uid) async {
    if (petId == null) return [uid];
    final doc =
        await _firestore.collection(AppConstants.petsCollection).doc(petId).get();
    final ownerIds =
        (doc.data()?['ownerIds'] as List<dynamic>?)?.cast<String>() ?? const [];
    if (ownerIds.isEmpty) return [uid];
    return ownerIds.contains(uid) ? ownerIds : [...ownerIds, uid];
  }
}
