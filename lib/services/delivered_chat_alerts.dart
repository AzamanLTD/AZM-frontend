import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Remove alerts for individual messages seen in a personal or group chat.
/// Several visible rows can be acknowledged together without scanning the
/// phone's notification tray once per row. Nothing is persisted or retried.
abstract final class DeliveredChatAlerts {
  static const _phone = MethodChannel('azaman/phone');
  static final _owner = RegExp(r'^[1-9][0-9]{0,18}$');
  static final _id = RegExp(r'^[A-Za-z0-9_-]{1,128}$');
  static final _pending = <String, Map<String, String>>{};
  static Future<void>? _scheduled;

  static bool _valid(String id) =>
      _id.hasMatch(id) && id != 'null' && id != 'undefined';

  static Future<void> clear({
    required String ownerId,
    required String threadKey,
    required String messageId,
  }) {
    final parts = threadKey.split(':');
    if (kIsWeb ||
        (defaultTargetPlatform != TargetPlatform.android &&
            defaultTargetPlatform != TargetPlatform.iOS) ||
        !_owner.hasMatch(ownerId) ||
        parts.length != 2 ||
        (parts.first != 'friend' && parts.first != 'group') ||
        !_valid(parts.last) ||
        !_valid(messageId)) {
      return Future<void>.value();
    }
    // This format is also used by the FCM sender in firebaseService.js.
    final key = '$ownerId|$threadKey|$messageId';
    _pending[key] = defaultTargetPlatform == TargetPlatform.android
        ? {'tag': 'azm-chat-v1-${sha256.convert(utf8.encode(key))}'}
        : {'ownerId': ownerId, 'threadKey': threadKey, 'messageId': messageId};
    return _scheduled ??= Future<void>.microtask(_flush);
  }

  static Future<void> _flush() async {
    final rows = _pending.values.toList(growable: false);
    _pending.clear();
    _scheduled = null;
    try {
      await _phone.invokeMethod<void>('clearDeliveredChatAlerts', rows);
    } on MissingPluginException {
      // A platform without tray support can still open the message.
    } on PlatformException {
      // Never replace an unavailable targeted dismissal with a broad clear.
    }
  }
}
