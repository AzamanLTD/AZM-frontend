// lib/widgets/notification_pull_down.dart
// =============================================================================
// PULL THE TOP DOWN FOR THE NOTIFICATION CENTRE.
//
// The top of Home, Chats and Marketplace: a finger that slides down anywhere on
// it draws the notification centre after it (owner, 26 Dec 2026: so nobody has
// to go back to Home for it). Taps, sideways swipes, and anything inside that
// moves up and down on its own keep working as they are.
// =============================================================================

import 'package:flutter/material.dart';

import 'package:azaman/utils/azaman_haptics.dart';
import 'package:azaman/widgets/notification_overlay.dart';

class NotificationPullDown extends StatefulWidget {
  const NotificationPullDown({super.key, required this.child});

  final Widget child;

  /// Drag distance that maps to a fully revealed notification centre.
  static const double _openFraction = 0.55;

  /// The reveal fraction at which a release commits to opening.
  static const double _commitReveal = 0.4;

  /// A deliberate downward pull commits at lower distance.
  static const double _commitVelocity = 700;

  @override
  State<NotificationPullDown> createState() => _NotificationPullDownState();
}

class _NotificationPullDownState extends State<NotificationPullDown> {
  NotificationRevealController? _reveal;
  double _dragDy = 0;
  bool _commitArmed = false;

  /// The raw pointer that owns the live reveal session, and the
  /// cancellation flag it raises. Flutter delivers an ACCEPTED drag's
  /// PointerCancelEvent as onDragEnd (indistinguishable from a release
  /// at the gesture level), so the raw Listener below marks the cancel
  /// first: it sits DEEPER in the subtree, so its handleEvent runs before
  /// the recognizer's end callback within the same event dispatch. The end
  /// handler then funnels to the cancel path.
  int? _sessionPointer;
  bool _pointerCancelled = false;

  void _onPointerDown(PointerDownEvent e) {
    _sessionPointer ??= e.pointer;
  }

  void _onPointerUp(PointerUpEvent e) {
    // A tap or a sideways swipe that never became a pull.
    if (_reveal == null && e.pointer == _sessionPointer) _sessionPointer = null;
  }

  void _onPointerCancel(PointerCancelEvent e) {
    if (e.pointer != _sessionPointer) return;
    if (_reveal != null) {
      _pointerCancelled = true;
    } else {
      _sessionPointer = null;
    }
  }

  @override
  void dispose() {
    // An interrupted gesture (route change, lifecycle, pointer loss) must
    // never leave a half-revealed panel behind: settle it closed, once the
    // tree that is being taken down has settled.
    final interrupted = _reveal;
    _reveal = null;
    if (interrupted != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) => interrupted.cancel());
    }
    super.dispose();
  }

  double get _openDistance =>
      MediaQuery.sizeOf(context).height * NotificationPullDown._openFraction;

  void _onDragStart(DragStartDetails _) {
    if (_reveal != null) return;
    _dragDy = 0;
    _commitArmed = false;
    _pointerCancelled = false;
  }

  void _onDragUpdate(DragUpdateDetails d) {
    _dragDy += d.primaryDelta ?? 0;
    // The panel comes with the first move down, not with the touch: a tap on
    // an empty part of the top starts a drag too.
    if (_reveal == null && _dragDy > 0) {
      _reveal = NotificationOverlay.beginReveal(context);
    }
    final s = _reveal;
    if (s == null) {
      _dragDy = 0;
      return;
    }
    if (_dragDy < 0) _dragDy = 0; // the reveal never dips below closed
    final r = (_dragDy / _openDistance).clamp(0.0, 1.0);
    // One threshold haptic when the pull crosses the commit boundary:
    // the same "meaningful interaction" rule Home's handoff uses.
    if (!_commitArmed && r >= NotificationPullDown._commitReveal) {
      _commitArmed = true;
      AzamanHaptics.threshold();
    } else if (_commitArmed && r < NotificationPullDown._commitReveal) {
      _commitArmed = false;
    }
    s.update(r);
  }

  void _onDragEnd(DragEndDetails d) {
    final s = _reveal;
    _reveal = null;
    _sessionPointer = null;
    if (s == null) return;
    // A raw pointer cancellation (system interruption) arrived with this
    // same event: funnel to the cancel path. Never commit on a lost
    // pointer, regardless of threshold or velocity.
    if (_pointerCancelled) {
      s.cancel();
      return;
    }
    final v = d.primaryVelocity ?? 0;
    final r = (_dragDy / _openDistance).clamp(0.0, 1.0);
    if (_commitArmed ||
        r >= NotificationPullDown._commitReveal ||
        v > NotificationPullDown._commitVelocity) {
      s.commit(v);
    } else {
      s.cancel(v);
    }
  }

  void _onDragCancel() {
    final s = _reveal;
    _reveal = null;
    _sessionPointer = null;
    _pointerCancelled = false;
    s?.cancel();
  }

  @override
  Widget build(BuildContext context) => GestureDetector(
    behavior: HitTestBehavior.opaque,
    onVerticalDragStart: _onDragStart,
    onVerticalDragUpdate: _onDragUpdate,
    onVerticalDragEnd: _onDragEnd,
    onVerticalDragCancel: _onDragCancel,
    // Raw pointer plumbing (see [_sessionPointer]): deeper than the
    // GestureDetector so its cancel marks the session BEFORE the
    // recognizer's end callback reads the flag.
    child: Listener(
      // Opaque: the top is sparsely hit-testable, and deferToChild would
      // starve the listener of the raw events.
      behavior: HitTestBehavior.opaque,
      onPointerDown: _onPointerDown,
      onPointerUp: _onPointerUp,
      onPointerCancel: _onPointerCancel,
      child: widget.child,
    ),
  );
}
