import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../../core/constants/app_constants.dart';
import '../domain/i_auth_repository.dart';
import 'user_repository.dart';

part 'auth_repository.g.dart';

@riverpod
// ignore: deprecated_member_use_from_same_package
AuthRepository authRepository(AuthRepositoryRef ref) =>
    AuthRepository(ref.read(userRepositoryProvider));

class AuthRepository implements IAuthRepository {
  AuthRepository(this._userRepository, {FirebaseAuth? auth, FirebaseFirestore? firestore})
      : _auth = auth ?? FirebaseAuth.instance,
        _firestore = firestore ?? FirebaseFirestore.instance;

  final UserRepository _userRepository;
  final FirebaseAuth _auth;
  final FirebaseFirestore _firestore;

  User? get currentUser => _auth.currentUser;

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

  Future<void> logFailedAttempt(String email) async {
    // Zapis bez UID — email może nie istnieć w bazie
    await _firestore
        .collection(AppConstants.authLogCollection)
        .add({
      'event': 'login_failed',
      'email': email,
      'timestamp': FieldValue.serverTimestamp(),
    });
  }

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

  Future<void> sendEmailVerification() =>
      _auth.currentUser!.sendEmailVerification();

  Future<bool> reloadAndCheckVerified() async {
    await _auth.currentUser?.reload();
    return _auth.currentUser?.emailVerified ?? false;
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
    await _userRepository.createProfile(
      uid: userCredential.user!.uid,
      email: userCredential.user!.email ?? '',
    );
    await _writeLog(userCredential.user!.uid, 'login_google',
        email: userCredential.user!.email);
    return userCredential;
  }

  Future<void> sendPasswordResetEmail(String email) =>
      _auth.sendPasswordResetEmail(email: email);

  Future<void> signOut() async {
    final uid = _auth.currentUser?.uid;
    if (uid != null) await _writeLog(uid, 'logout');
    await _auth.signOut();
    // Wyczyść lokalny cache Firestore — zapobiega dostępowi do danych
    // poprzedniego użytkownika na urządzeniu współdzielonym.
    try {
      await _firestore.clearPersistence();
    } catch (_) {}
  }
}
