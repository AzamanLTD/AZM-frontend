// lib/services/push_notification_service.dart
//
// Phase 15: centralised Firebase Cloud Messaging integration.
//
// Responsibilities:
//   1. Request OS notification permissions (iOS + Android 13+).
//   2. Fetch and refresh the device FCM token, then POST it to the
//      backend so it can send alerts while the app is not on screen.
//      (Backend route: PUT /api/auth/fcm-token.)
//   3. Wire foreground, tapped-from-background, and launched-from-terminated
//      message handlers so trade / chat notifications can deep-link.
//
// The background isolate handler is defined in startup_coordinator.dart and
// is registered before runApp().

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';

import 'package:azaman/services/api_client.dart';

class PushNotificationService {
  PushNotificationService._();
  static final PushNotificationService instance = PushNotificationService._();

  FirebaseMessaging get _messaging => FirebaseMessaging.instance;
  Future<void>? _initialization;

  /// Deep-link callback invoked when the user taps a notification that
  /// carries a `tradeId` in its data payload. Wire this from main.dart.
  void Function(Map<String, dynamic> data)? onNotificationTap;

  /// Called when the system hands this device a new token, so the signed-in
  /// account can send it to the server. Without this the server keeps pushing
  /// to a token that no longer works.
  Future<void> Function()? onTokenChanged;

  /// On iOS the push token exists only after Apple has answered the device,
  /// usually a moment after launch. Asking Firebase before that throws, so wait
  /// a short while for it. False means Apple has not answered yet; the token
  /// arrives later through [onTokenChanged].
  @visibleForTesting
  static Future<bool> waitForAppleToken(
    Future<String?> Function() read, {
    int attempts = 10,
    Duration pause = const Duration(milliseconds: 500),
  }) async {
    for (var i = 0; i < attempts; i++) {
      if (await read() != null) return true;
      if (i < attempts - 1) await Future<void>.delayed(pause);
    }
    return false;
  }

  /// Foreground banner callback: the app is running, a notification just
  /// arrived, and we want to surface an in-app toast/snackbar instead of
  /// the OS chrome. Consumer supplies the UI.
  void Function(RemoteMessage message)? onForegroundMessage;

  /// Initializes FCM once. Callbacks are installed before getInitialMessage()
  /// is queried so a notification tap that launched a cold app is not lost.
  /// The in-flight Future also makes concurrent callers share one init.
  /// Failures are rethrown so the StartupCoordinator can retry the whole
  /// post-frame initialization attempt on a later lifecycle entry.
  Future<void> init() {
    return _initialization ??= _initialize();
  }

  Future<void> _initialize() async {
    try {
      await _makeAlertsChannel();
      final settings = await _messaging.requestPermission(
        alert: true,
        badge: true,
        sound: true,
      );
      debugPrint(
        '🔔 [Push] permission status: ${settings.authorizationStatus}',
      );

      if (settings.authorizationStatus == AuthorizationStatus.denied) {
        // Asked again when the person allows it in the phone's settings.
        _initialization = null;
        return;
      }

      // iOS foreground presentation (noop on Android but cheap to call).
      await _messaging.setForegroundNotificationPresentationOptions(
        alert: true,
        badge: true,
        sound: true,
      );

      FirebaseMessaging.onMessage.listen(_handleForeground);
      FirebaseMessaging.onMessageOpenedApp.listen(_handleOpened);

      // Cold start: app launched by tapping a notification. This must happen
      // after the consumer callbacks have been installed by the coordinator.
      final RemoteMessage? initial = await _messaging.getInitialMessage();
      if (initial != null) _handleOpened(initial);

      _messaging.onTokenRefresh.listen((token) {
        debugPrint('🔁 [Push] token refreshed');
        onTokenChanged?.call();
      });
    } catch (e) {
      // Permit a later lifecycle-triggered retry after a transient failure.
      _initialization = null;
      debugPrint('⚠️ [Push] init failed: $e');
      rethrow;
    }
  }

  /// Android shows an alert on top of the screen, with a sound, only on a
  /// channel that was made loud. The server and the manifest name the same one.
  static const alertsChannel = AndroidNotificationChannel(
    'azaman_alerts',
    'Messages and alerts',
    description: 'Messages, orders and payments',
    importance: Importance.high,
  );

  Future<void> _makeAlertsChannel() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
    try {
      await FlutterLocalNotificationsPlugin()
          .resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin
          >()
          ?.createNotificationChannel(alertsChannel);
    } catch (e) {
      // Alerts still come, on the phone's ordinary channel.
      debugPrint('⚠️ [Push] alerts channel not made: $e');
    }
  }

  Future<void>? _forgetting;

  /// Ends this phone's notices at sign-out. The next person to sign in gets a
  /// new token, so nothing meant for the last one can reach them. Signing out
  /// never waits for it: the server ends the notices of a closed session too.
  Future<void> forget() => _forgetting = _forget();

  Future<void> _forget() async {
    try {
      await _messaging.deleteToken().timeout(const Duration(seconds: 10));
    } catch (e) {
      debugPrint('⚠️ [Push] token not deleted: $e');
    }
  }

  /// Takes the app's notices out of the phone's tray.
  static Future<void> clearTray() async {
    try {
      await FlutterLocalNotificationsPlugin().cancelAll();
    } catch (e) {
      debugPrint('[Push] tray not cleared: $e');
    }
  }

  /// Fetch the current FCM token and upload it to the backend. Called
  /// from AuthProvider.setUser after login, and safe to call again on
  /// token refresh.
  Future<String?> syncToken(String authToken) async {
    // A sign-in right after a sign-out must not save the token being deleted.
    await _forgetting;
    try {
      if (!kIsWeb &&
          defaultTargetPlatform == TargetPlatform.iOS &&
          !await waitForAppleToken(_messaging.getAPNSToken)) {
        return null;
      }
      final fcmToken = await _messaging.getToken();
      if (fcmToken == null) return null;

      final res = await apiClient.put('/auth/fcm-token', {
        'fcmToken': fcmToken,
      });

      if (res.statusCode == 200) {
        debugPrint('✅ [Push] FCM token synced with server');
      } else {
        debugPrint(
          '⚠️ [Push] token sync failed (${res.statusCode}): ${res.body}',
        );
      }
      return fcmToken;
    } on ApiException catch (e) {
      debugPrint('⚠️ [Push] syncToken error: $e');
      return null;
    } catch (e) {
      debugPrint('⚠️ [Push] syncToken error: $e');
      return null;
    }
  }

  void _handleForeground(RemoteMessage message) {
    debugPrint(
      '📨 [Push] foreground: ${message.notification?.title} / ${message.data}',
    );
    HapticFeedback.lightImpact();
    onForegroundMessage?.call(message);
  }

  void _handleOpened(RemoteMessage message) {
    debugPrint('🪝 [Push] opened: ${message.data}');
    final data = <String, dynamic>{};
    message.data.forEach((k, v) => data[k] = v);
    onNotificationTap?.call(data);
  }
}
