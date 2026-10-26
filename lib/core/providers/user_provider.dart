import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../features/auth/data/user_repository.dart';
import '../../features/auth/domain/user_model.dart';
import 'auth_provider.dart';

/// Profile of the currently signed-in user.
/// Reactive to auth state changes – refreshes on sign-in/sign-out.
final currentUserProfileProvider = StreamProvider<AppUser?>((ref) {
  final user = ref.watch(authUserProvider).valueOrNull;
  if (user == null) return Stream.value(null);
  return ref.watch(userRepositoryProvider).watchUser(user.uid);
});

/// Stream of the current user's unread in-app notifications.
/// Reacts to auth changes – resets when the session changes or is lost.
final pendingNotificationsProvider =
    StreamProvider<List<Map<String, dynamic>>>((ref) {
  final user = ref.watch(authUserProvider).valueOrNull;
  if (user == null) return const Stream.empty();
  return ref.watch(userRepositoryProvider).watchUnreadNotifications();
});
