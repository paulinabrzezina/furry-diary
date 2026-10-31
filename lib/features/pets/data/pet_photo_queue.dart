import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';

import '../../../core/constants/app_constants.dart';
import '../../../core/providers/auth_provider.dart';
import '../../../core/services/error_reporter.dart';
import '../../../core/services/storage_service.dart';
import '../../../core/utils/network_error.dart';

/// A pet photo waiting for upload. [file] is a name inside the queue
/// directory – the app's documents path may change between launches (iOS).
@immutable
class PendingPetPhoto {
  const PendingPetPhoto({
    required this.petId,
    required this.userId,
    required this.file,
  });

  final String petId;
  final String userId;
  final String file;

  Map<String, String> toJson() =>
      {'petId': petId, 'userId': userId, 'file': file};

  static PendingPetPhoto? fromJson(Object? json) {
    if (json is! Map) return null;
    final petId = json['petId'], userId = json['userId'], file = json['file'];
    if (petId is! String || userId is! String || file is! String) return null;
    return PendingPetPhoto(petId: petId, userId: userId, file: file);
  }
}

/// Pet photos picked in the pet form, uploaded in the background.
///
/// Storage has no offline queue (unlike Firestore), so a photo picked without
/// a connection used to fail the whole save. Now the pet is saved at once and
/// the photo waits here – copied into the app's documents and persisted in
/// SharedPreferences, so it survives an app restart – until it can be
/// uploaded; then the pet's `photoUrl` is set. Retries every [retryDelay]
/// while offline, every [slowRetryDelay] after other failures, and when the
/// app returns to the foreground.
///
/// State: pet id → local file of the current user's pending photos, which
/// the UI shows instead of the (old or missing) `photoUrl`.
final petPhotoQueueProvider =
    NotifierProvider<PetPhotoQueue, Map<String, String>>(PetPhotoQueue.new);

class PetPhotoQueue extends Notifier<Map<String, String>> {
  PetPhotoQueue({
    @visibleForTesting FirebaseFirestore? firestore,
    @visibleForTesting Future<Directory> Function()? documentsDirectory,
    @visibleForTesting BaseCacheManager Function()? imageCache,
    @visibleForTesting this.offlineRetryDelay = retryDelay,
    @visibleForTesting this.failureRetryDelay = slowRetryDelay,
  })  : _firestoreOverride = firestore,
        _documentsDirectory =
            documentsDirectory ?? getApplicationDocumentsDirectory,
        _imageCache = imageCache ?? DefaultCacheManager.new;

  static const _prefsKey = 'pending_pet_photos';
  static const retryDelay = Duration(seconds: 30);

  /// Retry delay after a non-network failure (e.g. an auth token that
  /// couldn't be refreshed) – rarer, so a stuck photo doesn't spam requests.
  static const slowRetryDelay = Duration(minutes: 5);

  /// [retryDelay] and [slowRetryDelay] of this queue (shorter in tests).
  final Duration offlineRetryDelay;
  final Duration failureRetryDelay;

  /// Pending photos of every user of this device, by pet id.
  final _items = <String, PendingPetPhoto>{};
  late final Future<void> _ready = _load();
  late Directory _dir;
  String? _uid;
  Timer? _retry;
  bool _running = false;

  /// [retryNow] was called during an upload run – e.g. a photo was queued
  /// that the run's list doesn't contain – so the run goes round once more.
  bool _again = false;

  final FirebaseFirestore? _firestoreOverride;
  final Future<Directory> Function() _documentsDirectory;
  final BaseCacheManager Function() _imageCache;

  // Lazy: Firebase isn't initialized when the notifier is created in tests.
  FirebaseFirestore get _firestore =>
      _firestoreOverride ?? FirebaseFirestore.instance;

  @override
  Map<String, String> build() {
    // Rebuilt on sign-in/out: only the signed-in user's photos are shown and
    // uploaded (the Storage path and rules are per user).
    _uid = ref.watch(authUserProvider).valueOrNull?.uid;
    ref.onDispose(() => _retry?.cancel());
    _ready.then((_) {
      _publish();
      retryNow();
    });
    return const {};
  }

  /// Queues [source] as the new photo of [petId] (replacing a pending one)
  /// and starts uploading it. Call after the pet has been written.
  Future<void> enqueue({
    required String petId,
    required String userId,
    required File source,
  }) async {
    await _ready;
    await _dir.create(recursive: true);
    final name = '${const Uuid().v4()}.jpg';
    await source.copy('${_dir.path}/$name');
    final previous = _items[petId];
    _items[petId] = PendingPetPhoto(petId: petId, userId: userId, file: name);
    await _save();
    if (previous != null) _deleteFile(previous);
    _publish();
    retryNow();
  }

  /// Forgets the pending photo of [petId] (the photo was removed in the form).
  Future<void> remove(String petId) async {
    await _ready;
    final item = _items.remove(petId);
    if (item == null) return;
    await _save();
    _deleteFile(item);
    _publish();
  }

  /// Tries to upload the pending photos now (e.g. the app came back to the
  /// foreground – the connection may be back).
  void retryNow() => unawaited(_drain());

  Future<void> _drain() async {
    await _ready;
    if (_running) {
      _again = true;
      return;
    }
    _running = true;
    _retry?.cancel();
    Duration? retryIn;
    try {
      // Repeats while photos were queued (or replaced) during the run – they
      // would otherwise wait for the next app resume. After a failure the
      // retry timer below covers them.
      do {
        _again = false;
        final mine = _items.values.where((i) => i.userId == _uid).toList();
        for (final item in mine) {
          try {
            await _upload(item);
          } catch (e, st) {
            // Kept in the queue either way – only a deleted pet or a removed
            // photo drops it. Storage reports a token it couldn't refresh
            // (offline, an expired session) as `unauthorized`, not as a
            // network error, so dropping on "other" errors lost photos picked
            // offline.
            if (isNetworkError(e)) {
              // Still offline – the other photos would fail the same way.
              debugPrint('pet photo upload deferred: $e');
              retryIn = offlineRetryDelay;
              break;
            }
            reportError(e, st, 'pet photo upload failed');
            retryIn ??= failureRetryDelay;
          }
        }
      } while (_again && retryIn == null);
    } finally {
      _running = false;
    }
    if (retryIn != null && _items.values.any((i) => i.userId == _uid)) {
      _retry = Timer(retryIn, retryNow);
    }
  }

  Future<void> _upload(PendingPetPhoto item) async {
    final doc = _firestore
        .collection(AppConstants.petsCollection)
        .doc(item.petId);
    // Includes this device's not-yet-synced writes, so a pet added offline
    // exists here; a pet deleted in the meantime doesn't need the photo.
    // The server answers a deleted pet (or one the user left) with
    // permission-denied, not "missing" – the rules read the pet's ownerIds.
    final DocumentSnapshot<Map<String, dynamic>> snap;
    try {
      snap = await doc.get();
    } on FirebaseException catch (e) {
      if (e.code == 'permission-denied' || e.code == 'not-found') {
        return _drop(item);
      }
      rethrow;
    }
    if (!snap.exists) return _drop(item);

    final file = File(_pathOf(item));
    final storage = ref.read(storageServiceProvider);
    final url =
        await storage.uploadPetPhoto(userId: item.userId, imageFile: file);
    if (!identical(_items[item.petId], item)) {
      // Replaced or removed in the form while uploading.
      await storage.deletePetPhoto(url);
      return;
    }
    // Seed the image cache with the local file – the photo doesn't flicker or
    // download again when the UI switches from the file to the URL.
    try {
      await _imageCache()
          .putFile(url, await file.readAsBytes(), fileExtension: 'jpg');
    } catch (_) {}
    if (!identical(_items[item.petId], item)) {
      await storage.deletePetPhoto(url);
      return;
    }
    // Not awaited: Firestore applies it locally at once and syncs it.
    doc.update({'photoUrl': url}).catchError((Object e, StackTrace st) {
      reportError(e, st, 'pet photo url save failed');
    });
    await _drop(item);
  }

  Future<void> _drop(PendingPetPhoto item) async {
    if (!identical(_items[item.petId], item)) return;
    _items.remove(item.petId);
    await _save();
    _deleteFile(item);
    _publish();
  }

  Future<void> _load() async {
    _dir = Directory('${(await _documentsDirectory()).path}/pending_pet_photos');
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_prefsKey);
      if (raw == null) return;
      for (final json in jsonDecode(raw) as List) {
        final item = PendingPetPhoto.fromJson(json);
        if (item != null && File(_pathOf(item)).existsSync()) {
          _items[item.petId] = item;
        }
      }
    } catch (e, st) {
      reportError(e, st, 'pending pet photos load failed');
    }
  }

  Future<void> _save() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
        _prefsKey, jsonEncode([for (final i in _items.values) i.toJson()]));
  }

  String _pathOf(PendingPetPhoto item) => '${_dir.path}/${item.file}';

  void _deleteFile(PendingPetPhoto item) =>
      File(_pathOf(item)).delete().ignore();

  void _publish() => state = {
        for (final i in _items.values)
          if (i.userId == _uid) i.petId: _pathOf(i),
      };
}
