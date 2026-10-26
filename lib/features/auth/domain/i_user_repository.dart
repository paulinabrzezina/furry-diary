import 'user_model.dart';
import 'user_role.dart';

abstract class IUserRepository {
  Future<void> createProfile({required String uid, required String email});
  Stream<AppUser?> watchUser(String uid);
  Stream<List<AppUser>> watchAllUsers();
  Future<void> setRole(String uid, UserRole role);

  /// Saves the user's language on the profile (for localizing push notifications).
  Future<void> updateLocale(String uid, String languageCode);

  /// Stream of the current user's unread in-app notifications.
  Stream<List<Map<String, dynamic>>> watchUnreadNotifications();

  /// Marks an in-app notification as read.
  Future<void> markNotificationRead(String docId);
}
