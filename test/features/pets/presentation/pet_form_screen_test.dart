import 'dart:async';
import 'dart:io';

import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:firebase_auth_mocks/firebase_auth_mocks.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:furry_diary/core/constants/app_constants.dart';
import 'package:furry_diary/features/auth/data/auth_repository.dart';
import 'package:furry_diary/features/pets/data/pet_photo_queue.dart';
import 'package:furry_diary/features/pets/data/pet_repository.dart';
import 'package:furry_diary/features/pets/domain/pet_model.dart';
import 'package:furry_diary/features/pets/domain/pet_sex.dart';
import 'package:furry_diary/features/pets/domain/pet_species.dart';
import 'package:furry_diary/features/pets/presentation/pet_form_screen.dart';
import 'package:furry_diary/l10n/app_localizations.dart';
import 'package:go_router/go_router.dart';
import 'package:image_cropper_platform_interface/image_cropper_platform_interface.dart';
import 'package:image_picker_platform_interface/image_picker_platform_interface.dart';
import 'package:mocktail/mocktail.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';

import '../../../helpers/widget_test_helpers.dart';

/// Firestore without a connection: writes land in the local cache at once,
/// but their futures never complete (the server never acknowledges them).
class OfflinePetRepository extends PetRepository {
  OfflinePetRepository({super.firestore, super.auth});

  final _neverAcknowledged = Completer<Never>();

  @override
  Future<Pet> addPet({
    String? id,
    required String name,
    required PetSpecies species,
    String? photoUrl,
    DateTime? birthDate,
    PetSex? sex,
    String? breed,
    String? color,
    String? coatType,
    String? distinguishingMarks,
    String? chipNumber,
    String? registryLink,
    Map<String, dynamic> extraFields = const {},
  }) {
    unawaited(super.addPet(
      id: id,
      name: name,
      species: species,
      photoUrl: photoUrl,
      birthDate: birthDate,
      sex: sex,
      breed: breed,
      color: color,
      coatType: coatType,
      distinguishingMarks: distinguishingMarks,
      chipNumber: chipNumber,
      registryLink: registryLink,
      extraFields: extraFields,
    ));
    return _neverAcknowledged.future;
  }

  @override
  Future<void> updatePet(Pet pet, {Pet? original}) {
    unawaited(super.updatePet(pet, original: original));
    return _neverAcknowledged.future;
  }
}

/// Returns [path] as the picked (and then cropped) photo.
class FakeImagePicker extends ImagePickerPlatform
    with MockPlatformInterfaceMixin {
  FakeImagePicker(this.path);
  final String path;

  @override
  Future<XFile?> getImageFromSource({
    required ImageSource source,
    ImagePickerOptions options = const ImagePickerOptions(),
  }) async =>
      XFile(path);
}

class FakeImageCropper extends ImageCropperPlatform
    with MockPlatformInterfaceMixin {
  @override
  Future<CroppedFile?> cropImage({
    required String sourcePath,
    int? maxWidth,
    int? maxHeight,
    CropAspectRatio? aspectRatio,
    ImageCompressFormat compressFormat = ImageCompressFormat.jpg,
    int compressQuality = 90,
    List<PlatformUiSettings>? uiSettings,
  }) async =>
      CroppedFile(sourcePath);
}

/// A photo queue that records what was queued, or fails like a file copy
/// that couldn't be made.
class FakePhotoQueue extends PetPhotoQueue {
  FakePhotoQueue({this.fail = false});
  final bool fail;
  final queued = <String>[];

  @override
  Map<String, String> build() => const {};

  @override
  Future<void> enqueue({
    required String petId,
    required String userId,
    required File source,
  }) async {
    if (fail) throw const FileSystemException('No space left on device');
    queued.add(petId);
  }
}

void main() {
  const uid = 'user-1';

  late FakeFirebaseFirestore firestore;
  late MockFirebaseAuth auth;
  late PetRepository repo;
  late MockAuthRepository authRepo;
  late Directory tmp;

  void goOffline() =>
      repo = OfflinePetRepository(firestore: firestore, auth: auth);

  setUp(() async {
    firestore = FakeFirebaseFirestore();
    auth = MockFirebaseAuth(signedIn: true, mockUser: MockUser(uid: uid));
    repo = PetRepository(firestore: firestore, auth: auth);
    authRepo = MockAuthRepository();
    when(() => authRepo.currentUser).thenReturn(auth.currentUser);

    tmp = await Directory.systemTemp.createTemp('pet_form_test');
    // A real 1×1 PNG, so the preview decodes.
    final photo = File('${tmp.path}/photo.png')
      ..writeAsBytesSync(const [
        0x89,
        0x50,
        0x4E,
        0x47,
        0x0D,
        0x0A,
        0x1A,
        0x0A,
        0x00,
        0x00,
        0x00,
        0x0D,
        0x49,
        0x48,
        0x44,
        0x52,
        0x00,
        0x00,
        0x00,
        0x01,
        0x00,
        0x00,
        0x00,
        0x01,
        0x08,
        0x06,
        0x00,
        0x00,
        0x00,
        0x1F,
        0x15,
        0xC4,
        0x89,
        0x00,
        0x00,
        0x00,
        0x0D,
        0x49,
        0x44,
        0x41,
        0x54,
        0x78,
        0x9C,
        0x63,
        0x00,
        0x01,
        0x00,
        0x00,
        0x05,
        0x00,
        0x01,
        0x0D,
        0x0A,
        0x2D,
        0xB4,
        0x00,
        0x00,
        0x00,
        0x00,
        0x49,
        0x45,
        0x4E,
        0x44,
        0xAE,
        0x42,
        0x60,
        0x82,
      ]);
    ImagePickerPlatform.instance = FakeImagePicker(photo.path);
    ImageCropperPlatform.instance = FakeImageCropper();
  });

  // Windows may still hold the previewed photo open – leftovers in the temp
  // dir are harmless.
  tearDown(() => tmp.delete(recursive: true).then((_) {}, onError: (_) {}));

  Future<List<String>> petIds() async =>
      (await firestore.collection(AppConstants.petsCollection).get())
          .docs
          .map((d) => d.id)
          .toList();

  /// Opens the pet form (add, or edit with [editPetId]) on top of a home
  /// screen, so closing it is observable.
  Future<void> openForm(
    WidgetTester tester,
    FakePhotoQueue queue, {
    String? editPetId,
  }) async {
    final router = GoRouter(routes: [
      GoRoute(
        path: '/',
        builder: (context, _) => Scaffold(
          body: TextButton(
            onPressed: () => context.push('/form'),
            child: const Text('home'),
          ),
        ),
      ),
      GoRoute(
        path: '/form',
        builder: (_, __) => PetFormScreen(petId: editPetId),
      ),
    ]);
    await tester.pumpWidget(ProviderScope(
      overrides: [
        petRepositoryProvider.overrideWithValue(repo),
        authRepositoryProvider.overrideWithValue(authRepo),
        petPhotoQueueProvider.overrideWith(() => queue),
      ],
      child: MaterialApp.router(
        routerConfig: router,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        locale: const Locale('en'),
      ),
    ));
    await tester.tap(find.text('home'));
    await tester.pumpAndSettle();
    // Real async: an edited pet streams in from the fake Firestore.
    await tester
        .runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pumpAndSettle();
  }

  /// Fills in the name, optionally picks a photo, and taps Save. [offline]:
  /// waits out saveWithTimeout's 10 s – when the form stops waiting for the
  /// server. Ends while the resulting snack bar is still on screen.
  Future<void> fillAndSave(
    WidgetTester tester, {
    bool withPhoto = true,
    bool offline = false,
  }) async {
    await tester.enterText(find.byType(TextFormField).first, 'Mruczek');
    if (withPhoto) {
      await tester.tap(find.text('Gallery'));
      await tester.runAsync(() => Future<void>.delayed(Duration.zero));
      await tester.pumpAndSettle();
    }
    // The form is a lazy ListView – the button isn't built until scrolled to.
    await tester.scrollUntilVisible(find.text('Save'), 300,
        scrollable: find.byType(Scrollable).first);
    await tester.tap(find.text('Save'));
    // Real async: the fake Firestore write and the queue.
    await tester
        .runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    // No pumpAndSettle: the save spinner never settles while offline, and it
    // would also run the snack bar's 4 s timer out.
    if (offline) await tester.pump(const Duration(seconds: 10));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500)); // pop + snack bar
  }

  /// Lets pending timers (saveWithTimeout, the snack bar) expire, so none is
  /// left when the test ends.
  Future<void> flushTimers(WidgetTester tester) =>
      tester.pump(const Duration(seconds: 15));

  Finder snackBarText(String text) =>
      find.descendant(of: find.byType(SnackBar), matching: find.text(text));

  testWidgets('a photo that fails to queue does not block adding the pet',
      (tester) async {
    final queue = FakePhotoQueue(fail: true);
    await openForm(tester, queue);

    await fillAndSave(tester);

    expect(await tester.runAsync(petIds), hasLength(1));
    // The form is closed (no retry that could add a duplicate)…
    expect(find.byType(PetFormScreen), findsNothing);
    expect(find.text('home'), findsOneWidget);
    // …and the user is told the photo is missing.
    expect(
      find.text("Saved, but the photo couldn't be added. "
          'Please try adding it again.'),
      findsOneWidget,
    );
    await flushTimers(tester);
  });

  testWidgets('a picked photo is queued for the newly added pet',
      (tester) async {
    final queue = FakePhotoQueue();
    await openForm(tester, queue);

    await fillAndSave(tester);

    final ids = (await tester.runAsync(petIds))!;
    expect(ids, hasLength(1));
    expect(queue.queued, ids);
    expect(find.byType(PetFormScreen), findsNothing);
    expect(find.byType(SnackBar), findsNothing);
    await flushTimers(tester);
  });

  testWidgets('a pet without a photo is added and nothing is queued',
      (tester) async {
    final queue = FakePhotoQueue();
    await openForm(tester, queue);

    await fillAndSave(tester, withPhoto: false);

    expect(await tester.runAsync(petIds), hasLength(1));
    expect(queue.queued, isEmpty);
    expect(find.byType(PetFormScreen), findsNothing);
    await flushTimers(tester);
  });

  // ── offline ────────────────────────────────────────────────────────────────

  group('offline', () {
    testWidgets('a new pet with a photo is saved locally and the photo queued',
        (tester) async {
      goOffline();
      final queue = FakePhotoQueue();
      await openForm(tester, queue);

      await fillAndSave(tester, offline: true);

      // In the local cache – syncs when the connection is back.
      final ids = (await tester.runAsync(petIds))!;
      expect(ids, hasLength(1));
      expect(queue.queued, ids);
      // The form doesn't spin forever and says what will happen.
      expect(find.byType(PetFormScreen), findsNothing);
      expect(
        snackBarText(
            "Saved. The photo will be uploaded when you're back online."),
        findsOneWidget,
      );
      await flushTimers(tester);
    });

    testWidgets('a new pet without a photo is saved locally', (tester) async {
      goOffline();
      final queue = FakePhotoQueue();
      await openForm(tester, queue);

      await fillAndSave(tester, withPhoto: false, offline: true);

      expect(await tester.runAsync(petIds), hasLength(1));
      expect(queue.queued, isEmpty);
      expect(find.byType(PetFormScreen), findsNothing);
      expect(
        snackBarText('Saved on this device – syncing with the server.'),
        findsOneWidget,
      );
      await flushTimers(tester);
    });

    testWidgets('a photo that fails to queue still leaves the pet saved',
        (tester) async {
      goOffline();
      final queue = FakePhotoQueue(fail: true);
      await openForm(tester, queue);

      await fillAndSave(tester, offline: true);

      expect(await tester.runAsync(petIds), hasLength(1));
      expect(find.byType(PetFormScreen), findsNothing);
      // The missing photo matters more than the pending sync.
      expect(
        snackBarText("Saved, but the photo couldn't be added. "
            'Please try adding it again.'),
        findsOneWidget,
      );
      await flushTimers(tester);
    });

    testWidgets('editing a pet: changes saved locally, new photo queued',
        (tester) async {
      await repo.addPet(id: 'pet-1', name: 'Burek', species: PetSpecies.dog);
      goOffline();
      final queue = FakePhotoQueue();
      await openForm(tester, queue, editPetId: 'pet-1');

      await fillAndSave(tester, offline: true);

      final pet = (await tester.runAsync(() => firestore
          .collection(AppConstants.petsCollection)
          .doc('pet-1')
          .get()))!;
      expect(pet.data()?['name'], 'Mruczek');
      expect(await tester.runAsync(petIds), ['pet-1']);
      expect(queue.queued, ['pet-1']);
      expect(find.byType(PetFormScreen), findsNothing);
      expect(
        snackBarText(
            "Saved. The photo will be uploaded when you're back online."),
        findsOneWidget,
      );
      await flushTimers(tester);
    });
  });
}
