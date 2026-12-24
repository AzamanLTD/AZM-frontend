// =============================================================================
// AZAMAN — WHICH WAY UP
//
// A phone stays upright: the app's pages are drawn for a tall screen, and a
// page that turns while someone is lying down or paying is only in the way.
// Two things may still turn: a tablet, always, and on a phone a picture or a
// video shown full screen ([ScreenMayTurn]).
//
// The same rule is set natively, so the app is already upright while it
// starts: MainActivity.kt on Android, Info.plist and AppDelegate.swift on
// iPhone.
// =============================================================================

import 'dart:async';
import 'dart:ui' show Display;

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

abstract final class ScreenTurning {
  /// The width Android and the app's own layouts call a tablet.
  static const double tabletShortestSide = 600;

  static int _mayTurn = 0;
  static List<DeviceOrientation>? _asked;

  /// Whether [display] belongs to a tablet, or null while its size is not
  /// known yet.
  static bool? isTablet(Display? display) {
    if (display == null || display.size.isEmpty) return null;
    final logical = display.size / display.devicePixelRatio;
    return logical.shortestSide >= tabletShortestSide;
  }

  static Display? get _display =>
      WidgetsBinding.instance.platformDispatcher.views.firstOrNull?.display;

  /// Asks the phone for the orientations allowed right now. Cheap to repeat:
  /// nothing is sent when nothing changed.
  static Future<void> apply() async {
    // An unknown size is treated as a phone; the first metrics put it right.
    final free = _mayTurn > 0 || (isTablet(_display) ?? false);
    final wanted = free
        ? const <DeviceOrientation>[] // whatever the system allows
        : const [DeviceOrientation.portraitUp];
    if (identical(wanted, _asked)) return;
    _asked = wanted;
    await SystemChrome.setPreferredOrientations(wanted);
  }

  static void _enter() {
    _mayTurn++;
    unawaited(apply());
  }

  static void _leave() {
    _mayTurn--;
    unawaited(apply());
  }

  @visibleForTesting
  static void reset() {
    _mayTurn = 0;
    _asked = null;
  }
}

/// Keeps the rule true for the life of the app: a folding phone becomes a
/// tablet when it is opened.
class ScreenTurningHost extends StatefulWidget {
  const ScreenTurningHost({super.key, required this.child});

  final Widget child;

  @override
  State<ScreenTurningHost> createState() => _ScreenTurningHostState();
}

class _ScreenTurningHostState extends State<ScreenTurningHost>
    with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(ScreenTurning.apply());
  }

  @override
  void didChangeMetrics() => unawaited(ScreenTurning.apply());

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

/// Mixed into the state of a full-screen picture or video: while it is open
/// the phone may be turned, and it goes back upright when it closes.
mixin ScreenMayTurn<T extends StatefulWidget> on State<T> {
  @override
  void initState() {
    super.initState();
    ScreenTurning._enter();
  }

  @override
  void dispose() {
    ScreenTurning._leave();
    super.dispose();
  }
}
