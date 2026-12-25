// =============================================================================
// AZAMAN — THE WHOLE-APP LOCK
//
// A choice kept on this phone, for one account: the app asks for a finger, a
// face or the Azaman PIN when it is opened, and again when it was left for
// longer than the person chose.
//
// Rules held here:
//
//   * it locks what is on screen, it never closes it. The page underneath stays
//     alive, so what was being typed is there after the unlock;
//   * a person who has just signed in has just proved who they are and is not
//     asked again;
//   * signing out ends the lock on screen: there is nothing left behind it;
//   * a call that is ringing or running is never covered;
//   * the phone's own sheet (fingerprint, passcode) moves the app to the
//     background for a moment, and that is not leaving.
//
// This is a curtain in front of a signed-in app. It is not the sign-in, and the
// server does not know about it.
// =============================================================================

import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:azaman/services/biometric_service.dart';

/// How long the app may be left before it locks.
const kAppLockWaits = <Duration>[
  Duration.zero,
  Duration(minutes: 1),
  Duration(minutes: 5),
  Duration(minutes: 15),
  Duration(hours: 1),
];

const kAppLockDefaultWait = Duration(minutes: 1);

String appLockWaitWords(Duration wait) => switch (wait.inMinutes) {
  0 => 'At once',
  1 => '1 minute',
  60 => '1 hour',
  final m => '$m minutes',
};

String appLockKey(String userId) => 'az_app_lock.$userId';
String appLockWaitKey(String userId) => 'az_app_lock_after.$userId';

class AppLock extends ChangeNotifier {
  AppLock({DateTime Function()? now, bool Function()? sheetUp})
    : _now = now ?? DateTime.now,
      _sheetUp = sheetUp ?? (() => BiometricService.sheetUp);

  final DateTime Function() _now;
  final bool Function() _sheetUp;

  String? _userId;
  bool _seenAnyone = false;
  bool _seenSignedOut = false;

  bool _on = false;
  Duration _wait = kAppLockDefaultWait;
  bool _locked = false;
  bool _reading = false;
  int _generation = 0;

  DateTime? _leftAt;
  bool _proving = false;
  bool _onCall = false;
  bool _disposed = false;

  /// The person turned the lock on for this account on this phone.
  bool get on => _on;
  Duration get wait => _wait;

  /// The app is locked, whether or not a call is in front of it.
  bool get locked => _locked;

  /// Cover the app now. While the choice is still being read the app is covered
  /// too, or its pages would show for a moment before the lock.
  bool get covers => (_locked || _reading) && !_onCall;

  /// Locked and able to say so; false while the choice is still being read.
  bool get asks => _locked;

  /// Somewhere in the app the phone's own sheet is up.
  bool get proving => _proving || _sheetUp();
  set proving(bool value) => _proving = value;

  /// Says who is signed in. [signedOut] is true only when it is known that
  /// nobody is, not while a session is being checked.
  Future<void> identity(String? userId, {required bool signedOut}) async {
    if (userId == null) {
      if (!signedOut) return;
      _seenSignedOut = true;
      if (_userId == null && !_locked) return;
      _generation++;
      _userId = null;
      _on = false;
      _wait = kAppLockDefaultWait;
      _locked = false;
      _reading = false;
      _leftAt = null;
      _tell();
      return;
    }
    if (userId == _userId) return;
    // Only the session the app opened with has not been proved: every later one
    // came through a sign-in in this run.
    final opened = !_seenAnyone && !_seenSignedOut;
    _seenAnyone = true;
    _userId = userId;
    final generation = ++_generation;
    _locked = false;
    _on = false;
    _leftAt = null;
    if (opened) {
      _reading = true;
      _tell();
    }
    var on = false;
    var wait = kAppLockDefaultWait;
    try {
      final prefs = await SharedPreferences.getInstance().timeout(
        const Duration(seconds: 2),
      );
      on = prefs.getBool(appLockKey(userId)) ?? false;
      final seconds = prefs.getInt(appLockWaitKey(userId));
      if (seconds != null) {
        wait = kAppLockWaits.firstWhere(
          (w) => w.inSeconds == seconds,
          orElse: () => kAppLockDefaultWait,
        );
      }
    } catch (_) {
      // Phone storage did not answer: nobody can say there is a lock, and
      // nobody may be shut out of their own account for it.
    }
    if (generation != _generation) return;
    _on = on;
    _wait = wait;
    _reading = false;
    _locked = opened && on;
    _tell();
  }

  /// The longest the phone's own sheet excuses being away.
  static const _sheetTime = Duration(minutes: 2);

  /// The app went to the background or was closed.
  void left() {
    if (!_on || _userId == null) return;
    _leftAt ??= _now();
    if (proving) return;
    if (_wait == Duration.zero && !_locked) {
      _locked = true;
      _tell();
    }
  }

  /// The app is in front again.
  void returned() {
    final at = _leftAt;
    _leftAt = null;
    if (at == null || !_on || _locked) return;
    final away = _now().difference(at);
    if (proving && !away.isNegative && away < _sheetTime) return;
    // A clock that went backwards cannot say how long it was.
    if (away >= _wait || away.isNegative) {
      _locked = true;
      _tell();
    }
  }

  /// A call is ringing or running.
  set onCall(bool value) {
    if (_onCall == value) return;
    _onCall = value;
    _tell();
  }

  /// The person proved it is them.
  void unlock() {
    if (!_locked) return;
    _locked = false;
    _leftAt = null;
    _tell();
  }

  /// Turns the lock on or off. The caller has the proof. False when the phone
  /// did not keep it, and then nothing has changed.
  Future<bool> setOn(bool value) async {
    final userId = _userId;
    if (userId == null) return false;
    final kept = await _keep((p) => p.setBool(appLockKey(userId), value));
    if (!kept || userId != _userId) return false;
    _on = value;
    if (!value) _locked = false;
    _tell();
    return true;
  }

  Future<bool> setWait(Duration value) async {
    final userId = _userId;
    if (userId == null) return false;
    final kept = await _keep(
      (p) => p.setInt(appLockWaitKey(userId), value.inSeconds),
    );
    if (!kept || userId != _userId) return false;
    _wait = value;
    _tell();
    return true;
  }

  Future<bool> _keep(Future<bool> Function(SharedPreferences) write) async {
    try {
      return await write(await SharedPreferences.getInstance());
    } catch (_) {
      return false;
    }
  }

  void _tell() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}

final appLockProvider = ChangeNotifierProvider<AppLock>((ref) => AppLock());
