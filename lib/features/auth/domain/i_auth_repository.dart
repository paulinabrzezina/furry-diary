import 'package:firebase_auth/firebase_auth.dart';

abstract class IAuthRepository {
  User? get currentUser;
  Stream<User?> authStateChanges();

  Future<UserCredential> signIn({
    required String email,
    required String password,
  });

  Future<void> logFailedAttempt(String email);

  Future<UserCredential> register({
    required String email,
    required String password,
  });

  Future<UserCredential?> signInWithGoogle();
  Future<void> sendPasswordResetEmail(String email);
  Future<void> signOut();
}
