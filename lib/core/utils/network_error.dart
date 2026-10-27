import 'dart:async';
import 'dart:io';

import 'package:firebase_core/firebase_core.dart';

import '../../l10n/app_localizations.dart';

/// Error codes Firebase uses when the server can't be reached.
const _networkCodes = {
  'unavailable',
  'network-request-failed',
  'deadline-exceeded',
  'retry-limit-exceeded',
};

/// Native connection failures that the plugins pass on under a generic code
/// (`unknown`, `internal-error`) – e.g. Auth against an unreachable emulator.
final _networkMessage = RegExp(
  r'failed to connect|unable to resolve host|network error|network is unreachable|timed? ?out',
  caseSensitive: false,
);

/// Whether [error] means the device couldn't reach the server (offline or a
/// flaky connection) rather than a bug or a rejected request.
///
/// Covers Firestore, Storage, Functions and Auth – all their exceptions are
/// [FirebaseException]s.
bool isNetworkError(Object error) =>
    error is TimeoutException ||
    error is SocketException ||
    (error is FirebaseException &&
        (_networkCodes.contains(error.code) ||
            _networkMessage.hasMatch(error.message ?? '')));

/// Message for a failed action: "no connection" for network errors, the
/// generic error otherwise.
String errorMessage(AppLocalizations l10n, Object error) =>
    isNetworkError(error) ? l10n.commonNoConnection : l10n.commonError;
