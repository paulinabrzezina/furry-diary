import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_crashlytics/firebase_crashlytics.dart';
import 'package:flutter/foundation.dart';

import '../utils/network_error.dart';

/// Logs a caught error and sends it to Crashlytics as a non-fatal issue.
///
/// Use it in `catch` blocks that end with a generic error message for the
/// user – otherwise the real cause stays only in the device's logcat.
/// Network errors (offline) are only logged – they are not app bugs.
/// [reason] is a short English description of what failed (shown in the
/// Crashlytics console). Never throws, also in tests without Firebase.
void reportError(Object error, StackTrace stack, String reason) {
  debugPrint('$reason: $error');
  try {
    if (Firebase.apps.isEmpty || isNetworkError(error)) return;
    FirebaseCrashlytics.instance
        .recordError(error, stack, reason: reason)
        .catchError((_) {});
  } catch (_) {}
}
