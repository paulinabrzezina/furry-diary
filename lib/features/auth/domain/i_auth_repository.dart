import 'package:firebase_auth/firebase_auth.dart';

abstract class IAuthRepository {
  User? get currentUser;
  Stream<User?> authStateChanges();

  Future<UserCredential> signIn({
    required String email,
    required String password,
  });

  Future<UserCredential> register({
    required String email,
    required String password,
  });

  Future<void> sendEmailVerification();
  Future<bool> reloadAndCheckVerified();
  Future<UserCredential?> signInWithGoogle();
  Future<UserCredential> linkGoogleToEmailAccount({
    required String email,
    required String password,
    required OAuthCredential googleCredential,
  });
  Future<void> sendPasswordResetEmail(String email);
  Future<void> signOut();

  /// Permanently deletes the signed-in account and its data (server side),
  /// then clears the local session.
  Future<void> deleteAccount({String? password});

  /// Whether the account signs in with a password (re-auth asks for it).
  bool get usesPassword;
}
