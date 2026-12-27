// lib/services/finger_owner.dart
// =============================================================================
// WHOSE FINGER IT IS
//
// A phone only says "that is a finger I know". It never says whose, so on a
// friend's phone it would open your account to your friend. A finger or a face
// therefore opens nothing until the account's own PIN was given on this phone.
// That is kept for one account and
//
//   ends when a finger or a face is added to the phone, because the new one was
//   never vouched for (the mark, made by the phone itself, stops holding);
//   ends when the person signs out, or somebody else signs in.
//
// The mark: on Android a key in the phone's keystore that the system destroys
// when a finger is added; on an iPhone the system's own stamp of the faces and
// fingers it knows.
// =============================================================================

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import 'package:azaman/services/biometric_service.dart' show PhoneLockFault;

class FingerOwner {
  const FingerOwner({this.storage = const FlutterSecureStorage()});

  final FlutterSecureStorage storage;

  static const _phone = MethodChannel('azaman/phone');

  @visibleForTesting
  static String markKey(String account) => 'azm.finger.mark.$account';

  static String _name(String account) => 'azm_finger_$account';

  /// The account's PIN was just given: from now on the fingers and faces this
  /// phone knows today open its money.
  Future<void> bind(String account) async {
    String? mark;
    try {
      mark = await _phone.invokeMethod<String>('fingerMark', _name(account));
    } catch (_) {
      // Said below.
    }
    if (mark == null || mark.isEmpty) {
      throw const PhoneLockFault(
        'This phone cannot keep a fingerprint or face safely enough for '
        'money. Use your PIN.',
      );
    }
    await storage.write(key: markKey(account), value: mark);
  }

  /// Whether a finger or a face was vouched for by this account, and nothing
  /// was added since. Anything not known is no.
  Future<bool> holds(String account) async {
    final mark = await _mark(account);
    return mark != null && await _stillHolds(account, mark) == true;
  }

  /// True once, when it was vouched for and the phone's fingers or faces have
  /// changed since. It is given up at the same time.
  Future<bool> tookBack(String account) async {
    final mark = await _mark(account);
    if (mark == null || await _stillHolds(account, mark) != false) return false;
    await release(account);
    return true;
  }

  /// Asks for the finger or face that was vouched for. On Android it has to
  /// turn the key as well; null means that the usual question will do.
  Future<bool> Function()? asker(String account, String reason) =>
      defaultTargetPlatform != TargetPlatform.android
      ? null
      : () async =>
            await _phone.invokeMethod<bool>('askFinger', {
              'name': _name(account),
              'reason': reason,
            }) ??
            false;

  Future<void> release(String account) async {
    await storage.delete(key: markKey(account));
    try {
      await _phone.invokeMethod<void>('forgetFingerMark', _name(account));
    } catch (_) {
      // Without the stored mark the phone's own half opens nothing.
    }
  }

  Future<String?> _mark(String account) async {
    try {
      final mark = await storage.read(key: markKey(account));
      return mark == null || mark.isEmpty ? null : mark;
    } catch (_) {
      return null;
    }
  }

  /// Null when the phone did not answer.
  Future<bool?> _stillHolds(String account, String mark) async {
    try {
      return await _phone.invokeMethod<bool>('fingerMarkHolds', {
        'name': _name(account),
        'mark': mark,
      });
    } catch (_) {
      return null;
    }
  }
}
