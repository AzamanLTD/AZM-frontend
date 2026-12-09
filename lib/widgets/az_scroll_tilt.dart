import 'dart:math' as math;

import 'package:flutter/physics.dart';
import 'package:flutter/widgets.dart';

import 'package:azaman/theme/az_motion.dart';

/// Lets the items of a vertical scroller lean back with the speed of the
/// scroll and settle on the motion tokens' spring when it stops, like goods
/// on a shelf that sway as the shelf moves.
///
/// Wrap the scroller in [AzScrollTilt] and each item in [AzScrollTiltItem].
/// Under reduced motion nothing leans: the items are drawn as they are.
class AzScrollTilt extends StatefulWidget {
  const AzScrollTilt({super.key, required this.child, this.maxLean = 0.22});

  final Widget child;

  /// Largest lean, in radians, reached on a fast fling.
  final double maxLean;

  @override
  State<AzScrollTilt> createState() => _AzScrollTiltState();
}

class _AzScrollTiltState extends State<AzScrollTilt>
    with SingleTickerProviderStateMixin {
  // Unbounded so the settling spring may overshoot through zero.
  late final AnimationController _lean = AnimationController.unbounded(
    vsync: this,
  );
  bool _travel = true;
  SpringDescription _spring = AzMotionTokens.defaultSpring;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _travel = AzMotion.of(context).travel;
    _spring = AzMotion.tokens(context).spring;
    if (!_travel) {
      _lean
        ..stop()
        ..value = 0;
    }
  }

  @override
  void dispose() {
    _lean.dispose();
    super.dispose();
  }

  bool _onScroll(ScrollNotification n) {
    if (!_travel || n.depth != 0 || n.metrics.axis != Axis.vertical) {
      return false;
    }
    if (n is ScrollUpdateNotification) {
      final delta = n.scrollDelta ?? 0;
      // About 40 logical pixels a frame is a hard fling: full lean.
      final target = (delta / 40).clamp(-1.0, 1.0) * widget.maxLean;
      // Ease toward the target so a jittery finger does not shake the shelf.
      _lean.stop();
      _lean.value = _lean.value + (target - _lean.value) * 0.35;
    } else if (n is ScrollEndNotification) {
      _settle();
    }
    return false;
  }

  void _settle() {
    if (_lean.value == 0) return;
    _lean.animateWith(SpringSimulation(_spring, _lean.value, 0, 0));
  }

  @override
  Widget build(BuildContext context) {
    return NotificationListener<ScrollNotification>(
      onNotification: _onScroll,
      child: _AzScrollTiltScope(lean: _lean, child: widget.child),
    );
  }
}

class _AzScrollTiltScope extends InheritedWidget {
  const _AzScrollTiltScope({required this.lean, required super.child});

  final Animation<double> lean;

  @override
  bool updateShouldNotify(_AzScrollTiltScope oldWidget) =>
      lean != oldWidget.lean;
}

/// One item that leans with its [AzScrollTilt]. Outside one, or with no
/// lean, it draws its child untouched.
class AzScrollTiltItem extends StatelessWidget {
  const AzScrollTiltItem({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final scope = context
        .dependOnInheritedWidgetOfExactType<_AzScrollTiltScope>();
    if (scope == null) return child;
    return AnimatedBuilder(
      animation: scope.lean,
      child: child,
      builder: (context, child) {
        final lean = scope.lean.value;
        if (lean.abs() < 0.0005) return child!;
        return Transform(
          key: const ValueKey('az-scroll-tilt-lean'),
          alignment: lean > 0 ? Alignment.bottomCenter : Alignment.topCenter,
          transform: Matrix4.identity()
            ..setEntry(3, 2, 0.0012)
            ..rotateX(lean)
            ..scaleByDouble(
              1 - 0.04 * math.min(lean.abs() / 0.22, 1),
              1 - 0.04 * math.min(lean.abs() / 0.22, 1),
              1,
              1,
            ),
          child: child,
        );
      },
    );
  }
}
