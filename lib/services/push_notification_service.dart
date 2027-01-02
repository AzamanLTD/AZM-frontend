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

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';

import 'package:azaman/config.dart';
import 'package:azaman/providers/sensory_provider.dart';
import 'package:azaman/services/chat_sounds.dart';
import 'package:azaman/services/foreground_alert.dart';
import 'package:azaman/services/api_client.dart';

class PushNotificationService {
  PushNotificationService._();
  static final PushNotificationService instance = PushNotificationService._();

  FirebaseMessaging get _messaging => FirebaseMessaging.instance;
  Future<void>? _initialization;
  bool _listening = false;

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
    if (AppConfig.demoMode) return Future.value();
    return _initialization ??= _initialize();
  }

  Future<void> _initialize() async {
    try {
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

      // Process startup has already prepared Android's channel when allowed.
      // Upgrades may have an untouched legacy channel but no permission yet.
      // Re-evaluate only after the phone has answered the permission prompt.
      await _makeAlertsChannel();

      // APNs plays the bundled sound in the background. In the foreground
      // one deduplicated handler owns the cue for both pushes and sockets.
      await _messaging.setForegroundNotificationPresentationOptions(
        alert: false,
        badge: true,
        sound: false,
      );

      // Listen through cold-start routing, including if that read fails
      // and startup retries. One foreground event must reach one handler.
      if (!_listening) {
        FirebaseMessaging.onMessage.listen(_handleForeground);
        FirebaseMessaging.onMessageOpenedApp.listen(_handleOpened);
        _messaging.onTokenRefresh.listen((token) {
          debugPrint('🔁 [Push] token refreshed');
          onTokenChanged?.call();
        });
        _listening = true;
      }

      final RemoteMessage? initial = await _messaging.getInitialMessage();
      if (initial != null) _handleOpened(initial);
    } catch (e) {
      // Permit a later lifecycle-triggered retry after a transient failure.
      _initialization = null;
      debugPrint('⚠️ [Push] init failed: $e');
      rethrow;
    }
  }

  /// The manifest keeps this original fallback for devices with a
  /// customized or muted channel and older apps receiving a new push.
  static const alertsChannel = AndroidNotificationChannel(
    'azaman_alerts',
    'Messages and alerts',
    description: 'Messages, orders and payments',
    importance: Importance.high,
  );

  static const incomingChannel = AndroidNotificationChannel(
    ForegroundAlert.channel,
    'Azaman notifications',
    description: 'Messages, orders and payments',
    importance: Importance.high,
    sound: RawResourceAndroidNotificationSound('azaman_incoming'),
  );

  Future<void> _makeAlertsChannel() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
    try {
      final channel = await ForegroundAlert.useNewChannel()
          ? incomingChannel
          : alertsChannel;
      await FlutterLocalNotificationsPlugin()
          .resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin
          >()
          ?.createNotificationChannel(channel);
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
  Future<String?> syncToken(bool Function() current) async {
    if (AppConfig.demoMode || !current()) return null;
    await _forgetting;
    return syncForSession(current, () async {
      if (!kIsWeb &&
          defaultTargetPlatform == TargetPlatform.iOS &&
          !await waitForAppleToken(_messaging.getAPNSToken)) {
        return null;
      }
      if (AppConfig.demoMode || !current()) return null;
      return _messaging.getToken();
    }, apiClient);
  }

  @visibleForTesting
  static Future<String?> syncForSession(
    bool Function() current,
    Future<String?> Function() read,
    ApiClient client,
  ) async {
    bool active() => !AppConfig.demoMode && current();
    try {
      if (!active()) return null;
      final token = await read();
      if (!active() || token == null || token.isEmpty) return null;
      final response = await client.registerPushToken(token, active);
      return active() && response.statusCode == 200 ? token : null;
    } catch (_) {
      debugPrint('[Push] Could not register this device.');
      return null;
    }
  }

  @visibleForTesting
  static ({String? messageId, String? threadKey})? foregroundCue(
    RemoteMessage message,
  ) {
    if (message.notification == null) return null;
    String? id(String field) {
      final raw = message.data[field];
      final value = raw is String || raw is int ? raw.toString().trim() : '';
      return value.isEmpty || value == 'null' || value == 'undefined'
          ? null
          : value;
    }

    final thread = switch (id('type') ?? id('action')) {
      'FRIEND_CHAT' => ('friend', id('friendshipId')),
      'GROUP_CHAT' => ('group', id('groupId')),
      'STORE_MESSAGE' => ('business', id('businessId')),
      'BUSINESS_UPDATE' when id('opens') == 'CUSTOMER_CHAT' => (
        'business',
        id('businessId'),
      ),
      _ => null,
    };
    return (
      // Firebase's transport ID is not the chat message ID on the socket.
      messageId: id('messageId'),
      threadKey: thread == null || thread.$2 == null
          ? null
          : '${thread.$1}:${thread.$2}',
    );
  }

  void _handleForeground(RemoteMessage message) {
    if (AppConfig.demoMode) return;
    final cue = foregroundCue(message);
    if (cue != null) {
      if (AzSensory.hapticsEnabled) unawaited(HapticFeedback.lightImpact());
      // The session-scoped preview handles personal and group alerts after
      // checking the recipient and the conversation already on screen.
      if (!(cue.threadKey?.startsWith('friend:') ?? false) &&
          !(cue.threadKey?.startsWith('group:') ?? false)) {
        ChatSounds.incoming(messageId: cue.messageId, threadKey: cue.threadKey);
      }
    }
    onForegroundMessage?.call(message);
  }

  void _handleOpened(RemoteMessage message) {
    if (AppConfig.demoMode) return;
    final data = <String, dynamic>{};
    message.data.forEach((k, v) => data[k] = v);
    onNotificationTap?.call(data);
  }
}
