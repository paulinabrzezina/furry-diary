import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter/foundation.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../../core/constants/app_constants.dart';
import '../../../core/services/fcm_service.dart';
import '../../../core/utils/save_with_timeout.dart';
import '../domain/i_auth_repository.dart';
import 'user_repository.dart';

part 'auth_repository.g.dart';

/// Thrown when the email is already registered with a password – account linking is required.
class GoogleAccountLinkingRequired implements Exception {
  const GoogleAccountLinkingRequired({
    required this.email,
    required this.googleCredential,
  });
  final String email;
  final OAuthCredential googleCredential;
}

@riverpod
// ignore: deprecated_member_use_from_same_package
AuthRepository authRepository(AuthRepositoryRef ref) => AuthRepository(
      ref.read(userRepositoryProvider),
      fcm: ref.read(fcmServiceProvider),
    );

/// The user cancelled the re-authentication (Google account picker).
class ReauthCancelled implements Exception {
  const ReauthCancelled();
}

/// Deletes the caller's account server side. Injectable for tests.
typedef AccountDeleter = Future<void> Function();

/// Default [AccountDeleter]: the `deleteAccount` callable Cloud Function
/// (Admin SDK – removes data the client may not touch, e.g. the auth log).
Future<void> _callDeleteAccountFunction() async {
  await FirebaseFunctions.instanceFor(region: AppConstants.functionsRegion)
      .httpsCallable('deleteAccount')
      .call<void>();
}

class AuthRepository implements IAuthRepository {
  AuthRepository(
    this._userRepository, {
    FirebaseAuth? auth,
    FirebaseFirestore? firestore,
    FcmService? fcm,
    AccountDeleter? accountDeleter,
    GoogleSignIn Function()? googleSignIn,
  })  : _auth = auth ?? FirebaseAuth.instance,
        _firestore = firestore ?? FirebaseFirestore.instance,
        _fcm = fcm ?? FcmService.instance,
        _deleteAccountOnServer = accountDeleter ?? _callDeleteAccountFunction,
        _googleSignIn = googleSignIn ?? GoogleSignIn.new;

  final UserRepository _userRepository;
  final FirebaseAuth _auth;
  final FirebaseFirestore _firestore;
  final FcmService _fcm;
  final AccountDeleter _deleteAccountOnServer;
  final GoogleSignIn Function() _googleSignIn;

  @override
  User? get currentUser => _auth.currentUser;

  @override
  Stream<User?> authStateChanges() => _auth.authStateChanges();

  Future<void> _writeLog(String uid, String event, {String? email}) async {
    await _firestore
        .collection(AppConstants.usersCollection)
        .doc(uid)
        .collection(AppConstants.authLogCollection)
        .add({
      'event': event,
      if (email != null) 'email': email,
      'timestamp': FieldValue.serverTimestamp(),
    });
  }

  @override
  Future<UserCredential> signIn({
    required String email,
    required String password,
  }) async {
    final credential = await _auth.signInWithEmailAndPassword(
        email: email, password: password);
    await _userRepository.createProfile(
      uid: credential.user!.uid,
      email: email,
    );
    await _writeLog(credential.user!.uid, 'login_email', email: email);
    return credential;
  }

  @override
  Future<UserCredential> register({
    required String email,
    required String password,
  }) async {
    final credential = await _auth.createUserWithEmailAndPassword(
        email: email, password: password);
    await _userRepository.createProfile(
      uid: credential.user!.uid,
      email: email,
    );
    await _writeLog(credential.user!.uid, 'register', email: email);
    return credential;
  }

  @override
  Future<void> sendEmailVerification() =>
      _auth.currentUser!.sendEmailVerification();

  @override
  Future<bool> reloadAndCheckVerified() async {
    await _auth.currentUser?.reload();
    final verified = _auth.currentUser?.emailVerified ?? false;
    // reload() doesn't refresh the ID token: without this its email_verified
    // claim stays false (Cloud Functions such as invitePetCoOwner check it).
    if (verified) await _auth.currentUser?.getIdToken(true);
    return verified;
  }

  /// Sign in with Google. Returns null if the user cancelled.
  /// Throws [GoogleAccountLinkingRequired] when the email is already registered with a password.
  @override
  Future<UserCredential?> signInWithGoogle() async {
    final googleUser = await _googleSignIn().signIn();
    if (googleUser == null) return null; // cancelled

    final googleAuth = await googleUser.authentication;
    final googleCredential = GoogleAuthProvider.credential(
      accessToken: googleAuth.accessToken,
      idToken: googleAuth.idToken,
    );

    try {
      final userCredential = await _auth.signInWithCredential(googleCredential);
      await _userRepository.createProfile(
        uid: userCredential.user!.uid,
        email: userCredential.user!.email ?? '',
      );
      await _writeLog(userCredential.user!.uid, 'login_google',
          email: userCredential.user!.email);
      return userCredential;
    } on FirebaseAuthException catch (e) {
      if (e.code == 'account-exists-with-different-credential') {
        throw GoogleAccountLinkingRequired(
          email: googleUser.email,
          googleCredential: googleCredential,
        );
      }
      rethrow;
    }
  }

  /// Links a Google account with an existing email/password account.
  @override
  Future<UserCredential> linkGoogleToEmailAccount({
    required String email,
    required String password,
    required OAuthCredential googleCredential,
  }) async {
    final userCredential = await _auth.signInWithEmailAndPassword(
      email: email,
      password: password,
    );
    await userCredential.user!.linkWithCredential(googleCredential);
    await _writeLog(userCredential.user!.uid, 'link_google', email: email);
    return userCredential;
  }

  @override
  Future<void> sendPasswordResetEmail(String email) =>
      _auth.sendPasswordResetEmail(email: email);

  @override
  Future<void> signOut() async {
    final uid = _auth.currentUser?.uid;
    if (uid != null) {
      // Not confirmed offline – don't let it block signing out.
      await saveWithTimeout(_writeLog(uid, 'logout'),
              timeout: const Duration(seconds: 3))
          .catchError((Object _) => false);
      // Remove this device's push token while still authorized –
      // so notifications don't reach the logged-out user.
      await _fcm.unregisterToken(uid);
    }
    // Clear the local cache only when nothing is waiting to be uploaded –
    // clearing drops queued offline writes. Must be asked before signOut
    // (a user change rejects pending waits).
    var synced = false;
    try {
      await _firestore.waitForPendingWrites().timeout(const Duration(seconds: 3));
      synced = true;
    } catch (_) {}
    await _auth.signOut();
    await _signOutOfGoogle();
    if (synced) await _clearLocalCache();
  }

  /// Forgets the Google account picked at sign-in. Otherwise the plugin keeps
  /// it and the next "Sign in with Google" on this device signs the same
  /// account straight back in, without the account picker. Best-effort.
  Future<void> _signOutOfGoogle() async {
    try {
      await _googleSignIn().signOut().timeout(const Duration(seconds: 3));
    } catch (e) {
      debugPrint('Google sign-out failed: $e');
    }
  }

  /// Whether the account signs in with a password (→ the deletion dialog asks
  /// for it); otherwise Google is used to re-authenticate.
  @override
  bool get usesPassword =>
      _auth.currentUser?.providerData.any((p) => p.providerId == 'password') ??
          false;

  @override
  Future<void> deleteAccount({String? password}) async {
    final user = _auth.currentUser;
    if (user == null) throw StateError('User not authenticated');
    final uid = user.uid;
    // Fresh sign-in first – the server refuses deletion with an old login
    // (an unlocked phone left on a table must not be enough).
    await _reauthenticate(user, password);
    // Drop this device's push token first, while the profile still exists
    // (best-effort, never throws).
    await _fcm.unregisterToken(uid);
    // The server deletes the data and the Auth user; if it fails nothing
    // local is touched and the user can retry.
    await _deleteAccountOnServer();
    // The Auth user no longer exists – end the local session (local
    // reminders are cleared by ReminderSync when auth becomes null).
    await _auth.signOut();
    await _signOutOfGoogle();
    await _clearLocalCache();
  }

  /// Drops the local Firestore cache – the previous user's data must not stay
  /// on a shared device. clearPersistence() only works on a terminated
  /// instance (it used to always fail silently); the plugin starts a fresh
  /// instance on the next Firestore call.
  Future<void> _clearLocalCache() async {
    try {
      await _firestore.terminate();
      await _firestore.clearPersistence();
    } catch (e) {
      debugPrint('clearing the Firestore cache failed: $e');
    }
  }

  Future<void> _reauthenticate(User user, String? password) async {
    if (usesPassword) {
      await user.reauthenticateWithCredential(EmailAuthProvider.credential(
          email: user.email ?? '', password: password ?? ''));
      return;
    }
    // Show the account picker: a cached other account (shared device) would
    // be picked silently and fail as user-mismatch.
    await _signOutOfGoogle();
    final googleUser = await _googleSignIn().signIn();
    if (googleUser == null) throw const ReauthCancelled();
    final googleAuth = await googleUser.authentication;
    await user.reauthenticateWithCredential(GoogleAuthProvider.credential(
      accessToken: googleAuth.accessToken,
      idToken: googleAuth.idToken,
    ));
  }
}
