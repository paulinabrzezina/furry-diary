import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../auth/domain/user_model.dart';
import '../../products/domain/product_entry.dart';
import 'admin_repository.dart';

/// All users – for the admin panel.
final allUsersProvider = StreamProvider<List<AppUser>>(
  (ref) => ref.watch(adminRepositoryProvider).watchAllUsers(),
);

/// All products – for the admin panel.
final allProductsProvider = StreamProvider<List<ProductEntry>>(
  (ref) => ref.watch(adminRepositoryProvider).watchAllProducts(),
);

/// Privacy policy URL – configurable by the admin.
final privacyPolicyUrlProvider = StreamProvider<String?>(
  (ref) => ref.watch(adminRepositoryProvider).watchPrivacyPolicyUrl(),
);

/// Minimum required versionCode – forces an app update.
final minVersionCodeProvider = StreamProvider<int>(
  (ref) => ref.watch(adminRepositoryProvider).watchMinVersionCode(),
);
