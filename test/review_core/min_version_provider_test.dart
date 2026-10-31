// Review test: the forced-update gate must start working after a sign-in.
import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_auth_mocks/firebase_auth_mocks.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'package:furry_diary/core/providers/auth_provider.dart';
import 'package:furry_diary/features/admin/data/admin_providers.dart';
import 'package:furry_diary/features/admin/data/admin_repository.dart';

class _MockAdminRepository extends Mock implements AdminRepository {}

void main() {
  // /config is readable only when signed in: a listener started signed out
  // got permission-denied and was never retried, so the "Update required"
  // gate stayed off until the app was restarted.
  test('minVersionCode is re-read after signing in', () async {
    final auth = StreamController<User?>.broadcast();
    final repo = _MockAdminRepository();
    when(() => repo.watchMinVersionCode()).thenAnswer((_) {
      return Stream<int>.value(42);
    });

    final container = ProviderContainer(overrides: [
      authUserProvider.overrideWith((ref) => auth.stream),
      adminRepositoryProvider.overrideWithValue(repo),
    ]);
    addTearDown(container.dispose);
    container.listen(minVersionCodeProvider, (_, __) {},
        fireImmediately: true);

    auth.add(null); // the app starts signed out – no gate, no read
    await pumpEventQueue();
    expect(container.read(minVersionCodeProvider).valueOrNull, 0);
    verifyNever(() => repo.watchMinVersionCode());

    auth.add(MockUser(uid: 'u1')); // the user signs in
    await pumpEventQueue();

    expect(container.read(minVersionCodeProvider).valueOrNull, 42);
  });
}
