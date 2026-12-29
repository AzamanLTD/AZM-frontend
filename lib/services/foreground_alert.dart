import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Foreground messages arrive over the socket as well as through Firebase.
/// Both use the same deduplicated cue. A failed policy check stays quiet.
abstract final class ForegroundAlert {
  static const _phone = MethodChannel('azaman/phone');
  static const channel = 'azaman_alerts_v2';

  /// Missing v2 means Firebase falls back to the manifest's original channel.
  /// Replacing a muted channel would undo a choice made in phone settings.
  static Future<bool> useNewChannel() async {
    try {
      return await _phone.invokeMethod<bool>('useNewAlertsChannel') == true;
    } on Exception {
      return false;
    }
  }

  /// True means stop, including when the owner chose silence. Android uses
  /// its notification stream, never media volume. iOS may use ambient audio
  /// only with full notification and sound permission.
  static Future<bool> handledByPhone() async {
    if (kIsWeb) return false;
    try {
      if (defaultTargetPlatform == TargetPlatform.android) {
        await _phone.invokeMethod<void>('playIncoming');
        return true;
      }
      if (defaultTargetPlatform == TargetPlatform.iOS) {
        final settings = await FirebaseMessaging.instance
            .getNotificationSettings();
        return !appleMayPlay(settings.authorizationStatus, settings.sound);
      }
      return false;
    } catch (_) {
      return true;
    }
  }

  @visibleForTesting
  static bool appleMayPlay(
    AuthorizationStatus status,
    AppleNotificationSetting sound,
  ) =>
      status == AuthorizationStatus.authorized &&
      sound == AppleNotificationSetting.enabled;
}
