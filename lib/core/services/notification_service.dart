import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:timezone/data/latest.dart' as tz;
import 'package:timezone/timezone.dart' as tz;

import '../constants/app_constants.dart';

final notificationServiceProvider = Provider<NotificationService>(
  (ref) => NotificationService.instance,
);

class NotificationService {
  NotificationService._({FlutterLocalNotificationsPlugin? plugin})
      : _plugin = plugin ?? FlutterLocalNotificationsPlugin();
  static final instance = NotificationService._();

  /// Instance with an injected plugin – for tests only.
  @visibleForTesting
  factory NotificationService.forTest(FlutterLocalNotificationsPlugin plugin) =>
      NotificationService._(plugin: plugin);

  final FlutterLocalNotificationsPlugin _plugin;

  /// Callback set from the UI layer – receives the payload (a route) of a
  /// notification tapped while the app is running.
  void Function(String payload)? onTap;

  /// Payload of the notification a killed app was launched from – consumed
  /// once by the UI when the router is ready ([consumeLaunchPayload]).
  String? _launchPayload;

  Future<void> initialize() async {
    tz.initializeTimeZones();

    // Monochrome drawable (res/drawable/ic_notification.xml) – Android renders
    // small icons as a white mask, so the color launcher icon is a blank square.
    const androidSettings = AndroidInitializationSettings('ic_notification');

    // iOS: don't ask for permission at startup – we do it lazily in [ensurePermission].
    const iosSettings = DarwinInitializationSettings(
      requestAlertPermission: false,
      requestBadgePermission: false,
      requestSoundPermission: false,
    );

    const initSettings =
        InitializationSettings(android: androidSettings, iOS: iosSettings);

    await _plugin.initialize(
      initSettings,
      onDidReceiveNotificationResponse: (response) {
        final payload = response.payload;
        if (payload != null && payload.isNotEmpty) onTap?.call(payload);
      },
    );

    final launch = await _plugin.getNotificationAppLaunchDetails();
    if (launch?.didNotificationLaunchApp ?? false) {
      _launchPayload = launch!.notificationResponse?.payload;
    }

    await _createChannel();
  }

  /// Channel description shown in Android's notification settings – set from
  /// the app language by [setChannelDescription] (localized in the ARB files).
  String _channelDescription = '';

  /// Creates the notification channel (Android 8+); re-creating an existing
  /// channel only updates its name and description.
  Future<void> _createChannel() async {
    final channel = AndroidNotificationChannel(
      AppConstants.notificationChannelId,
      AppConstants.notificationChannelName,
      description: _channelDescription,
      importance: Importance.high,
    );
    await _plugin
        .resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin>()
        ?.createNotificationChannel(channel);
  }

  /// Localizes the channel description (called when the app language is known
  /// or changes).
  Future<void> setChannelDescription(String description) async {
    if (description == _channelDescription) return;
    _channelDescription = description;
    try {
      await _createChannel();
    } catch (e) {
      debugPrint('updating the notification channel failed: $e');
    }
  }

  /// Returns (and clears) the payload of the notification that launched the app.
  String? consumeLaunchPayload() {
    final p = _launchPayload;
    _launchPayload = null;
    return p;
  }

  AndroidFlutterLocalNotificationsPlugin? get _android =>
      _plugin.resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin>();

  /// Whether notifications are enabled (system permission granted).
  Future<bool> areNotificationsEnabled() async {
    final android = _android;
    if (android != null) {
      return await android.areNotificationsEnabled() ?? false;
    }
    // iOS/other: don't block – we only ask for permission in [requestPermission].
    return true;
  }

  /// Ask the user for notification permission (Android 13+ / iOS).
  /// Returns whether permission was granted.
  Future<bool> requestPermission() async {
    final android = _android;
    if (android != null) {
      return await android.requestNotificationsPermission() ?? false;
    }
    final ios = _plugin.resolvePlatformSpecificImplementation<
        IOSFlutterLocalNotificationsPlugin>();
    if (ios != null) {
      return await ios.requestPermissions(
              alert: true, badge: true, sound: true) ??
          false;
    }
    return true;
  }

  /// Ensure permission is granted – if not, prompt the user again.
  Future<bool> ensurePermission() async {
    if (await areNotificationsEnabled()) return true;
    return requestPermission();
  }

  /// Schedule a notification for a specific moment in time.
  /// By default first ensures permission (re-prompts if missing); background
  /// re-syncs pass [promptForPermission] = false so no dialog pops up unasked.
  Future<void> scheduleEventReminder({
    required int id,
    required String title,
    required String body,
    required DateTime scheduledAt,
    String? payload,
    bool promptForPermission = true,
  }) async {
    if (promptForPermission) await ensurePermission();

    final when = tz.TZDateTime.from(scheduledAt, tz.local);
    final details = NotificationDetails(
      android: AndroidNotificationDetails(
        AppConstants.notificationChannelId,
        AppConstants.notificationChannelName,
        channelDescription: _channelDescription,
        importance: Importance.high,
        priority: Priority.high,
      ),
    );

    try {
      await _plugin.zonedSchedule(
        id,
        title,
        body,
        when,
        details,
        androidScheduleMode: AndroidScheduleMode.exactAllowWhileIdle,
        uiLocalNotificationDateInterpretation:
            UILocalNotificationDateInterpretation.absoluteTime,
        payload: payload,
      );
    } catch (_) {
      // No permission for exact alarms (Android 12+) – schedule inexactly
      // instead of skipping the reminder entirely.
      await _plugin.zonedSchedule(
        id,
        title,
        body,
        when,
        details,
        androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
        uiLocalNotificationDateInterpretation:
            UILocalNotificationDateInterpretation.absoluteTime,
        payload: payload,
      );
    }
  }

  /// Show a notification immediately (without scheduling).
  /// First ensures permission (re-prompts if missing).
  Future<void> showNow({
    required int id,
    required String title,
    required String body,
    String? payload,
  }) async {
    if (!await ensurePermission()) return;
    await _plugin.show(
      id,
      title,
      body,
      NotificationDetails(
        android: AndroidNotificationDetails(
          AppConstants.notificationChannelId,
          AppConstants.notificationChannelName,
          channelDescription: _channelDescription,
          importance: Importance.high,
          priority: Priority.high,
        ),
      ),
      payload: payload,
    );
  }

  /// IDs of all notifications currently scheduled on this device.
  Future<Set<int>> pendingIds() async =>
      (await _plugin.pendingNotificationRequests()).map((r) => r.id).toSet();

  /// Notifications currently shown in the system tray (id → payload). Empty
  /// where the platform can't tell.
  Future<Map<int, String?>> activeNotifications() async {
    try {
      final active = await _plugin.getActiveNotifications();
      return {
        for (final n in active)
          if (n.id != null) n.id!: n.payload,
      };
    } catch (_) {
      return const {};
    }
  }

  /// Cancel a notification by id.
  Future<void> cancelNotification(int id) async {
    await _plugin.cancel(id);
  }

  /// Cancel all notifications.
  Future<void> cancelAll() async {
    await _plugin.cancelAll();
  }
}
