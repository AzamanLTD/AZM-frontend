// =============================================================================
// PHONE NOTICES — whether this phone lets Azaman show notifications, and the
// phone's own time zone.
// =============================================================================

import 'dart:async';

import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geolocator/geolocator.dart';

import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/services/push_notification_service.dart';

enum PhoneNotices {
  allowed,

  /// Only the phone's own settings can change this.
  blocked,

  /// The phone has not asked the person yet.
  notAsked,
}

class PhoneNoticesDoor {
  const PhoneNoticesDoor();

  /// Null when the phone does not say.
  Future<PhoneNotices?> look() async {
    try {
      return _read(await FirebaseMessaging.instance.getNotificationSettings());
    } catch (e) {
      debugPrint('[Notices] the phone did not say: $e');
      return null;
    }
  }

  /// Opens the phone's own question.
  Future<PhoneNotices?> ask() async {
    try {
      return _read(await FirebaseMessaging.instance.requestPermission());
    } catch (e) {
      debugPrint('[Notices] the phone could not ask: $e');
      return null;
    }
  }

  /// Azaman's own page in the phone's settings.
  Future<bool> openSettings() async {
    try {
      return await Geolocator.openAppSettings();
    } catch (_) {
      return false;
    }
  }

  static PhoneNotices? _read(NotificationSettings settings) =>
      switch (settings.authorizationStatus) {
        AuthorizationStatus.authorized ||
        AuthorizationStatus.provisional => PhoneNotices.allowed,
        AuthorizationStatus.notDetermined => PhoneNotices.notAsked,
        AuthorizationStatus.denied => PhoneNotices.blocked,
      };
}

final phoneNoticesDoorProvider = Provider<PhoneNoticesDoor>(
  (ref) => const PhoneNoticesDoor(),
);

/// What the phone allows now. Read again with `ref.invalidate` when the person
/// comes back from the phone's settings.
final phoneNoticesProvider = FutureProvider.autoDispose<PhoneNotices?>(
  (ref) => ref.watch(phoneNoticesDoorProvider).look(),
);

/// Starts receiving in this session after the phone said yes, instead of at
/// the next start of the app.
final startNoticesProvider = Provider<Future<void> Function()>(
  (ref) => () async {
    try {
      await PushNotificationService.instance.init();
      await ref.read(authProvider).syncFcmToken();
    } catch (e) {
      debugPrint('[Notices] start after the yes failed: $e');
    }
  },
);

/// The phone may allow notifications but silence just this channel.
final backgroundToneProvider = FutureProvider.autoDispose<String?>((ref) async {
  if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return null;
  try {
    return backgroundToneLabel(
      await _phone.invokeMethod<String>('backgroundAlertHint'),
    );
  } on Exception {
    return null;
  }
});

String? backgroundToneLabel(String? status) => switch (status) {
  'disabled' => 'Phone notifications are off',
  'blocked' => 'This notification channel is blocked',
  'quiet' => 'This notification channel is silent',
  'silent' => 'Your phone is in silent mode',
  'vibrate' => 'Your phone is on vibrate',
  'muted' => 'Notification volume is muted',
  'interruptions' => 'Do Not Disturb may silence notifications',
  'chosen' => 'Your phone’s chosen notification sound',
  'incoming' => 'Azaman incoming message tone',
  'unreadable' => 'Select a sound again in phone settings',
  'missing' => 'This phone has no notification channel yet',
  _ => null,
};

Future<bool> tryBackgroundAlert() => _callAlert('testBackgroundAlert');
Future<bool> openAlertChannel() => _callAlert('openAlertSettings');
Future<bool> _callAlert(String method) async {
  if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return false;
  try {
    return await _phone.invokeMethod<bool>(method) == true;
  } on Exception {
    return false;
  }
}

const _phone = MethodChannel('azaman/phone');

/// The phone's time zone, such as "Africa/Accra". Null when it does not say.
final phoneTimeZoneProvider = FutureProvider.autoDispose<String?>((ref) async {
  try {
    final zone = await _phone.invokeMethod<String>('timeZone');
    return (zone?.contains('/') ?? false) ? zone : null;
  } on PlatformException {
    return null;
  } on MissingPluginException {
    return null;
  }
});
