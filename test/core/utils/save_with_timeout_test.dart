import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:furry_diary/core/utils/save_with_timeout.dart';

void main() {
  test('true when the server confirms in time', () async {
    expect(await saveWithTimeout(Future.value()), isTrue);
  });

  test('false (queued) when the server does not answer – no hang', () async {
    final never = Completer<void>().future;
    expect(
        await saveWithTimeout(never,
            timeout: const Duration(milliseconds: 50)),
        isFalse);
  });

  test('errors reported in time are rethrown (the form shows them)',
      () async {
    await expectLater(
        saveWithTimeout(Future.error(StateError('denied'))),
        throwsA(isA<StateError>()));
  });

  test('a late error after the timeout is swallowed, not unhandled',
      () async {
    final c = Completer<void>();
    expect(
        await saveWithTimeout(c.future,
            timeout: const Duration(milliseconds: 20)),
        isFalse);
    c.completeError(StateError('late'));
    await Future<void>.delayed(const Duration(milliseconds: 10));
  });

  test('works for writes that return a value (addEvent returns the event)',
      () async {
    expect(await saveWithTimeout(Future.value('event-1')), isTrue);
    final never = Completer<String>().future;
    expect(
        await saveWithTimeout(never,
            timeout: const Duration(milliseconds: 20)),
        isFalse);
  });
}
