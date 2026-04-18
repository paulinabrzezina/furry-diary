import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../auth/domain/user_model.dart';
import '../../products/domain/product_entry.dart';
import 'admin_repository.dart';

/// Wszyscy użytkownicy — dla panelu admina.
final allUsersProvider = StreamProvider<List<AppUser>>(
  (ref) => ref.watch(adminRepositoryProvider).watchAllUsers(),
);

/// Wszystkie preparaty — dla panelu admina.
final allProductsProvider = StreamProvider<List<ProductEntry>>(
  (ref) => ref.watch(adminRepositoryProvider).watchAllProducts(),
);

/// URL polityki prywatności — konfigurowalny przez admina.
final privacyPolicyUrlProvider = StreamProvider<String?>(
  (ref) => ref.watch(adminRepositoryProvider).watchPrivacyPolicyUrl(),
);

/// Minimalny wymagany versionCode — wymusza aktualizację aplikacji.
final minVersionCodeProvider = StreamProvider<int>(
  (ref) => ref.watch(adminRepositoryProvider).watchMinVersionCode(),
);
