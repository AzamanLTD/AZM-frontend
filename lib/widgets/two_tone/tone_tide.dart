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
    // Start with zero vertical velocity. Take just over half the beat to
    // reach the new height, then give back a little of the displacement.
    // A longer clock alone would still throw most of the travel into frame one.
    final q = 1 - (t / .53).clamp(0.0, 1.0);
    final rebound = math.sin(math.pi * ((t - .39) / .46).clamp(0.0, 1.0));
    final carry = q * q * q * (4 - 3 * q) - .034 * rebound * rebound;
    final strength = math.sin(math.pi * t) * (1.22 - .74 * t);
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

/// Lives above the navigator. A single clock drives the two pages'
/// background paints. At rest the page uses its original decoration.
class ToneTideHost extends StatefulWidget {
  const ToneTideHost({super.key, required this.child, required this.enabled});
  final Widget child;
  final bool enabled;
  static const duration = Duration(milliseconds: 660);

  /// Regular pushes share a stationary backdrop as soon as the destination
  /// has registered its boundary. Full-screen custom gestures opt out.
  static bool sharesRoute(BuildContext context, Route<dynamic> route) {
    final host = context.getInheritedWidgetOfExactType<_TideScope>()?.host;
    return host != null &&
        host.participates(route) &&
        host.source != host.target &&
        host.anchors.any(
          (a) => a.route == host.target && a.visible && a.mounted,
        );
  }

  /// Snapshot the departing sheet before the destination starts loading.
  static double? departureFraction(BuildContext context) {
    final host = context.getInheritedWidgetOfExactType<_TideScope>()?.host;
    final bounds = host?.surfaceBounds;
    final wave = host?.origin;
    if (bounds == null ||
        wave == null ||
        bounds.height <= 0 ||
        host?.direction != 1) {
      return null;
    }
    return ((wave.front[TideFrame.segments ~/ 2] - bounds.top) / bounds.height)
        .clamp(0.0, 1.0);
  }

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
          clearTrip();
        }
      });
  final anchors = <_Layer>{};
  Route<dynamic>? source, target;
  Color? startUpper, startLower;
  void clearTrip() {
    _sample = null;
    origin = null;
    source = target = null;
    startUpper = startLower = null;
  }

  // Ask at paint time so a newly pushed destination has had its first
  // layout. Both pages use the same measured edge during a route overlap.
  _Layer? get destination {
    for (final a in anchors) {
      if (a.route == target && a.visible && a.mounted && a.box != null) {
        return a;
      }
    }
    return null;
  }

  bool participates(Route<dynamic>? route) =>
      enabled && origin != null && (route == target || route == source);

  double get tint =>
      Curves.easeInOut.transform((clock.value / .56).clamp(0.0, 1.0));

  // Each strip paints just its own rectangle. Compute the geometry once
  // for all visible strips, including during a route crossfade.
  TideFrame? _sample;
  double? _progress, _height;
  TideFrame frame(double height) {
    if (_sample == null || _progress != clock.value || _height != height) {
      _progress = clock.value;
      _height = height;
      _sample = origin!.towards(height, clock.value, direction);
    }
    return _sample!;
  }

  TideFrame? origin;
  int direction = 1;
  Size? viewport;
  Rect? surfaceBounds;
  bool enabled = false;

  void start(Route<dynamic>? from, Route<dynamic>? to, int sign) {
    if (!enabled || from == null || to == null) return;
    // On desktop a phone-width navigator can be narrower than its window.
    // Use the actual host rectangle for visibility and horizontal sampling.
    final hostBox = context.findRenderObject();
    surfaceBounds = hostBox is RenderBox && hostBox.attached && hostBox.hasSize
        ? hostBox.localToGlobal(Offset.zero) & hostBox.size
        : Offset.zero & (viewport ?? Size.zero);
    final bounds = surfaceBounds!;
    TideFrame? saved;
    for (final layer in anchors) {
      if (layer.route != from || !layer.visible || !layer.mounted) continue;
      final box = layer.box;
      if (box == null || box.size.width < bounds.width * .7) continue;
      final h = layer.level(box);
      if (!h.isFinite || h <= bounds.top || h >= bounds.bottom) continue;
      final continuing = origin != null && target == from && clock.isAnimating;
      startUpper = continuing
          ? Color.lerp(startUpper, layer.widget.upper, tint)
          : layer.widget.upper;
      startLower = continuing
          ? Color.lerp(startLower, layer.widget.lower, tint)
          : layer.widget.lower;
      saved = continuing
          ? origin!.towards(h, clock.value, direction)
          : TideFrame.flat(h);
      break;
    }
    if (saved == null) {
      finish();
      return;
    }
    source = from;
    target = to;
    _sample = null;
    origin = saved;
    direction = sign;
    clock.forward(from: 0);
  }

  void finish() {
    clearTrip();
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
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) {
    if (oldRoute is PageRoute && newRoute is PageRoute) {
      _host?.start(oldRoute, newRoute, 1);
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
    assert(widget.anchor);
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
    if (!host.participates(layer.route) ||
        host.clock.value >= 1 ||
        !layer.mounted ||
        !layer.visible) {
      return;
    }
    final box = layer.box;
    final origin = host.origin;
    if (origin == null || box == null || size.isEmpty) return;
    final start = box.localToGlobal(Offset.zero);
    final end = box.localToGlobal(size.bottomRight(Offset.zero));
    final top = start.dy;
    final span = end.dy - top;
    final width = end.dx - start.dx;
    if (!width.isFinite || width <= 0 || !start.dx.isFinite) return;
    final anchor = host.destination;
    if (anchor == null) return;
    final h = anchor.level(anchor.box!);
    final skyColor = Color.lerp(
      host.startUpper,
      anchor.widget.upper,
      host.tint,
    )!;
    final waterColor = Color.lerp(
      host.startLower,
      anchor.widget.lower,
      host.tint,
    )!;
    if (!h.isFinite || !top.isFinite || !span.isFinite || span <= 0) return;
    final t = host.clock.value;
    final frame = host.frame(h);
    final fade = host.target != layer.route
        ? 1.0
        : 1 - Curves.easeInOut.transform(((t - .68) / .32).clamp(0.0, 1.0));
    // Adjacent slivers may meet halfway through a physical pixel.
    // Overlap by one logical pixel, including the hard clip at the join.
    final rect = (Offset.zero & size).inflate(1);
    final pen = Paint();
    canvas.save();
    canvas.clipRect(rect);
    // Paint three contiguous bands directly. Crossings hide the pale
    // edge behind the deeper colour. No full-screen offscreen buffer.
    final scale = size.height / span;
    // A page can still be sliding or scaling. Sample the wave in screen
    // space along both axes so its crests stay registered behind the text.
    final bounds = host.surfaceBounds!;
    final step = bounds.width / TideFrame.segments;
    final sx = size.width / width;
    double xAt(int i) => (bounds.left + i * step - start.dx) * sx;
    final left = math.min(0.0, xAt(0));
    final right = math.max(size.width, xAt(TideFrame.segments));
    final sky = Path()..moveTo(left, rect.top);
    final crest = Path();
    final water = Path()..moveTo(left, rect.bottom);
    for (var i = 0; i <= TideFrame.segments; i++) {
      final front = (frame.front[i] - top) * scale;
      final back = math.min(front, (frame.back[i] - top) * scale);
      final x = i == 0
          ? left
          : i == TideFrame.segments
          ? right
          : xAt(i);
      // Underpaint the antialiased edge so the outgoing background
      // cannot change the colour of a pixel on the incoming crest.
      sky.lineTo(x, back + 2);
      if (i == 0) {
        crest.moveTo(x, back);
      } else {
        crest.lineTo(x, back);
      }
      water.lineTo(x, front);
    }
    for (var i = TideFrame.segments; i >= 0; i--) {
      final x = i == 0
          ? left
          : i == TideFrame.segments
          ? right
          : xAt(i);
      crest.lineTo(x, (frame.front[i] - top) * scale + 2);
    }
    sky.lineTo(right, rect.top);
    water.lineTo(right, rect.bottom);
    canvas.drawPath(
      sky..close(),
      pen..color = skyColor.withValues(alpha: fade),
    );
    canvas.drawPath(
      crest..close(),
      pen
        ..color = Color.lerp(skyColor, waterColor, .5)!.withValues(alpha: fade),
    );
    canvas.drawPath(
      water..close(),
      pen..color = waterColor.withValues(alpha: fade),
    );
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
        final amount = host.participates(route)
            ? Curves.easeInOut.transform(
                ((host.clock.value - .68) / .32).clamp(0.0, 1.0),
              )
            : 1.0;
        return Opacity(opacity: amount, child: edge);
      },
    );
  }
}

/// Only foreground content moves. Ground, upper fill and the two crests
/// stay in screen coordinates. Let labels arrive a beat before the list
/// without crossfading through the previous page. Keep the same element tree
/// when interrupting motion, hiding a tab or changing accessibility settings.
class TideArrival extends StatelessWidget {
  const TideArrival({super.key, required this.child, this.lower = false});
  final Widget child;
  final bool lower;

  @override
  Widget build(BuildContext context) {
    final host = context.dependOnInheritedWidgetOfExactType<_TideScope>()?.host;
    if (host == null) return child;
    final active = TickerMode.valuesOf(context).enabled;
    final route = ModalRoute.of(context);
    return AnimatedBuilder(
      animation: active ? host.clock : const AlwaysStoppedAnimation(1.0),
      child: child,
      builder: (_, content) {
        final arriving =
            active && host.target == route && host.participates(route);
        final t = arriving ? host.clock.value : 1.0;
        final progress = lower
            ? const Interval(.035, .72, curve: Curves.easeOutCubic).transform(t)
            : const Interval(0, .59, curve: Curves.easeOutCubic).transform(t);
        final remaining = 1 - progress;
        final tab = host.source == host.target;
        final distance = tab ? 1.0 : .7;
        final shift = lower
            ? Offset(0, 14 * remaining * distance)
            : Offset(host.direction * 9 * remaining * distance, 0);
        return Transform.translate(
          offset: shift,
          child: Opacity(opacity: 1 - .82 * remaining, child: content),
        );
      },
    );
  }
}
