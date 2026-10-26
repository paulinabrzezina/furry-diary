import 'dart:async';
import 'dart:io';

import 'package:firebase_storage/firebase_storage.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../constants/app_constants.dart';

final storageServiceProvider = Provider<StorageService>(
  (ref) => StorageService.instance,
);

class StorageService {
  StorageService._();
  static final instance = StorageService._();

  final _storage = FirebaseStorage.instance;
  final _uuid = const Uuid();

  static const uploadTimeout = Duration(seconds: 30);

  /// Upload a pet photo. Returns the download URL.
  Future<String> uploadPetPhoto({
    required String userId,
    required File imageFile,
  }) async {
    final fileName = '${_uuid.v4()}.jpg';
    final ref = _storage.ref(
      '${AppConstants.petPhotosPath}/$userId/$fileName',
    );

    final uploadTask = ref.putFile(
      imageFile,
      SettableMetadata(contentType: 'image/jpeg'),
    );

    // Storage keeps retrying an upload for up to 10 minutes without a
    // connection (unlike Firestore it has no offline queue), which left the
    // pet form spinning. Give up after [uploadTimeout] and let the form report it.
    final TaskSnapshot snapshot;
    try {
      snapshot = await uploadTask.timeout(uploadTimeout);
    } on TimeoutException {
      await uploadTask.cancel();
      rethrow;
    }
    return snapshot.ref.getDownloadURL().timeout(uploadTimeout);
  }

  /// Delete a photo by URL.
  Future<void> deletePetPhoto(String photoUrl) async {
    try {
      final ref = _storage.refFromURL(photoUrl);
      await ref.delete();
    } catch (_) {
      // Ignore the error when the file no longer exists
    }
  }
}
