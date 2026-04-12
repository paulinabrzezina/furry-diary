import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../../core/constants/app_constants.dart';
import '../domain/user_model.dart';
import '../domain/user_role.dart';

part 'user_repository.g.dart';

@riverpod
// ignore: deprecated_member_use_from_same_package
UserRepository userRepository(UserRepositoryRef ref) => UserRepository();

/// Profil bieżącego zalogowanego użytkownika.
final currentUserProfileProvider = StreamProvider<AppUser?>((ref) {
  final uid = FirebaseAuth.instance.currentUser?.uid;
  if (uid == null) return Stream.value(null);
  return ref.watch(userRepositoryProvider).watchUser(uid);
});

class UserRepository {
  final _firestore = FirebaseFirestore.instance;

  CollectionReference<Map<String, dynamic>> get _col =>
      _firestore.collection(AppConstants.usersCollection);

  /// Tworzy lub aktualizuje profil użytkownika po rejestracji.
  Future<void> createProfile({
    required String uid,
    required String email,
    UserRole role = UserRole.user,
  }) async {
    final doc = _col.doc(uid);
    final snap = await doc.get();
    if (!snap.exists) {
      await doc.set(AppUser(
        id: uid,
        email: email,
        role: role,
        createdAt: DateTime.now(),
      ).toFirestore());
    }
  }

  Stream<AppUser?> watchUser(String uid) => _col
      .doc(uid)
      .snapshots()
      .asyncMap((doc) async {
        if (!doc.exists) {
          final email =
              FirebaseAuth.instance.currentUser?.email ?? '';
          await createProfile(uid: uid, email: email);
          return null;
        }
        return AppUser.fromFirestore(doc);
      });

  /// Wszyscy użytkownicy — tylko dla admina.
  Stream<List<AppUser>> watchAllUsers() => _col
      .orderBy('createdAt', descending: true)
      .snapshots()
      .map((snap) => snap.docs.map(AppUser.fromFirestore).toList());

  Future<void> setRole(String uid, UserRole role) =>
      _col.doc(uid).update({'role': role.name});
}
