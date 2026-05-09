import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:firebase_auth_mocks/firebase_auth_mocks.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:furry_diary/core/constants/app_constants.dart';
import 'package:furry_diary/features/auth/data/auth_repository.dart';
import 'package:furry_diary/features/auth/data/user_repository.dart';

void main() {
  late FakeFirebaseFirestore firestore;
  late MockFirebaseAuth auth;
  late AuthRepository repo;

  const uid = 'user-1';
  const email = 'test@test.com';
  const password = 'password123';

  setUp(() {
    firestore = FakeFirebaseFirestore();
    auth = MockFirebaseAuth(
      signedIn: true,
      mockUser: MockUser(uid: uid, email: email),
    );
    final userRepo = UserRepository(firestore: firestore, auth: auth);
    repo = AuthRepository(userRepo, auth: auth, firestore: firestore);
  });

  // ── register ───────────────────────────────────────────────────────────────

  group('register', () {
    test('creates user profile in Firestore', () async {
      final credential = await repo.register(email: email, password: password);
      final createdUid = credential.user!.uid;

      final doc = await firestore
          .collection(AppConstants.usersCollection)
          .doc(createdUid)
          .get();
      expect(doc.exists, isTrue);
      expect(doc.data()!['email'], email);
    });

    test('writes register log entry', () async {
      final credential = await repo.register(email: email, password: password);
      final createdUid = credential.user!.uid;

      final logs = await firestore
          .collection(AppConstants.usersCollection)
          .doc(createdUid)
          .collection(AppConstants.authLogCollection)
          .get();
      expect(logs.docs.any((d) => d.data()['event'] == 'register'), isTrue);
    });

    test('returns UserCredential with a valid user', () async {
      final credential = await repo.register(email: email, password: password);
      expect(credential.user, isNotNull);
    });
  });

  // ── signIn ─────────────────────────────────────────────────────────────────

  group('signIn', () {
    test('creates user profile if not yet exists', () async {
      await repo.signIn(email: email, password: password);

      final doc = await firestore
          .collection(AppConstants.usersCollection)
          .doc(uid)
          .get();
      expect(doc.exists, isTrue);
      expect(doc.data()!['email'], email);
    });

    test('does not overwrite existing profile', () async {
      await firestore
          .collection(AppConstants.usersCollection)
          .doc(uid)
          .set({'email': email, 'role': 'admin'});

      await repo.signIn(email: email, password: password);

      final doc = await firestore
          .collection(AppConstants.usersCollection)
          .doc(uid)
          .get();
      expect(doc.data()!['role'], 'admin');
    });

    test('writes login_email log entry', () async {
      await repo.signIn(email: email, password: password);

      final logs = await firestore
          .collection(AppConstants.usersCollection)
          .doc(uid)
          .collection(AppConstants.authLogCollection)
          .get();
      expect(logs.docs.any((d) => d.data()['event'] == 'login_email'), isTrue);
    });
  });

  // ── signOut ────────────────────────────────────────────────────────────────

  group('signOut', () {
    test('signs out the current user', () async {
      await repo.signOut();
      expect(auth.currentUser, isNull);
    });

    test('does not throw when no user is signed in', () async {
      final unauthAuth = MockFirebaseAuth(signedIn: false);
      final unauthRepo = AuthRepository(
        UserRepository(firestore: firestore, auth: unauthAuth),
        auth: unauthAuth,
        firestore: firestore,
      );
      await expectLater(unauthRepo.signOut(), completes);
    });
  });
}
