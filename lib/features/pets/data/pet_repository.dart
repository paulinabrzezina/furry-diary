import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:uuid/uuid.dart';

import '../../../core/constants/app_constants.dart';
import '../../../core/providers/auth_provider.dart';
import '../../../core/utils/same_value.dart';
import '../../../core/utils/save_with_timeout.dart';
import '../domain/i_pet_repository.dart';
import '../domain/pet_model.dart';
import '../domain/pet_sex.dart';
import '../domain/pet_species.dart';

part 'pet_repository.g.dart';

@riverpod
// ignore: deprecated_member_use_from_same_package
PetRepository petRepository(PetRepositoryRef ref) => PetRepository();

/// Global pets stream.
/// Listens for auth changes – resets on every user change.
final petsStreamProvider = StreamProvider<List<Pet>>((ref) {
  // React to auth state changes – the provider rebuilds when the user logs in
  final authState = ref.watch(authUserProvider);
  final user = authState.valueOrNull;
  if (user == null) return const Stream.empty();
  return ref.read(petRepositoryProvider).watchPets();
});

/// Pending co-care invitations for the current user.
/// Reacts to auth changes – resets on user change.
final pendingInvitesProvider = StreamProvider<List<Pet>>((ref) {
  final user = ref.watch(authUserProvider).valueOrNull;
  if (user == null) return const Stream.empty();
  return ref.read(petRepositoryProvider).watchPendingInvites();
});

/// Sends a co-care invitation (server side). Injectable for tests.
typedef PetInviteSender = Future<void> Function(String petId, String email);

/// Default [PetInviteSender]: the `invitePetCoOwner` callable Cloud Function.
/// The e-mail → user lookup has to run on the server – security rules (rightly)
/// don't let a regular user query other users' profiles, so a client-side
/// lookup failed with PERMISSION_DENIED for everyone except admins.
Future<void> _callInviteFunction(String petId, String email) async {
  final call = FirebaseFunctions.instanceFor(region: AppConstants.functionsRegion)
      .httpsCallable('invitePetCoOwner');
  try {
    await call.call<void>({'petId': petId, 'email': email});
  } on FirebaseFunctionsException catch (e) {
    // The function requires a verified e-mail in the ID token; a token issued
    // before verification still says unverified – refresh it and retry once.
    final user = FirebaseAuth.instance.currentUser;
    if (e.code != 'failed-precondition' || user == null) rethrow;
    await user.reload();
    if (!(FirebaseAuth.instance.currentUser?.emailVerified ?? false)) rethrow;
    await FirebaseAuth.instance.currentUser!.getIdToken(true);
    await call.call<void>({'petId': petId, 'email': email});
  }
}

/// The `refreshPetOwnerEmails` callable: re-reads a shared pet's owners'
/// e-mails on the server (pets shared before they existed, changed e-mails).
Future<void> _callRefreshOwnerEmails(String petId) =>
    FirebaseFunctions.instanceFor(region: AppConstants.functionsRegion)
        .httpsCallable('refreshPetOwnerEmails')
        .call<void>({'petId': petId});

class PetRepository implements IPetRepository {
  PetRepository({
    FirebaseFirestore? firestore,
    FirebaseAuth? auth,
    PetInviteSender? inviteSender,
  })  : _firestore = firestore ?? FirebaseFirestore.instance,
        _auth = auth ?? FirebaseAuth.instance,
        _sendInvite = inviteSender ?? _callInviteFunction;

  final FirebaseFirestore _firestore;
  final FirebaseAuth _auth;
  final PetInviteSender _sendInvite;
  final _uuid = const Uuid();

  String get _userId {
    final uid = _auth.currentUser?.uid;
    if (uid == null) throw StateError('User not authenticated');
    return uid;
  }

  /// Top-level pets collection (accessible to co-owners).
  CollectionReference<Map<String, dynamic>> get _collection =>
      _firestore.collection(AppConstants.petsCollection);

  /// Shared, top-level events and weights collections.
  CollectionReference<Map<String, dynamic>> get _eventsCollection =>
      _firestore.collection(AppConstants.eventsCollection);

  CollectionReference<Map<String, dynamic>> get _weightsCollection =>
      _firestore.collection(AppConstants.weightsCollection);

  @override
  Stream<List<Pet>> watchPets() => skipEmptyCachedStart(_collection
          .where('ownerIds', arrayContains: _userId)
          // lets the server-confirmed snapshot through even when it matches
          // the cached one (see skipEmptyCachedStart)
          .snapshots(includeMetadataChanges: true))
      .map((snap) {
        final pets = snap.docs.map(Pet.fromFirestore).toList();
        pets.sort(
            (a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
        return pets;
      })
      // metadata-only changes (e.g. a write confirmed) map to an equal list
      .distinct(listEquals);

  @override
  Stream<Pet?> watchPet(String petId) => _collection
      .doc(petId)
      .snapshots()
      .map((doc) => doc.exists ? Pet.fromFirestore(doc) : null);

  @override
  Stream<Map<String, String>> watchOwnerEmails(String petId) => _collection
      .doc(petId)
      .collection('private')
      .doc('owners')
      .snapshots()
      .map((doc) =>
          (doc.data()?['emails'] as Map<String, dynamic>?)
              ?.map((k, v) => MapEntry(k, v.toString())) ??
          const <String, String>{});

  @override
  Future<void> refreshOwnerEmails(String petId) =>
      _callRefreshOwnerEmails(petId);

  @override
  Future<Pet> addPet({
    String? id,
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
    String? registryLink,
    Map<String, dynamic> extraFields = const {},
  }) async {
    id ??= _uuid.v4();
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
      registryLink: registryLink,
      extraFields: extraFields,
    );
    await _collection.doc(id).set(pet.toFirestore());
    return pet;
  }

  /// Verifies that the current user is an owner of the pet.
  /// Throws [StateError] if there is no access – as defense-in-depth
  /// (the first line of defense is Firestore Security Rules).
  Future<List<String>> _assertOwner(String petId) async {
    final doc = await _collection.doc(petId).get();
    if (!doc.exists) throw StateError('Pet not found: $petId');
    final ownerIds =
        (doc.data()!['ownerIds'] as List<dynamic>?)?.cast<String>() ?? [];
    if (!ownerIds.contains(_userId)) {
      throw StateError('Access denied: user is not an owner of pet $petId');
    }
    return ownerIds;
  }

  @override
  Future<void> updatePet(Pet pet, {Pet? original}) async {
    await _assertOwner(pet.id);
    // Membership fields are NOT written from the (possibly stale) edit form –
    // otherwise saving the form would revert an invite accepted/declined in
    // the meantime, or re-add a co-owner who has just left.
    final data = pet.toFirestore()
      ..remove('userId')
      ..remove('ownerIds')
      ..remove('invitedIds')
      ..remove('inviters');
    // Only what the form changed: writing every field reverted whatever a
    // co-owner edited while the form was open.
    if (original != null) {
      final before = original.toFirestore();
      data.removeWhere((key, value) => sameValue(before[key], value));
      if (data.isEmpty) return;
    }
    await _collection.doc(pet.id).update(data);
  }

  /// Maximum number of operations in a single WriteBatch (hard Firestore limit=500).
  static const int _batchLimit = 450;

  /// Deletes the given documents in batches that fit within the batch limit.
  /// The batches are committed without waiting for each server ack (offline
  /// the acks never come and later writes would not even be queued); the
  /// returned futures complete on the acks.
  List<Future<void>> _deleteInChunks(
      List<DocumentReference<Map<String, dynamic>>> refs) {
    final writes = <Future<void>>[];
    for (var i = 0; i < refs.length; i += _batchLimit) {
      final end =
          (i + _batchLimit < refs.length) ? i + _batchLimit : refs.length;
      final batch = _firestore.batch();
      for (final ref in refs.sublist(i, end)) {
        batch.delete(ref);
      }
      writes.add(batch.commit());
    }
    return writes;
  }

  /// Deletes the pet for ALL owners together with the shared
  /// events and weights (authorized by the pet document).
  ///
  /// Events and weights are deleted in batches of ≤500 (the batch limit), and the
  /// pet document – LAST. This way even an interrupted deletion won't leave
  /// orphaned events (an orphaned event would break the co-owners'
  /// `viewerIds` queries). An additional safety net is the
  /// `onPetDeleted` Cloud Function, which cleans up leftovers after every deletion.
  @override
  Future<void> deletePet(String petId) async {
    await _assertOwner(petId);

    final events =
        await _eventsCollection.where('petId', isEqualTo: petId).get();
    final weights =
        await _weightsCollection.where('petId', isEqualTo: petId).get();

    // Local write order is kept, so the server still deletes the pet last –
    // also when the app is closed offline before the writes sync.
    final writes = _deleteInChunks([
      ...events.docs.map((d) => d.reference),
      ...weights.docs.map((d) => d.reference),
    ])
      ..add(_collection.doc(petId).delete());
    await Future.wait(writes);
  }

  /// Removes the current user from the owners list (doesn't delete the pet)
  /// and from the pet's events' viewerIds, in the same batch as the ownerIds
  /// change (the event writes are authorized while still an owner).
  /// The last owner can't leave – the pet would have no owners.
  @override
  Future<void> leavePet(String petId) async {
    final owners = await _assertOwner(petId);
    final remaining = [for (final o in owners) if (o != _userId) o];
    // Checked before any write: the rules would reject only the ownerIds
    // change, after the events had already lost their viewer.
    if (remaining.isEmpty) {
      throw StateError('The last owner cannot leave pet $petId');
    }
    final events =
        await _eventsCollection.where('petId', isEqualTo: petId).get();
    // viewerIds = the remaining owners rather than arrayRemove: a stale entry
    // of someone who left earlier would fail the rules' viewerIds ⊆ owners
    // check and block leaving. One atomic batch (the pet goes into the last
    // one when there are many events): if the rules reject leaving – the
    // cached owners were stale – the events keep their viewers.
    // onPetOwnersChanged re-syncs viewerIds from ownerIds on the server.
    final docs = events.docs;
    final writes = <Future<void>>[];
    var i = 0;
    do {
      final end = i + _batchLimit - 1 < docs.length
          ? i + _batchLimit - 1
          : docs.length;
      final batch = _firestore.batch();
      for (final doc in docs.sublist(i, end)) {
        batch.update(doc.reference, {'viewerIds': remaining});
      }
      i = end;
      if (i >= docs.length) {
        batch.update(_collection.doc(petId), {
          'ownerIds': FieldValue.arrayRemove([_userId]),
        });
      }
      // Not awaited one by one – offline the acks never come.
      writes.add(batch.commit());
    } while (i < docs.length);
    await Future.wait(writes);
  }

  /// Adds the current user to the `viewerIds` of all events of a given pet –
  /// keeps the field consistent with the set of owners, so that a query by
  /// viewerIds returns the correct set of events.
  Future<void> _addPetEventViewer(String petId) async {
    final events =
        await _eventsCollection.where('petId', isEqualTo: petId).get();
    final op = FieldValue.arrayUnion([_userId]);
    // Batches of ≤500 (the batch limit) – a pet may have many events.
    final docs = events.docs;
    for (var i = 0; i < docs.length; i += _batchLimit) {
      final end = (i + _batchLimit < docs.length) ? i + _batchLimit : docs.length;
      final batch = _firestore.batch();
      for (final doc in docs.sublist(i, end)) {
        batch.update(doc.reference, {'viewerIds': op});
      }
      // Not awaited – offline the ack never comes; applied locally at once.
      batch.commit().catchError((Object e) {
        debugPrint('acceptInvite: viewerIds update deferred to server: $e');
      });
    }
  }

  /// Invites the user with the given email to co-care for the pet.
  ///
  /// The invitation is *pending* – the UID goes into `invitedIds`, and the pet
  /// appears for the invitee only after acceptance ([acceptInvite]).
  /// The lookup and the write happen in the `invitePetCoOwner` Cloud Function,
  /// which completes the same way whether or not the e-mail is registered (no
  /// account enumeration). Throws only on a real failure (no access, network).
  @override
  Future<void> sharePet(String petId, String email) async {
    await _assertOwner(petId);
    await _sendInvite(petId, email.trim().toLowerCase());
  }

  /// Accepts a pending invitation: moves the current user
  /// from `invitedIds` to `ownerIds`. From then on the pet and its events
  /// are visible to the user.
  @override
  Future<void> acceptInvite(String petId) async {
    final accepted = _collection.doc(petId).update({
      'ownerIds': FieldValue.arrayUnion([_userId]),
      'invitedIds': FieldValue.arrayRemove([_userId]),
      // drop who-invited-me with the invitation (rules allow only this key)
      'inviters.$_userId': FieldValue.delete(),
    });
    // Wait for the ack (the server lets us read the events only once we're
    // an owner), but not forever: offline it never comes, and the caller's
    // invite dialog would stay blocked. A rejection within the timeout is
    // rethrown; the write itself stays queued either way.
    await saveWithTimeout(accepted);
    // After joining the owners – add yourself to the pet's events' viewerIds,
    // so they show up in the query by viewerIds (weights are visible immediately,
    // because the pet document authorizes them). Best-effort: the invite is
    // already accepted at this point, and the `onPetOwnersChanged` Cloud
    // Function re-syncs viewerIds from ownerIds on the server anyway.
    try {
      await _addPetEventViewer(petId);
    } catch (e) {
      debugPrint('acceptInvite: viewerIds update deferred to server: $e');
    }
  }

  /// Withdraws all pending invitations of a pet (owner only – the rules let
  /// owners shrink `invitedIds`).
  @override
  Future<void> cancelInvites(String petId) async {
    await _assertOwner(petId);
    // the inviters' e-mails go with the invitations
    await _collection.doc(petId).update(
        {'invitedIds': <String>[], 'inviters': FieldValue.delete()});
  }

  /// Declines a pending invitation – removes the current user from `invitedIds`.
  @override
  Future<void> declineInvite(String petId) async {
    await _collection.doc(petId).update({
      'invitedIds': FieldValue.arrayRemove([_userId]),
      // drop who-invited-me with the invitation (rules allow only this key)
      'inviters.$_userId': FieldValue.delete(),
    });
  }

  /// Pets with a pending invitation for the current user.
  @override
  Stream<List<Pet>> watchPendingInvites() => _collection
      .where('invitedIds', arrayContains: _userId)
      .snapshots()
      .map((snap) => snap.docs.map(Pet.fromFirestore).toList());

}

/// Holds back a leading empty snapshot served from the local cache.
///
/// After a reinstall the cache is empty, so the first snapshot was an empty
/// list and the screens flashed "no pets" before the server answered. The
/// held snapshot is released when a non-empty or server snapshot arrives, or
/// after [wait] (offline), so a genuinely empty list still shows.
@visibleForTesting
Stream<QuerySnapshot<T>> skipEmptyCachedStart<T>(
  Stream<QuerySnapshot<T>> source, {
  Duration wait = const Duration(seconds: 4),
}) {
  late final StreamController<QuerySnapshot<T>> controller;
  StreamSubscription<QuerySnapshot<T>>? sub;
  Timer? timer;
  var started = false;

  void emit(QuerySnapshot<T> snap) {
    timer?.cancel();
    started = true;
    controller.add(snap);
  }

  controller = StreamController<QuerySnapshot<T>>(
    onListen: () {
      sub = source.listen(
        (snap) {
          if (!started && snap.metadata.isFromCache && snap.docs.isEmpty) {
            timer ??= Timer(wait, () => emit(snap));
            return;
          }
          emit(snap);
        },
        onError: controller.addError,
        onDone: controller.close,
      );
    },
    onPause: () => sub?.pause(),
    onResume: () => sub?.resume(),
    onCancel: () {
      timer?.cancel();
      return sub?.cancel();
    },
  );
  return controller.stream;
}
