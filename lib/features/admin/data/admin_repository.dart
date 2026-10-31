import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../../core/constants/app_constants.dart';
import '../../auth/data/user_repository.dart';
import '../../auth/domain/user_model.dart';
import '../../auth/domain/user_role.dart';
import '../../events/domain/event_type.dart';
import '../../products/data/product_repository.dart';
import '../../products/domain/product_entry.dart';
import '../domain/i_admin_repository.dart';

part 'admin_repository.g.dart';

@riverpod
// ignore: deprecated_member_use_from_same_package
AdminRepository adminRepository(AdminRepositoryRef ref) => AdminRepository(
      ref.read(userRepositoryProvider),
      ref.read(productRepositoryProvider),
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

  /// Deletes the account and all its data through the `adminDeleteUser`
  /// callable – the client can't: the auth log is append-only even for
  /// admins, and removing the Firebase Auth user needs the Admin SDK.
  @override
  Future<void> deleteUser(String uid) async {
    await FirebaseFunctions.instanceFor(region: AppConstants.functionsRegion)
        .httpsCallable('adminDeleteUser')
        .call<void>({'uid': uid});
  }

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
