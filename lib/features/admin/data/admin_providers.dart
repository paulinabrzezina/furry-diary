import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/providers/auth_provider.dart';
import '../../auth/domain/user_model.dart';
import '../../products/domain/product_entry.dart';
import 'admin_repository.dart';

/// Uid of the signed-in user. The rules let only signed-in users read these
/// collections: a listener started while signed out fails with
/// permission-denied and is never retried, and sign-out ends listeners too –
/// so the providers below re-subscribe whenever the user changes.
final _uidProvider = Provider<String?>(
  (ref) => ref.watch(authUserProvider.select((a) => a.valueOrNull?.uid)),
);

/// All users – for the admin panel.
final allUsersProvider = StreamProvider<List<AppUser>>((ref) {
  if (ref.watch(_uidProvider) == null) return Stream.value(const []);
  return ref.watch(adminRepositoryProvider).watchAllUsers();
});

/// All products – for the admin panel.
final allProductsProvider = StreamProvider<List<ProductEntry>>((ref) {
  if (ref.watch(_uidProvider) == null) return Stream.value(const []);
  return ref.watch(adminRepositoryProvider).watchAllProducts();
});

/// Privacy policy URL – configurable by the admin.
final privacyPolicyUrlProvider = StreamProvider<String?>((ref) {
  if (ref.watch(_uidProvider) == null) return Stream.value(null);
  return ref.watch(adminRepositoryProvider).watchPrivacyPolicyUrl();
});

/// Minimum required versionCode – forces an app update. 0 (no gate) while
/// signed out: /config is readable only when signed in.
final minVersionCodeProvider = StreamProvider<int>((ref) {
  if (ref.watch(_uidProvider) == null) return Stream.value(0);
  return ref.watch(adminRepositoryProvider).watchMinVersionCode();
});
