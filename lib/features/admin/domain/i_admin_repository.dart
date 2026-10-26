import '../../auth/domain/user_model.dart';
import '../../auth/domain/user_role.dart';
import '../../events/domain/event_type.dart';
import '../../products/domain/product_entry.dart';

abstract class IAdminRepository {
  Stream<List<AppUser>> watchAllUsers();
  Future<void> setUserRole(String uid, UserRole role);
  Future<void> deleteUser(String uid);

  Stream<List<ProductEntry>> watchAllProducts();
  Future<void> addProduct({
    required String name,
    required EventType type,
    String? disease,
  });
  Future<void> updateProduct(ProductEntry product);
  Future<void> deleteProduct(String id);

  Stream<String?> watchPrivacyPolicyUrl();
  Future<void> setPrivacyPolicyUrl(String url);

  Stream<int> watchMinVersionCode();
  Future<void> setMinVersionCode(int versionCode);
}
