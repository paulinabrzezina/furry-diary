import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/constants/app_constants.dart';
import '../../auth/data/user_repository.dart';
import '../../auth/domain/user_model.dart';
import '../../auth/domain/user_role.dart';
import '../../events/domain/event_type.dart';
import '../../products/data/product_repository.dart';
import '../../products/domain/product_entry.dart';
import '../domain/i_admin_repository.dart';

final adminRepositoryProvider = Provider<IAdminRepository>(
  (ref) => AdminRepository(
    ref.read(userRepositoryProvider),
    ref.read(productRepositoryProvider),
  ),
);

class AdminRepository implements IAdminRepository {
  AdminRepository(this._users, this._products);

  final UserRepository _users;
  final ProductRepository _products;

  @override
  Stream<List<AppUser>> watchAllUsers() => _users.watchAllUsers();

  @override
  Future<void> setUserRole(String uid, UserRole role) =>
      _users.setRole(uid, role);

  @override
  Stream<List<ProductEntry>> watchAllProducts() => _products.watchAll();

  @override
  Future<void> addProduct({
    required String name,
    required EventType type,
    String? disease,
  }) =>
      _products.addProduct(name: name, type: type, disease: disease);

  @override
  Future<void> updateProduct(ProductEntry product) =>
      _products.updateProduct(product);

  @override
  Future<void> deleteProduct(String id) => _products.deleteProduct(id);

  @override
  Stream<String?> watchPrivacyPolicyUrl() => FirebaseFirestore.instance
      .collection(AppConstants.configCollection)
      .doc(AppConstants.configAppDoc)
      .snapshots()
      .map((doc) => doc.data()?['privacyPolicyUrl'] as String?);

  @override
  Future<void> setPrivacyPolicyUrl(String url) =>
      FirebaseFirestore.instance
          .collection(AppConstants.configCollection)
          .doc(AppConstants.configAppDoc)
          .set({'privacyPolicyUrl': url}, SetOptions(merge: true));

  @override
  Stream<int> watchMinVersionCode() => FirebaseFirestore.instance
      .collection(AppConstants.configCollection)
      .doc(AppConstants.configAppDoc)
      .snapshots()
      .map((doc) => (doc.data()?['minVersionCode'] as num?)?.toInt() ?? 0);

  @override
  Future<void> setMinVersionCode(int versionCode) =>
      FirebaseFirestore.instance
          .collection(AppConstants.configCollection)
          .doc(AppConstants.configAppDoc)
          .set({'minVersionCode': versionCode}, SetOptions(merge: true));
}
