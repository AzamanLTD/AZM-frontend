// lib/router/push_taps.dart
// =============================================================================
// A tapped push notification.
//
// The tap can come while the app is open, from the background, or as the very
// thing that starts the app. In the last case the splash and sign-in run
// first; opening a page then would be undone by the hand-off to the app shell.
// So the tap waits here until the shell is up and someone is signed in, and
// opens from there.
//
// Nothing in here belongs to a widget: the push service keeps the callbacks
// for the life of the app, while the shell is rebuilt at every sign-in.
// =============================================================================

import 'package:flutter/foundation.dart';

import 'package:azaman/config.dart';
import 'package:azaman/router/app_router.dart' show openNotification;
import 'package:azaman/router/auth_guard.dart';
import 'package:azaman/widgets/contextual_nav_band.dart' show appShellBus;

abstract final class PushTaps {
  static Map<String, dynamic>? _held;

  static bool get hasPendingTap => _held != null;

  static bool get _canOpen =>
      appShellBus.engaged && (AuthGuard.isAuthenticated || AppConfig.demoMode);

  /// The member tapped a notification carrying [data].
  static void tapped(Map<String, dynamic> data) {
    if (_canOpen) {
      openNotification(data);
    } else {
      _held = data;
    }
  }

  /// The shell is on screen: open the tap that was waiting for it, once.
  static void shellReady() {
    final held = _held;
    if (held == null || !_canOpen) return;
    _held = null;
    openNotification(held);
  }

  /// A tap of the person who left is not for the next one.
  static void forget() => _held = null;

  @visibleForTesting
  static void clearForTest() => _held = null;
}
