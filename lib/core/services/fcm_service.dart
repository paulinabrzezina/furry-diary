import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter/foundation.dart';

import '../constants/app_constants.dart';
import '../utils/save_with_timeout.dart';
import 'notification_service.dart';

/// FCM message handler for when the app is in the background or killed.
/// Must be a top-level function annotated with `@pragma('vm:entry-point')`,
/// because Flutter runs it in a separate isolate. For messages with a
/// `notification` field, Android displays the notification (and the icon badge)
/// itself – there's nothing to do here.
@pragma('vm:entry-point')
Future<void> firebaseMessagingBackgroundHandler(RemoteMessage message) async {}

final fcmServiceProvider = Provider<FcmService>((ref) => FcmService.instance);

/// Push notification handling (Firebase Cloud Messaging):
/// device token registration, receiving foreground messages, and
/// navigation when a notification is tapped.
class FcmService {
  FcmService._({FirebaseMessaging? messaging, FirebaseFirestore? firestore})
      : _messagingOverride = messaging,
        _firestoreOverride = firestore;

  static final instance = FcmService._();

  /// Instance with injected dependencies – for tests only.
  @visibleForTesting
  factory FcmService.forTest({
    FirebaseMessaging? messaging,
    FirebaseFirestore? firestore,
  }) =>
      FcmService._(messaging: messaging, firestore: firestore);

  final FirebaseMessaging? _messagingOverride;
  final FirebaseFirestore? _firestoreOverride;

  // Lazy getters – they don't touch Firebase when the singleton is constructed,
  // so referencing FcmService.instance doesn't require Firebase initialization
  // (e.g. in unit tests of the auth layer).
  FirebaseMessaging get _messaging =>
      _messagingOverride ?? FirebaseMessaging.instance;
  FirebaseFirestore get _firestore =>
      _firestoreOverride ?? FirebaseFirestore.instance;

  /// Callback set from the UI layer – navigates to the relevant screen
  /// (pet / event) when a notification is tapped.
  void Function(RemoteMessage message)? onMessageTap;

  String? _currentToken;
  String? _registeredUid;
  bool _refreshListenerAdded = false;

  /// The message a killed app was opened from – consumed once by the UI
  /// when the router is ready ([consumePendingInitialMessage]).
  RemoteMessage? _pendingInitialMessage;

  /// Initialization: listen for messages and taps. Does NOT request notification
  /// permission here – that would prompt too early (at cold start, with no
  /// context). Permission is asked in onboarding (with an explanation) and lazily
  /// via [NotificationService.ensurePermission] when scheduling reminders. FCM
  /// token retrieval ([getToken]) works without notification permission.
  /// Called once at app startup in [main].
  Future<void> initialize() async {
    // Foreground: the system doesn't show the notification itself – we show it locally.
    FirebaseMessaging.onMessage.listen(_showForeground);

    // Notification tap while the app was running in the background.
    FirebaseMessaging.onMessageOpenedApp.listen((m) => onMessageTap?.call(m));

    // App opened from a notification after the process was killed –
    // defer handling until the router is built.
    _pendingInitialMessage = await _messaging.getInitialMessage();
  }

  /// Returns (and clears) the message a killed app was opened from.
  RemoteMessage? consumePendingInitialMessage() {
    final m = _pendingInitialMessage;
    _pendingInitialMessage = null;
    return m;
  }

  void _showForeground(RemoteMessage message) {
    final n = message.notification;
    if (n == null) return;
    NotificationService.instance.showNow(
      id: message.hashCode & 0x7FFFFFFF,
      title: n.title ?? AppConstants.notificationChannelName,
      body: n.body ?? '',
      // Without a payload, tapping a push shown in the foreground did nothing.
      payload: routeFor(message.data),
    );
  }

  /// In-app route for a push payload (set by the Cloud Functions):
  /// the event if there is one, otherwise the pet; null if neither.
  static String? routeFor(Map<String, dynamic> data) {
    final eventId = data['eventId'];
    if (eventId is String && eventId.isNotEmpty) return '/events/$eventId';
    final petId = data['petId'];
    if (petId is String && petId.isNotEmpty) return '/pets/$petId';
    return null;
  }

  /// Saves the current device token on the user's account and listens for its
  /// refresh. Called after sign-in; idempotent for a given uid.
  Future<void> registerToken(String uid) async {
    if (_registeredUid == uid && _currentToken != null) return;
    final String? token;
    try {
      token = await _messaging.getToken();
    } catch (e) {
      // No token available (FIS_AUTH_ERROR, SERVICE_NOT_AVAILABLE – e.g. no
      // Google Play services, offline, emulator). Callers don't await this,
      // so it used to surface as an unhandled exception. Stay unregistered;
      // the next sign-in / app start tries again.
      debugPrint('FCM getToken failed, will retry: $e');
      return;
    }
    if (token != null) {
      try {
        await _saveToken(uid, token);
      } catch (e) {
        // Leave the state unregistered so the next call retries – it used to
        // be marked as registered before the write, so one failure (e.g. the
        // profile not created yet) meant no pushes for the whole session.
        debugPrint('FCM token save failed, will retry: $e');
        return;
      }
      _currentToken = token;
      _registeredUid = uid;
    }
    if (!_refreshListenerAdded) {
      _refreshListenerAdded = true;
      _messaging.onTokenRefresh.listen((t) {
        _currentToken = t;
        // Not the uid captured here – after a sign-out/sign-in it would be
        // the previous user's (rules reject it and the new user gets no pushes).
        final current = _registeredUid;
        if (current == null) return;
        _saveToken(current, t).catchError((Object e) {
          debugPrint('FCM token refresh save failed: $e');
        });
      });
    }
  }

  Future<void> _saveToken(String uid, String token) async {
    await _firestore.collection(AppConstants.usersCollection).doc(uid).set({
      AppConstants.fcmTokensField: FieldValue.arrayUnion([token]),
    }, SetOptions(merge: true));
  }

  /// Removes this device's token from the account – called BEFORE sign-out
  /// (while there's still authorization to write to one's own document).
  /// Best-effort: errors are ignored (the server cleans up dead tokens on a
  /// failed send anyway), and sign-out must not be derailed by this.
  Future<void> unregisterToken(String uid) async {
    try {
      final token = _currentToken ?? await _messaging.getToken();
      if (token != null) {
        // Offline the write is never confirmed – it must not block sign-out.
        await saveWithTimeout(
          _firestore.collection(AppConstants.usersCollection).doc(uid).set({
            AppConstants.fcmTokensField: FieldValue.arrayRemove([token]),
          }, SetOptions(merge: true)),
          timeout: const Duration(seconds: 3),
        );
      }
      // Invalidate the device token – the next user on this device gets a new
      // token, and the old one stops receiving the previous account's
      // notifications (privacy protection on a shared phone).
      await _messaging.deleteToken().timeout(const Duration(seconds: 5));
    } catch (_) {}
    _currentToken = null;
    _registeredUid = null;
  }
}
