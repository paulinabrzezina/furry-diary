import 'dart:async';
import 'dart:io';

import 'package:firebase_core/firebase_core.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:furry_diary/core/utils/network_error.dart';

void main() {
  FirebaseException fe(String code, [String? message]) =>
      FirebaseException(plugin: 'test', code: code, message: message);

  test('connection codes and exceptions are network errors', () {
    expect(isNetworkError(TimeoutException('x')), isTrue);
    expect(isNetworkError(const SocketException('x')), isTrue);
    expect(isNetworkError(fe('unavailable')), isTrue);
    expect(isNetworkError(fe('network-request-failed')), isTrue);
  });

  test('generic codes count only with a connection message', () {
    expect(
        isNetworkError(fe('unknown',
            'An internal error has occurred. [ Failed to connect to /10.0.2.2:9099 ]')),
        isTrue);
    expect(isNetworkError(fe('unknown', 'Something else')), isFalse);
  });

  test('rejected requests are not network errors', () {
    expect(isNetworkError(fe('permission-denied')), isFalse);
    expect(isNetworkError(fe('wrong-password')), isFalse);
    expect(isNetworkError(StateError('x')), isFalse);
  });
}
