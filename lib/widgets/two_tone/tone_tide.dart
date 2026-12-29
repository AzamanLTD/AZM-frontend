import 'dart:math' as math;

import 'package:flutter/material.dart';

/// Two short, offset swells. Heights are in screen coordinates so the next
/// page can pick up the entire surface, even halfway through a reversal.
class TideFrame {
  TideFrame(this.back, this.front);
  static const segments = 32;
  final List<double> back, front;

  factory TideFrame.flat(double level) => TideFrame(
    List.filled(segments + 1, level),
    List.filled(segments + 1, level),
  );

  TideFrame towards(double level, double t, int direction) {
    if (t <= 0) return this;
    if (t >= 1) return TideFrame.flat(level);
    final q = 1 - t;
    final carry = q * q * q * (1 - 2.8 * t);
    final strength = math.sin(math.pi * t) * (1.27 - .87 * t);
    List<double> trace(List<double> from, bool near) {
      final phaseShift = direction * (near ? 0.58 : 0.73) * t;
      final echo = 6 * math.sin(math.pi * t * 3.2 + (near ? 0.9 : 0));
      return List.generate(segments + 1, (i) {
        final phase =
            2 * math.pi * (i / segments * 1.16 - phaseShift) +
            (near ? 1.55 : 0);
        final crest =
            (near ? 15 : 19) * math.sin(phase) + 4 * math.sin(2 * phase + .8);
        return level +
            (from[i] - level) * carry +
            strength * ((near ? 3 : -9) + crest + echo);
      }, growable: false);
    }

    return TideFrame(trace(back, false), trace(front, true));
  }
}

/// Lives above the navigator. A single clock drives the incoming page's
/// background paints. At rest the page uses its original decoration.
class ToneTideHost extends StatefulWidget {
  const ToneTideHost({super.key, required this.child, required this.enabled});
  final Widget child;
  final bool enabled;
  static const duration = Duration(milliseconds: 540);

  static void switchTab(BuildContext context, int direction) {
    final host = context.getInheritedWidgetOfExactType<_TideScope>()?.host;
    if (host == null) return;
    final route = ModalRoute.of(context);
    host.start(route, route, direction);
  }

  @override
  State<ToneTideHost> createState() => _Host();
}

class _TideScope extends InheritedWidget {
  const _TideScope(this.host, {required super.child});
  final _Host host;
  @override
  bool updateShouldNotify(_TideScope oldWidget) => host != oldWidget.host;
}

class _Host extends State<ToneTideHost> with SingleTickerProviderStateMixin {
  late final clock =
      AnimationController(
        vsync: this,
        duration: ToneTideHost.duration,
        value: 1,
      )..addStatusListener((status) {
        if (status == AnimationStatus.completed) {
          origin = null;
          target = null;
        }
      });
  final anchors = <_Layer>{};
  Route<dynamic>? target;
  TideFrame? origin;
  int direction = 1;
  Size? viewport;
  bool enabled = false;

  void start(Route<dynamic>? from, Route<dynamic>? to, int sign) {
    if (!enabled || from == null || to == null) return;
    TideFrame? saved;
    for (final layer in anchors) {
      if (layer.route != from || !layer.visible || !layer.mounted) continue;
      final box = layer.box;
      if (box == null || box.size.width < (viewport?.width ?? 0) * .7) continue;
      final h = layer.level(box);
      if (!h.isFinite || h <= 0 || h >= (viewport?.height ?? 0)) continue;
      saved = origin != null && target == from && clock.isAnimating
          ? origin!.towards(h, clock.value, direction)
          : TideFrame.flat(h);
      break;
    }
    if (saved == null) {
      finish();
      return;
    }
    target = to;
    origin = saved;
    direction = sign;
    clock.forward(from: 0);
  }

  void finish() {
    origin = null;
    target = null;
    if (clock.value != 1) clock.value = 1;
  }

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    enabled =
        widget.enabled &&
        !MediaQuery.disableAnimationsOf(context) &&
        !MediaQuery.accessibleNavigationOf(context);
    if (!enabled || viewport != size) finish();
    viewport = size;
    return _TideScope(this, child: widget.child);
  }

  @override
  void dispose() {
    clock.dispose();
    super.dispose();
  }
}

/// Sheets, dialogs and the interactive back swipe keep native behaviour.
class ToneTideObserver extends NavigatorObserver {
  _Host? get _host =>
      navigator?.context.getInheritedWidgetOfExactType<_TideScope>()?.host;
  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    if (route is PageRoute && previousRoute is PageRoute) {
      _host?.start(previousRoute, route, 1);
    }
  }

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) {
    if (route is PageRoute &&
        previousRoute is PageRoute &&
        navigator?.userGestureInProgress != true) {
      _host?.start(route, previousRoute, -1);
    }
  }
}

/// A clipped, pointer-transparent piece of the same wave. One piece per
/// page acts as its measurement anchor. No layout values are animated.
class ToneTide extends StatefulWidget {
  const ToneTide({
    super.key,
    required this.upper,
    required this.lower,
    this.fromBottom,
    this.fromTop,
    this.anchor = false,
  }) : assert((fromBottom == null) != (fromTop == null));
  final Color upper, lower;
  final double? fromBottom, fromTop;
  final bool anchor;

  /// A backdrop behind a variable-height panel or pinned header borrows
  /// that page's measured join. It never guesses from viewport fractions.
  const ToneTide.backdrop({super.key, required this.upper, required this.lower})
    : fromTop = null,
      fromBottom = null,
      anchor = false;

  @override
  State<ToneTide> createState() => _Layer();
}

class _Layer extends State<ToneTide> {
  _Host? host;
  ModalRoute<dynamic>? route;
  bool visible = false;
  RenderBox? get box {
    final b = context.findRenderObject();
    return b is RenderBox && b.attached && b.hasSize && !b.size.isEmpty
        ? b
        : null;
  }

  double level(RenderBox b) {
    if (widget.fromTop == null && widget.fromBottom == null) {
      final owner = host;
      if (owner != null) {
        for (final anchor in owner.anchors) {
          if (anchor.route != route || !anchor.visible || !anchor.mounted) {
            continue;
          }
          final measured = anchor.box;
          if (measured != null) return anchor.level(measured);
        }
      }
      return double.nan;
    }
    return b
        .localToGlobal(
          Offset(0, widget.fromTop ?? b.size.height - widget.fromBottom!),
        )
        .dy;
  }

  @override
  void deactivate() {
    host?.anchors.remove(this);
    super.deactivate();
  }

  @override
  void activate() {
    super.activate();
    if (widget.anchor && visible) host?.anchors.add(this);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    host?.anchors.remove(this);
    host = context.dependOnInheritedWidgetOfExactType<_TideScope>()?.host;
    visible = host != null && TickerMode.valuesOf(context).enabled;
    route = host == null ? null : ModalRoute.of(context);
    if (widget.anchor && visible) host?.anchors.add(this);
  }

  @override
  void didUpdateWidget(ToneTide oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.anchor == widget.anchor) return;
    host?.anchors.remove(this);
    if (widget.anchor && visible) host?.anchors.add(this);
  }

  @override
  void dispose() {
    host?.anchors.remove(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final owner = host;
    if (owner == null || !visible) return const SizedBox.expand();
    return IgnorePointer(
      child: RepaintBoundary(
        child: CustomPaint(
          painter: _WavePaint(this, owner, widget.upper, widget.lower),
          child: const SizedBox.expand(),
        ),
      ),
    );
  }
}

class _WavePaint extends CustomPainter {
  _WavePaint(this.layer, this.host, this.upper, this.lower)
    : super(repaint: host.clock);
  final _Layer layer;
  final _Host host;
  final Color upper, lower;
  @override
  void paint(Canvas canvas, Size size) {
    if (!host.enabled ||
        host.target != layer.route ||
        host.clock.value >= 1 ||
        !layer.mounted ||
        !layer.visible) {
      return;
    }
    final box = layer.box;
    final origin = host.origin;
    if (origin == null || box == null || size.isEmpty) return;
    final top = box.localToGlobal(Offset.zero).dy;
    final span = box.localToGlobal(Offset(0, size.height)).dy - top;
    final h = layer.level(box);
    if (!h.isFinite || !top.isFinite || !span.isFinite || span <= 0) return;
    final t = host.clock.value;
    final frame = origin.towards(h, t, host.direction);
    final fade =
        1 - Curves.easeInOut.transform(((t - .60) / .40).clamp(0.0, 1.0));
    final rect = Offset.zero & size;
    final pen = Paint();
    canvas.save();
    canvas.clipRect(rect);
    // Paint three contiguous bands directly. Crossings hide the pale
    // edge behind the deeper colour. No full-screen offscreen buffer.
    final scale = size.height / span;
    final dx = size.width / TideFrame.segments;
    final sky = Path()..moveTo(0, 0);
    final crest = Path();
    final water = Path()..moveTo(0, size.height);
    for (var i = 0; i <= TideFrame.segments; i++) {
      final front = (frame.front[i] - top) * scale;
      final back = math.min(front, (frame.back[i] - top) * scale);
      final x = i * dx;
      sky.lineTo(x, back + .5);
      if (i == 0) {
        crest.moveTo(x, back);
      } else {
        crest.lineTo(x, back);
      }
      water.lineTo(x, front);
    }
    for (var i = TideFrame.segments; i >= 0; i--) {
      crest.lineTo(i * dx, (frame.front[i] - top) * scale + .5);
    }
    sky.lineTo(size.width, 0);
    water.lineTo(size.width, size.height);
    canvas.drawPath(sky..close(), pen..color = upper.withValues(alpha: fade));
    canvas.drawPath(
      crest..close(),
      pen..color = Color.lerp(upper, lower, .5)!.withValues(alpha: fade),
    );
    canvas.drawPath(water..close(), pen..color = lower.withValues(alpha: fade));
    canvas.restore();
  }

  @override
  bool shouldRepaint(_WavePaint old) =>
      old.host != host ||
      old.layer != layer ||
      old.upper != upper ||
      old.lower != lower;
}

/// Scroll fades sit above the rows. Bring them back with the original
/// seam so they never stamp a straight line through a moving crest.
class TideRestingEdge extends StatelessWidget {
  const TideRestingEdge({super.key, required this.child});
  final Widget child;
  @override
  Widget build(BuildContext context) {
    final host = context.dependOnInheritedWidgetOfExactType<_TideScope>()?.host;
    if (host == null || !TickerMode.valuesOf(context).enabled) return child;
    final route = ModalRoute.of(context);
    return AnimatedBuilder(
      animation: host.clock,
      child: child,
      builder: (_, edge) {
        final amount = host.target == route
            ? Curves.easeInOut.transform(
                ((host.clock.value - .60) / .40).clamp(0.0, 1.0),
              )
            : 1.0;
        return Opacity(opacity: amount, child: edge);
      },
    );
  }
}
