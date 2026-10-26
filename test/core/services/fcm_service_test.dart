import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:furry_diary/core/constants/app_constants.dart';
import 'package:furry_diary/core/services/fcm_service.dart';
import 'package:mocktail/mocktail.dart';

class MockFirebaseMessaging extends Mock implements FirebaseMessaging {}

class MockFirestore extends Mock implements FirebaseFirestore {}

// Test doubles only (mocking sealed Firestore types is the usual practice).
// ignore: subtype_of_sealed_class
class MockCollection extends Mock
    implements CollectionReference<Map<String, dynamic>> {}

// ignore: subtype_of_sealed_class
class MockDoc extends Mock implements DocumentReference<Map<String, dynamic>> {}

void main() {
  late FakeFirebaseFirestore firestore;
  late MockFirebaseMessaging messaging;
  late FcmService service;

  const uid = 'user-1';

  setUp(() {
    firestore = FakeFirebaseFirestore();
    messaging = MockFirebaseMessaging();
    // onTokenRefresh is subscribed in registerToken – empty stream by default.
    when(() => messaging.onTokenRefresh)
        .thenAnswer((_) => const Stream<String>.empty());
    // deleteToken called on logout (invalidating the device token).
    when(() => messaging.deleteToken()).thenAnswer((_) async {});
    service = FcmService.forTest(messaging: messaging, firestore: firestore);
  });

  Future<List<String>> tokensOf(String userId) async {
    final doc = await firestore
        .collection(AppConstants.usersCollection)
        .doc(userId)
        .get();
    return ((doc.data()?[AppConstants.fcmTokensField] as List<dynamic>?) ??
            const [])
        .cast<String>();
  }

  group('registerToken', () {
    test('zapisuje token urządzenia na dokumencie użytkownika', () async {
      when(() => messaging.getToken()).thenAnswer((_) async => 'token-1');

      await service.registerToken(uid);

      expect(await tokensOf(uid), ['token-1']);
    });

    test('nie nadpisuje istniejących tokenów (arrayUnion)', () async {
      await firestore.collection(AppConstants.usersCollection).doc(uid).set({
        AppConstants.fcmTokensField: ['inne-urzadzenie'],
      });
      when(() => messaging.getToken()).thenAnswer((_) async => 'token-1');

      await service.registerToken(uid);

      expect(await tokensOf(uid), containsAll(['inne-urzadzenie', 'token-1']));
    });

    test('retries after a failed save instead of treating it as registered',
        () async {
      // First login: the profile doc may not exist yet and the rules reject
      // the write. The next call must try again (it used to be a no-op).
      registerFallbackValue(SetOptions(merge: true));
      final db = MockFirestore();
      final col = MockCollection();
      final docRef = MockDoc();
      when(() => db.collection(any())).thenReturn(col);
      when(() => col.doc(any())).thenReturn(docRef);
      var calls = 0;
      when(() => docRef.set(any(), any())).thenAnswer((_) async {
        if (calls++ == 0) throw FirebaseException(plugin: 'firestore');
      });
      when(() => messaging.getToken()).thenAnswer((_) async => 'token-1');
      final s = FcmService.forTest(messaging: messaging, firestore: db);

      await s.registerToken(uid); // fails, swallowed
      await s.registerToken(uid); // retried

      verify(() => docRef.set(any(), any())).called(2);
    });

    test('a getToken failure is swallowed and retried on the next call',
        () async {
      // e.g. FIS_AUTH_ERROR when Google Play services can't issue a token –
      // it used to escape as an unhandled exception (caller doesn't await).
      var calls = 0;
      when(() => messaging.getToken()).thenAnswer((_) async {
        if (calls++ == 0) {
          throw FirebaseException(plugin: 'firebase_messaging');
        }
        return 'token-1';
      });

      await service.registerToken(uid); // fails, swallowed
      expect(await tokensOf(uid), isEmpty);

      await service.registerToken(uid); // retried
      expect(await tokensOf(uid), ['token-1']);
    });

    test('jest idempotentny dla tego samego uid – pobiera token tylko raz',
        () async {
      when(() => messaging.getToken()).thenAnswer((_) async => 'token-1');

      await service.registerToken(uid);
      await service.registerToken(uid);

      verify(() => messaging.getToken()).called(1);
      expect(await tokensOf(uid), ['token-1']);
    });

    test('nic nie zapisuje, gdy token jest null', () async {
      when(() => messaging.getToken()).thenAnswer((_) async => null);

      await service.registerToken(uid);

      expect(await tokensOf(uid), isEmpty);
    });
  });

  group('unregisterToken', () {
    test('usuwa token bieżącego urządzenia z dokumentu użytkownika', () async {
      when(() => messaging.getToken()).thenAnswer((_) async => 'token-1');
      await service.registerToken(uid);
      await firestore.collection(AppConstants.usersCollection).doc(uid).set({
        AppConstants.fcmTokensField: ['token-1', 'inne-urzadzenie'],
      });

      await service.unregisterToken(uid);

      expect(await tokensOf(uid), ['inne-urzadzenie']);
      verify(() => messaging.deleteToken()).called(1);
    });

    test('best-effort: nie rzuca, gdy pobranie tokenu zawiedzie', () async {
      when(() => messaging.getToken()).thenThrow(Exception('no firebase'));

      await expectLater(service.unregisterToken(uid), completes);
    });
  });
}
