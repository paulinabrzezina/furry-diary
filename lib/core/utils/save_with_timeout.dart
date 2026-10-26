import 'dart:async';

import 'package:flutter/foundation.dart';

/// Waits for a Firestore write, but not forever.
///
/// Firestore applies a write to the local cache immediately and completes the
/// future only when the server acknowledges it. Without a connection (or when
/// the server doesn't answer) that never happens, and forms kept spinning
/// forever although the data was already saved on the device.
///
/// Returns `true` when the server confirmed the write, `false` when it is
/// still queued after [timeout] (it will sync later). Errors reported within
/// the timeout are rethrown; later ones are only logged.
///
/// Accepts writes of any result type (e.g. `addEvent` returns the event) –
/// `Future.timeout(onTimeout:)` would need a value of that type.
Future<bool> saveWithTimeout(
  Future<Object?> write, {
  Duration timeout = const Duration(seconds: 10),
}) async {
  final confirmed = write.then((_) => true);
  final result = await Future.any<bool>([
    confirmed,
    Future<bool>.delayed(timeout, () => false),
  ]);
  if (!result) {
    confirmed.catchError((Object e) {
      debugPrint('queued write failed: $e');
      return false;
    });
  }
  return result;
}
