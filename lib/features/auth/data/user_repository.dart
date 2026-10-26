import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../../core/constants/app_constants.dart';
import '../domain/i_user_repository.dart';
import '../domain/user_model.dart';
import '../domain/user_role.dart';

part 'user_repository.g.dart';

@riverpod
// ignore: deprecated_member_use_from_same_package
UserRepository userRepository(UserRepositoryRef ref) => UserRepository();

class UserRepository implements IUserRepository {
  UserRepository({FirebaseFirestore? firestore, FirebaseAuth? auth})
      : _firestore = firestore ?? FirebaseFirestore.instance,
        _auth = auth ?? FirebaseAuth.instance;

  final FirebaseFirestore _firestore;
  final FirebaseAuth _auth;

  CollectionReference<Map<String, dynamic>> get _col =>
      _firestore.collection(AppConstants.usersCollection);

  /// Creates or updates the user profile after registration.
  /// The e-mail is normalized to lowercase – it is the source of truth for the
  /// lookup when sharing a pet (`sharePet` searches by lowercase).
  @override
  Future<void> createProfile({
    required String uid,
    required String email,
    UserRole role = UserRole.user,
  }) async {
    final normalized = email.trim().toLowerCase();
    final doc = _col.doc(uid);
    final snap = await doc.get();
    if (!snap.exists) {
      await doc.set(AppUser(
        id: uid,
        email: normalized,
        role: role,
        createdAt: DateTime.now(),
      ).toFirestore());
    } else if (snap.data()?['email'] != normalized) {
      // Self-healing for existing profiles with the e-mail stored in uppercase,
      // so sharing by e-mail always matches (updates only the email).
      await doc.update({'email': normalized});
    }
  }

  @override
  Stream<AppUser?> watchUser(String uid) => _col
      .doc(uid)
      .snapshots()
      .asyncMap((doc) async {
        if (!doc.exists) {
          // Self-healing for accounts without a profile. Right after an
          // account deletion the rules refuse it (deletedUsers tombstone) –
          // that must not turn into a stream error.
          try {
            final email = _auth.currentUser?.email ?? '';
            await createProfile(uid: uid, email: email);
          } catch (e) {
            debugPrint('watchUser: profile not recreated: $e');
          }
          return null;
        }
        return AppUser.fromFirestore(doc);
      });

  /// All users – admin only.
  @override
  Stream<List<AppUser>> watchAllUsers() => _col
      .orderBy('createdAt', descending: true)
      .snapshots()
      .map((snap) => snap.docs.map(AppUser.fromFirestore).toList());

  @override
  Future<void> setRole(String uid, UserRole role) =>
      _col.doc(uid).update({'role': role.name});

  /// Saves the user's language on the profile – Cloud Functions use it to
  /// localize push notification content (merge: does not overwrite other fields).
  @override
  Future<void> updateLocale(String uid, String languageCode) =>
      _col.doc(uid).set({'locale': languageCode}, SetOptions(merge: true));

  /// Stream of the current user's unread in-app notifications
  /// (`/users/{uid}/notifications` where `read == false`), descending by date.
  /// Each item contains the document data + its id under the `_docId` key.
  @override
  Stream<List<Map<String, dynamic>>> watchUnreadNotifications() {
    final uid = _auth.currentUser?.uid;
    if (uid == null) return const Stream.empty();
    return _col
        .doc(uid)
        .collection(AppConstants.notificationsCollection)
        .where('read', isEqualTo: false)
        .orderBy('createdAt', descending: true)
        .snapshots()
        .map((snap) => snap.docs
            .map((d) => <String, dynamic>{...d.data(), '_docId': d.id})
            .toList());
  }

  /// Marks an in-app notification as read.
  @override
  Future<void> markNotificationRead(String docId) async {
    final uid = _auth.currentUser?.uid;
    if (uid == null) return;
    await _col
        .doc(uid)
        .collection(AppConstants.notificationsCollection)
        .doc(docId)
        .update({'read': true});
  }
}

