import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:firebase_auth_mocks/firebase_auth_mocks.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart' as cm;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:furry_diary/core/constants/app_constants.dart';
import 'package:furry_diary/core/providers/auth_provider.dart';
import 'package:furry_diary/core/services/storage_service.dart';
import 'package:furry_diary/features/pets/data/pet_photo_queue.dart';
import 'package:mocktail/mocktail.dart';
import 'package:shared_preferences/shared_preferences.dart';

class MockStorageService extends Mock implements StorageService {}

class MockCacheManager extends Mock implements cm.BaseCacheManager {}

// ignore: subtype_of_sealed_class
class MockFirestore extends Mock implements FirebaseFirestore {}

// ignore: subtype_of_sealed_class
class MockCollection extends Mock
    implements CollectionReference<Map<String, dynamic>> {}

// ignore: subtype_of_sealed_class
class MockDocument extends Mock
    implements DocumentReference<Map<String, dynamic>> {}

/// Review tests: edge cases of the pet photo queue not covered by
/// test/features/pets/data/pet_photo_queue_test.dart.
void main() {
  const uid = 'user-1';
  const url = 'https://storage.test/photo.jpg';

  late FakeFirebaseFirestore firestore;
  late MockStorageService storage;
  late MockCacheManager cache;
  late Directory tmp;
  late File source;
  late ProviderContainer container;

  DocumentReference<Map<String, dynamic>> petDoc(String id) =>
      firestore.collection(AppConstants.petsCollection).doc(id);

  ProviderContainer createContainer({
    FirebaseFirestore? db,
    Duration failureRetry = PetPhotoQueue.slowRetryDelay,
  }) {
    final c = ProviderContainer(overrides: [
      authUserProvider.overrideWith((ref) => Stream.value(MockUser(uid: uid))),
      storageServiceProvider.overrideWithValue(storage),
      petPhotoQueueProvider.overrideWith(() => PetPhotoQueue(
            firestore: db ?? firestore,
            documentsDirectory: () async => tmp,
            imageCache: () => cache,
            failureRetryDelay: failureRetry,
          )),
    ]);
    c.listen(petPhotoQueueProvider, (_, __) {});
    return c;
  }

  PetPhotoQueue queueOf(ProviderContainer c) =>
      c.read(petPhotoQueueProvider.notifier);

  setUpAll(() {
    registerFallbackValue(File(''));
    registerFallbackValue(Uint8List(0));
    registerFallbackValue(<Object, Object?>{});
  });

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    firestore = FakeFirebaseFirestore();
    storage = MockStorageService();
    when(() => storage.deletePetPhoto(any())).thenAnswer((_) async {});
    cache = MockCacheManager();
    when(() => cache.putFile(any(), any(),
            fileExtension: any(named: 'fileExtension')))
        .thenAnswer((_) => Future.error(UnimplementedError()));
    tmp = await Directory.systemTemp.createTemp('pet_photo_queue_review');
    source = await File('${tmp.path}/picked.jpg').writeAsBytes([1, 2, 3]);
    await petDoc('pet-1').set({
      'name': 'pet-1',
      'ownerIds': [uid],
      'photoUrl': null,
    });
    container = createContainer();
  });

  tearDown(() async {
    container.dispose();
    await tmp.delete(recursive: true);
  });

  // Regression (was a bug): a deleted (or left) pet reads as permission-denied, not "missing"
  test(
      'drops the photo of a pet that was deleted on the server '
      '(the rules answer permission-denied, not exists == false)', () async {
    // Verified against the Firestore emulator with firestore.rules: getDoc of
    // a non-existent pets/{id} fails with permission-denied (the read rule
    // dereferences resource.data, and resource is null). The same happens
    // after the user left the pet.
    final doc = MockDocument();
    when(() => doc.get()).thenThrow(FirebaseException(
        plugin: 'cloud_firestore', code: 'permission-denied'));
    final pets = MockCollection();
    when(() => pets.doc(any())).thenReturn(doc);
    final db = MockFirestore();
    when(() => db.collection(any())).thenReturn(pets);

    container.dispose();
    container = createContainer(
        db: db, failureRetry: const Duration(milliseconds: 20));
    when(() => storage.uploadPetPhoto(
          userId: any(named: 'userId'),
          imageFile: any(named: 'imageFile'),
        )).thenAnswer((_) async => url);

    await queueOf(container)
        .enqueue(petId: 'gone-pet', userId: uid, source: source);
    await Future<void>.delayed(const Duration(milliseconds: 200));

    // Today it stays queued forever, retried (and reported to Crashlytics)
    // every 5 minutes and on every app resume.
    expect(container.read(petPhotoQueueProvider), isEmpty);
  });

  // Regression (was a bug): removing a photo in the edit form while its upload is running
  test(
      'a photo removed in the edit form while its upload is still running '
      'does not come back', () async {
    final upload = Completer<String>();
    when(() => storage.uploadPetPhoto(
          userId: any(named: 'userId'),
          imageFile: any(named: 'imageFile'),
        )).thenAnswer((_) => upload.future);

    await queueOf(container)
        .enqueue(petId: 'pet-1', userId: uid, source: source);
    await untilCalled(() => storage.uploadPetPhoto(
          userId: any(named: 'userId'),
          imageFile: any(named: 'imageFile'),
        ));

    // PetFormScreen._submit with the photo removed: photoQueue.remove() runs
    // before updatePet writes photoUrl: null (awaited up to 10 s); the upload
    // finishes while that write is pending.
    await queueOf(container).remove('pet-1');
    final write = petDoc('pet-1').update({'photoUrl': null});
    upload.complete(url);
    await write;
    await Future<void>.delayed(const Duration(milliseconds: 50));

    expect((await petDoc('pet-1').get()).data()!['photoUrl'], isNull);
    verify(() => storage.deletePetPhoto(url)).called(1);
  });

  test('a queued photo whose file disappeared does not survive a restart',
      () async {
    when(() => storage.uploadPetPhoto(
          userId: any(named: 'userId'),
          imageFile: any(named: 'imageFile'),
        )).thenThrow(
        FirebaseException(plugin: 'firebase_storage', code: 'unavailable'));
    await queueOf(container)
        .enqueue(petId: 'pet-1', userId: uid, source: source);
    final pending = container.read(petPhotoQueueProvider)['pet-1']!;
    container.dispose();

    await File(pending).delete();
    container = createContainer();
    await Future<void>.delayed(const Duration(milliseconds: 50));

    expect(container.read(petPhotoQueueProvider), isEmpty);
  });
}
