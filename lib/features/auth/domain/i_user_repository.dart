import 'user_model.dart';
import 'user_role.dart';

abstract class IUserRepository {
  Future<void> createProfile({required String uid, required String email});
  Stream<AppUser?> watchUser(String uid);
  Stream<List<AppUser>> watchAllUsers();
  Future<void> setRole(String uid, UserRole role);
}
