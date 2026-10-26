import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:firebase_auth_mocks/firebase_auth_mocks.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:mocktail/mocktail.dart';
import 'package:furry_diary/core/constants/app_constants.dart';
import 'package:furry_diary/features/auth/data/auth_repository.dart';
import 'package:furry_diary/features/auth/data/user_repository.dart';

class MockGoogleSignIn extends Mock implements GoogleSignIn {}

class MockGoogleAccount extends Mock implements GoogleSignInAccount {}

class MockGoogleAuth extends Mock implements GoogleSignInAuthentication {}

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

  // ── normalizacja e-maila (createProfile) ─────────────────────────────────────

  // ── deleteAccount ──────────────────────────────────────────────────────────

  group('deleteAccount', () {
    late MockGoogleSignIn google;

    setUp(() {
      google = MockGoogleSignIn();
      final account = MockGoogleAccount();
      final tokens = MockGoogleAuth();
      when(() => tokens.accessToken).thenReturn('access');
      when(() => tokens.idToken).thenReturn('id');
      when(() => account.authentication).thenAnswer((_) async => tokens);
      when(() => google.signIn()).thenAnswer((_) async => account);
    });

    AuthRepository repoWith(Future<void> Function() deleter) => AuthRepository(
          UserRepository(firestore: firestore, auth: auth),
          auth: auth,
          firestore: firestore,
          accountDeleter: deleter,
          googleSignIn: () => google,
        );

    test('re-authenticates, calls the server, then ends the session',
        () async {
      var calls = 0;
      await repoWith(() async => calls++).deleteAccount();
      verify(() => google.signIn()).called(1);
      expect(calls, 1);
      expect(auth.currentUser, isNull);
    });

    test('a cancelled re-authentication deletes nothing', () async {
      when(() => google.signIn()).thenAnswer((_) async => null);
      var calls = 0;
      await expectLater(repoWith(() async => calls++).deleteAccount(),
          throwsA(isA<ReauthCancelled>()));
      expect(calls, 0);
      expect(auth.currentUser, isNotNull);
    });

    test('keeps the user signed in when the server call fails (retry)',
        () async {
      await expectLater(
        repoWith(() async => throw Exception('unavailable')).deleteAccount(),
        throwsA(isA<Exception>()),
      );
      expect(auth.currentUser, isNotNull);
    });

    test('throws when nobody is signed in', () async {
      await auth.signOut();
      await expectLater(
        repoWith(() async {}).deleteAccount(),
        throwsA(isA<StateError>()),
      );
    });
  });

  group('email normalization', () {
    test('lowercases email when creating a profile', () async {
      final userRepo = UserRepository(firestore: firestore, auth: auth);
      await userRepo.createProfile(uid: 'u-mix', email: 'Foo.Bar@Example.COM');

      final doc = await firestore
          .collection(AppConstants.usersCollection)
          .doc('u-mix')
          .get();
      expect(doc.data()!['email'], 'foo.bar@example.com');
    });

    test('normalizes an existing mixed-case email without touching role',
        () async {
      await firestore
          .collection(AppConstants.usersCollection)
          .doc('u-old')
          .set({'email': 'Mixed@Case.COM', 'role': 'admin'});

      final userRepo = UserRepository(firestore: firestore, auth: auth);
      await userRepo.createProfile(uid: 'u-old', email: 'Mixed@Case.COM');

      final doc = await firestore
          .collection(AppConstants.usersCollection)
          .doc('u-old')
          .get();
      expect(doc.data()!['email'], 'mixed@case.com');
      expect(doc.data()!['role'], 'admin');
    });
  });
}
