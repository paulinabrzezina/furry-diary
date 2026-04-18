import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

import 'user_repository.dart';

part 'auth_repository.g.dart';

@riverpod
// ignore: deprecated_member_use_from_same_package
AuthRepository authRepository(AuthRepositoryRef ref) => AuthRepository();

class AuthRepository {
  final _auth = FirebaseAuth.instance;

  User? get currentUser => _auth.currentUser;

  Stream<User?> authStateChanges() => _auth.authStateChanges();

  Future<UserCredential> signIn({
    required String email,
    required String password,
  }) async {
    final credential = await _auth.signInWithEmailAndPassword(
        email: email, password: password);
    await UserRepository().createProfile(
      uid: credential.user!.uid,
      email: email,
    );
    return credential;
  }

  Future<UserCredential> register({
    required String email,
    required String password,
  }) async {
    final credential = await _auth.createUserWithEmailAndPassword(
        email: email, password: password);
    await UserRepository().createProfile(
      uid: credential.user!.uid,
      email: email,
    );
    return credential;
  }

  /// Logowanie przez Google. Zwraca null jeśli użytkownik anulował.
  Future<UserCredential?> signInWithGoogle() async {
    final googleUser = await GoogleSignIn().signIn();
    if (googleUser == null) return null; // anulowane

    final googleAuth = await googleUser.authentication;
    final credential = GoogleAuthProvider.credential(
      accessToken: googleAuth.accessToken,
      idToken: googleAuth.idToken,
    );

    final userCredential = await _auth.signInWithCredential(credential);
    await UserRepository().createProfile(
      uid: userCredential.user!.uid,
      email: userCredential.user!.email ?? '',
    );
    return userCredential;
  }

  Future<void> sendPasswordResetEmail(String email) =>
      _auth.sendPasswordResetEmail(email: email);

  Future<void> signOut() async {
    await _auth.signOut();
    // Wyczyść lokalny cache Firestore — zapobiega dostępowi do danych
    // poprzedniego użytkownika na urządzeniu współdzielonym.
    await FirebaseFirestore.instance.clearPersistence();
  }
}
