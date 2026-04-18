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

  /// Wgraj zdjęcie zwierzaka. Zwraca URL pobierania.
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

    final snapshot = await uploadTask;
    return snapshot.ref.getDownloadURL();
  }

  /// Usuń zdjęcie po URL.
  Future<void> deletePetPhoto(String photoUrl) async {
    try {
      final ref = _storage.refFromURL(photoUrl);
      await ref.delete();
    } catch (_) {
      // Ignoruj błąd gdy plik już nie istnieje
    }
  }
}
