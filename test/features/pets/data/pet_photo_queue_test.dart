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

void main() {
  const uid = 'user-1';
  const url = 'https://storage.test/photo.jpg';

  late FakeFirebaseFirestore firestore;
  late MockStorageService storage;
  late MockCacheManager cache;
  late Directory tmp;
  late File source;
  late ProviderContainer container;

  // ── helpers ────────────────────────────────────────────────────────────────

  Future<void> seedPet(String id) =>
      firestore.collection(AppConstants.petsCollection).doc(id).set({
        'name': id,
        'ownerIds': [uid]
      });

  Future<String?> photoUrlOf(String id) async =>
      (await firestore.collection(AppConstants.petsCollection).doc(id).get())
          .data()?['photoUrl'] as String?;

  /// A queue as the app creates it; a second container sharing the same
  /// SharedPreferences and directory simulates an app restart.
  ProviderContainer createContainer({
    FirebaseFirestore? db,
    Duration offlineRetry = PetPhotoQueue.retryDelay,
    Duration failureRetry = PetPhotoQueue.slowRetryDelay,
  }) {
    final c = ProviderContainer(overrides: [
      authUserProvider.overrideWith((ref) => Stream.value(MockUser(uid: uid))),
      storageServiceProvider.overrideWithValue(storage),
      petPhotoQueueProvider.overrideWith(() => PetPhotoQueue(
            firestore: db ?? firestore,
            documentsDirectory: () async => tmp,
            imageCache: () => cache,
            offlineRetryDelay: offlineRetry,
            failureRetryDelay: failureRetry,
          )),
    ]);
    // Kept alive like in app.dart.
    c.listen(petPhotoQueueProvider, (_, __) {});
    return c;
  }

  PetPhotoQueue queueOf(ProviderContainer c) =>
      c.read(petPhotoQueueProvider.notifier);

  /// Waits for real async work (file copies, uploads) to reach [done].
  Future<void> waitFor(FutureOr<bool> Function() done) async {
    for (var i = 0; i < 200; i++) {
      if (await done()) return;
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    fail('condition not reached');
  }

  void uploadReturns(String result) => when(() => storage.uploadPetPhoto(
        userId: any(named: 'userId'),
        imageFile: any(named: 'imageFile'),
      )).thenAnswer((_) async => result);

  void uploadThrows(Object error) => when(() => storage.uploadPetPhoto(
        userId: any(named: 'userId'),
        imageFile: any(named: 'imageFile'),
      )).thenThrow(error);

  Future<void> enqueue(String petId, {ProviderContainer? c}) =>
      queueOf(c ?? container)
          .enqueue(petId: petId, userId: uid, source: source);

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
        // The queue ignores cache errors; the returned file isn't used.
        .thenAnswer((_) => Future.error(UnimplementedError()));
    tmp = await Directory.systemTemp.createTemp('pet_photo_queue_test');
    source = await File('${tmp.path}/picked.jpg').writeAsBytes([1, 2, 3]);
    await seedPet('pet-1');
    container = createContainer();
  });

  tearDown(() async {
    container.dispose();
    await tmp.delete(recursive: true);
  });

  // ── tests ──────────────────────────────────────────────────────────────────

  test('uploads a queued photo and sets the pet photoUrl', () async {
    uploadReturns(url);

    await enqueue('pet-1');

    await waitFor(() async => await photoUrlOf('pet-1') == url);
    await waitFor(() => container.read(petPhotoQueueProvider).isEmpty);
    verify(() => storage.uploadPetPhoto(
          userId: uid,
          imageFile: any(named: 'imageFile'),
        )).called(1);
  });

  test('shows the pending photo until it is uploaded', () async {
    final upload = Completer<String>();
    when(() => storage.uploadPetPhoto(
          userId: any(named: 'userId'),
          imageFile: any(named: 'imageFile'),
        )).thenAnswer((_) => upload.future);

    await enqueue('pet-1');

    final pending = container.read(petPhotoQueueProvider)['pet-1'];
    expect(pending, isNotNull);
    expect(File(pending!).existsSync(), isTrue);

    upload.complete(url);
    await waitFor(() => container.read(petPhotoQueueProvider).isEmpty);
    // The local copy is cleaned up after the upload.
    await waitFor(() => !File(pending).existsSync());
  });

  test('keeps the photo when offline and uploads it on retry', () async {
    uploadThrows(FirebaseException(
        plugin: 'firebase_storage', code: 'retry-limit-exceeded'));

    await enqueue('pet-1');
    await untilCalled(() => storage.uploadPetPhoto(
          userId: any(named: 'userId'),
          imageFile: any(named: 'imageFile'),
        ));
    await Future<void>.delayed(const Duration(milliseconds: 50));

    expect(container.read(petPhotoQueueProvider), contains('pet-1'));
    expect(await photoUrlOf('pet-1'), isNull);

    // Back online (e.g. the app returns to the foreground).
    uploadReturns(url);
    queueOf(container).retryNow();

    await waitFor(() async => await photoUrlOf('pet-1') == url);
    expect(container.read(petPhotoQueueProvider), isEmpty);
  });

  test('keeps the photo after a non-network failure too', () async {
    uploadThrows(
        FirebaseException(plugin: 'firebase_storage', code: 'unauthorized'));

    await enqueue('pet-1');
    await untilCalled(() => storage.uploadPetPhoto(
          userId: any(named: 'userId'),
          imageFile: any(named: 'imageFile'),
        ));
    await Future<void>.delayed(const Duration(milliseconds: 50));

    expect(container.read(petPhotoQueueProvider), contains('pet-1'));
  });

  test('drops the photo of a pet deleted in the meantime', () async {
    uploadReturns(url);

    await enqueue('deleted-pet');

    await waitFor(() => container.read(petPhotoQueueProvider).isEmpty);
    verifyNever(() => storage.uploadPetPhoto(
          userId: any(named: 'userId'),
          imageFile: any(named: 'imageFile'),
        ));
  });

  test('uploads a photo queued while another upload is running', () async {
    await seedPet('pet-2');
    final first = Completer<String>();
    var calls = 0;
    when(() => storage.uploadPetPhoto(
          userId: any(named: 'userId'),
          imageFile: any(named: 'imageFile'),
        )).thenAnswer((_) => ++calls == 1 ? first.future : Future.value(url));

    await enqueue('pet-1');
    await untilCalled(() => storage.uploadPetPhoto(
          userId: any(named: 'userId'),
          imageFile: any(named: 'imageFile'),
        ));
    // Queued while pet-1 is still uploading.
    await enqueue('pet-2');
    first.complete(url);

    // No retryNow / app resume needed.
    await waitFor(() async => await photoUrlOf('pet-2') == url);
    await waitFor(() => container.read(petPhotoQueueProvider).isEmpty);
    expect(await photoUrlOf('pet-1'), url);
  });

  test('a photo replaced during its upload is not saved', () async {
    final first = Completer<String>();
    var calls = 0;
    when(() => storage.uploadPetPhoto(
              userId: any(named: 'userId'),
              imageFile: any(named: 'imageFile'),
            ))
        .thenAnswer((_) => ++calls == 1
            ? first.future
            : Future.value('https://storage.test/new.jpg'));

    await enqueue('pet-1');
    await untilCalled(() => storage.uploadPetPhoto(
          userId: any(named: 'userId'),
          imageFile: any(named: 'imageFile'),
        ));
    await enqueue('pet-1'); // a newer photo picked in the form
    first.complete('https://storage.test/old.jpg');

    await waitFor(() async =>
        await photoUrlOf('pet-1') == 'https://storage.test/new.jpg');
    verify(() => storage.deletePetPhoto('https://storage.test/old.jpg'))
        .called(1);
  });

  test('a removed photo is forgotten and never uploaded', () async {
    uploadThrows(FirebaseException(
        plugin: 'firebase_storage', code: 'retry-limit-exceeded'));
    await enqueue('pet-1');

    await queueOf(container).remove('pet-1');

    expect(container.read(petPhotoQueueProvider), isEmpty);
    uploadReturns(url);
    queueOf(container).retryNow();
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(await photoUrlOf('pet-1'), isNull);
  });

  test('a pending photo survives an app restart', () async {
    uploadThrows(FirebaseException(
        plugin: 'firebase_storage', code: 'retry-limit-exceeded'));
    await enqueue('pet-1');
    container.dispose();

    uploadReturns(url);
    container = createContainer();

    await waitFor(() async => await photoUrlOf('pet-1') == url);
    expect(container.read(petPhotoQueueProvider), isEmpty);
  });

  // ── offline ────────────────────────────────────────────────────────────────

  group('offline', () {
    const offline = Duration(milliseconds: 50);

    test('retries by itself once the connection is back', () async {
      container.dispose();
      container = createContainer(offlineRetry: offline);
      var online = false;
      when(() => storage.uploadPetPhoto(
                userId: any(named: 'userId'),
                imageFile: any(named: 'imageFile'),
              ))
          .thenAnswer((_) async => online
              ? url
              : throw FirebaseException(
                  plugin: 'firebase_storage', code: 'retry-limit-exceeded'));

      await enqueue('pet-1');
      await Future<void>.delayed(offline * 3);
      expect(container.read(petPhotoQueueProvider), contains('pet-1'));
      expect(await photoUrlOf('pet-1'), isNull);

      online = true; // no retryNow / app resume – the retry timer does it

      await waitFor(() async => await photoUrlOf('pet-1') == url);
      expect(container.read(petPhotoQueueProvider), isEmpty);
    });

    test('an upload timeout counts as offline', () async {
      container.dispose();
      container = createContainer(offlineRetry: offline);
      var calls = 0;
      when(() => storage.uploadPetPhoto(
                userId: any(named: 'userId'),
                imageFile: any(named: 'imageFile'),
              ))
          .thenAnswer((_) async =>
              ++calls == 1 ? throw TimeoutException('upload') : url);

      await enqueue('pet-1');

      await waitFor(() async => await photoUrlOf('pet-1') == url);
      expect(calls, 2);
    });

    test('one failed upload stops the run – the rest wait too', () async {
      await seedPet('pet-2');
      uploadThrows(FirebaseException(
          plugin: 'firebase_storage', code: 'retry-limit-exceeded'));
      await enqueue('pet-1');
      await enqueue('pet-2');
      await Future<void>.delayed(const Duration(milliseconds: 50));
      container.dispose();
      clearInteractions(storage);

      // After a restart, still offline: one attempt, not one per photo.
      container = createContainer();
      await untilCalled(() => storage.uploadPetPhoto(
            userId: any(named: 'userId'),
            imageFile: any(named: 'imageFile'),
          ));
      await Future<void>.delayed(const Duration(milliseconds: 50));
      verify(() => storage.uploadPetPhoto(
            userId: any(named: 'userId'),
            imageFile: any(named: 'imageFile'),
          )).called(1);
      expect(container.read(petPhotoQueueProvider).keys,
          containsAll(['pet-1', 'pet-2']));

      uploadReturns(url);
      queueOf(container).retryNow();

      await waitFor(() => container.read(petPhotoQueueProvider).isEmpty);
      expect(await photoUrlOf('pet-1'), url);
      expect(await photoUrlOf('pet-2'), url);
    });

    test('keeps the photo when Firestore is unreachable too', () async {
      var online = false;
      final real =
          firestore.collection(AppConstants.petsCollection).doc('pet-1');
      final doc = MockDocument();
      when(() => doc.get()).thenAnswer((_) async => online
          ? await real.get()
          : throw FirebaseException(
              plugin: 'cloud_firestore', code: 'unavailable'));
      when(() => doc.update(any())).thenAnswer((i) =>
          real.update(i.positionalArguments.first as Map<Object, Object?>));
      final pets = MockCollection();
      when(() => pets.doc(any())).thenReturn(doc);
      final db = MockFirestore();
      when(() => db.collection(any())).thenReturn(pets);

      container.dispose();
      container = createContainer(db: db, offlineRetry: offline);
      uploadReturns(url);

      await enqueue('pet-1');
      await Future<void>.delayed(offline * 3);
      // The pet isn't known locally and can't be checked – nothing uploaded.
      verifyNever(() => storage.uploadPetPhoto(
            userId: any(named: 'userId'),
            imageFile: any(named: 'imageFile'),
          ));
      expect(container.read(petPhotoQueueProvider), contains('pet-1'));

      online = true;

      await waitFor(() async => await photoUrlOf('pet-1') == url);
      expect(container.read(petPhotoQueueProvider), isEmpty);
    });

    test('other failures retry on the slow schedule, not the offline one',
        () async {
      container.dispose();
      container = createContainer(
          offlineRetry: offline, failureRetry: const Duration(hours: 1));
      uploadThrows(
          FirebaseException(plugin: 'firebase_storage', code: 'unauthorized'));

      await enqueue('pet-1');
      await Future<void>.delayed(offline * 4);

      verify(() => storage.uploadPetPhoto(
            userId: any(named: 'userId'),
            imageFile: any(named: 'imageFile'),
          )).called(1);
      expect(container.read(petPhotoQueueProvider), contains('pet-1'));
    });
  });
}
