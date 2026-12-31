import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'package:azaman/visual/az_tier.dart';

/// The mark is measured at the instant of selection. Enlarged text and
/// scrolling the welcome can both put it somewhere other than the centre.
class WelcomeMark extends StatelessWidget {
  const WelcomeMark({
    super.key,
    required this.paper,
    required this.ink,
    required this.child,
  });
  final Color paper;
  final Color ink;
  final Widget child;
  @override
  Widget build(BuildContext context) => child;
}

Rect? _bounds(GlobalKey key, RenderBox parent) {
  final box = key.currentContext?.findRenderObject();
  if (box is! RenderBox || !box.attached || !box.hasSize || box.size.isEmpty) {
    return null;
  }
  final bounds = MatrixUtils.transformRect(
    box.getTransformTo(parent),
    Offset.zero & box.size,
  );
  return bounds.isFinite && !bounds.isEmpty ? bounds : null;
}

/// This stack stays mounted after the entrance. Only the small overlay
/// repaints while the customer page lays itself out behind the water.
class BusinessTide extends StatefulWidget {
  const BusinessTide({
    super.key,
    required this.child,
    required this.source,
    required this.destination,
    required this.hideMark,
    required this.tier,
  });
  final GlobalKey source, destination;
  final ValueNotifier<bool> hideMark;
  final AzTier tier;
  final Widget child;
  @override
  State<BusinessTide> createState() => BusinessTideState();

  /// The receiving page marks its real header-to-content seam. This is
  /// measured after layout, including safe areas and scaled text.
  static GlobalKey? sheetKeyOf(BuildContext context) =>
      context.findAncestorStateOfType<BusinessTideState>()?._sheet;
}

class BusinessTideState extends State<BusinessTide>
    with SingleTickerProviderStateMixin {
  late final AnimationController _clock = AnimationController(vsync: this)
    ..addListener(() {
      // Blend the real face in at the landing position. This also covers a
      // merchant whose banner uses a different background under its logo.
      if (_active && _clock.value >= .88 && widget.hideMark.value) {
        widget.hideMark.value = false;
      }
    });
  final _sheet = GlobalKey();
  double? _sheetLevel;
  Rect? _from, _to;
  WelcomeMark? _mark;
  VoidCallback? _next;
  bool _active = false;

  void depart(VoidCallback next) {
    if (_active) return;
    final mark = widget.source.currentWidget;
    final box = context.findRenderObject();
    if (widget.tier == AzTier.still ||
        mark is! WelcomeMark ||
        box is! RenderBox ||
        !box.hasSize) {
      next();
      return;
    }
    _mark = mark;
    _from = _bounds(widget.source, box);
    if (_from?.overlaps(Offset.zero & box.size) != true) _from = null;
    _next = next;
    _active = true;
    widget.hideMark.value = widget.tier == AzTier.full && _from != null;
    _clock.duration = Duration(
      milliseconds: widget.tier == AzTier.full ? 740 : 180,
    );
    _clock.forward(from: 0).whenComplete(_finish);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_active) return;
      final stack = context.findRenderObject();
      if (stack is RenderBox) _to = _bounds(widget.destination, stack);
      if (_to == null) widget.hideMark.value = false;
      // The collapsing header replaces its estimated extent on frame two.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || !_active || stack is! RenderBox || !stack.hasSize) {
          return;
        }
        final edge = _bounds(_sheet, stack);
        if (edge == null || stack.size.height <= 0) return;
        // The marked edge begins where the header gives way to the sheet.
        final y = edge.top;
        if (y > 0 && y < stack.size.height) {
          _sheetLevel = y / stack.size.height;
        }
      });
    });
    setState(() {});
  }

  void _finish() {
    if (!mounted || !_active) return;
    final next = _next;
    widget.hideMark.value = false;
    setState(() {
      _active = false;
      _next = null;
      _mark = null;
      _from = null;
      _to = null;
      _sheetLevel = null;
    });
    next?.call();
  }

  @override
  void didUpdateWidget(BusinessTide oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_active && widget.tier != oldWidget.tier) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _finish());
    }
  }

  @override
  void dispose() {
    _clock.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Stack(
    fit: StackFit.expand,
    children: [
      IgnorePointer(ignoring: _active, child: widget.child),
      if (_active && _mark != null)
        ExcludeSemantics(
          child: IgnorePointer(
            child: AnimatedBuilder(
              animation: _clock,
              child: _mark!.child,
              builder: (context, child) {
                final t = _clock.value;
                if (widget.tier != AzTier.full) {
                  return ColoredBox(
                    color: _mark!.paper.withValues(alpha: 1 - t),
                  );
                }
                final progress = Curves.easeInOutCubic.transform(
                  (t / .93).clamp(0.0, 1.0),
                );
                final rect = _from == null
                    ? null
                    : Rect.lerp(
                        _from,
                        _to ?? _from,
                        Curves.easeInOutCubicEmphasized.transform(t),
                      )!;
                // Settle on the actual sheet while its contents appear.
                // A destination with no visible seam keeps the full drain.
                final target = _sheetLevel;
                final alpha = target == null
                    ? 1.0
                    : 1 -
                          const Interval(
                            .48,
                            .96,
                            curve: Curves.easeInOut,
                          ).transform(t);
                return Stack(
                  fit: StackFit.expand,
                  children: [
                    CustomPaint(
                      key: const Key('welcome-drain'),
                      painter: BusinessWater(
                        level: -.06 + ((target ?? 1.07) + .06) * progress,
                        ink: _mark!.ink.withValues(alpha: alpha),
                        paper: _mark!.paper.withValues(alpha: alpha),
                        energy: math.sin(t * math.pi),
                        phase: t,
                      ),
                    ),
                    if (rect != null)
                      Positioned.fromRect(
                        rect: rect.shift(Offset(0, math.sin(math.pi * t) * 12)),
                        child: Opacity(
                          opacity: _to == null
                              ? 1 - t
                              : 1 - const Interval(.88, 1).transform(t),
                          child: Material(
                            type: MaterialType.transparency,
                            child: FittedBox(
                              key: const Key('welcome-flying-mark'),
                              fit: BoxFit.contain,
                              child: child,
                            ),
                          ),
                        ),
                      ),
                  ],
                );
              },
            ),
          ),
        ),
    ],
  );
}

/// Both wave edges share a moving level but have separate crests. There
/// is no idle ticker. An entrance or a scroll is the only source of motion.
class BusinessWater extends CustomPainter {
  const BusinessWater({
    required this.level,
    required this.ink,
    required this.paper,
    required this.energy,
    required this.phase,
  });
  final double level, energy, phase;
  final Color ink, paper;
  @override
  void paint(Canvas canvas, Size size) {
    for (final rear in [true, false]) {
      final path = Path()..moveTo(0, size.height);
      for (int i = 0; i <= 48; i++) {
        final x = i / 48;
        final a = 6.8 * x + (rear ? 1.6 : -.3) + phase * (rear ? -1.85 : 1.75);
        final y =
            size.height * level -
            (rear ? 7 : 0) +
            (6 + energy * 21) * math.sin(a) +
            energy * 5 * math.sin(2 * a + .7);
        path.lineTo(x * size.width, y);
      }
      path.lineTo(size.width, size.height);
      canvas.drawPath(
        path..close(),
        Paint()..color = rear ? Color.lerp(ink, paper, .68)! : paper,
      );
    }
  }

  @override
  bool shouldRepaint(BusinessWater old) =>
      level != old.level ||
      energy != old.energy ||
      phase != old.phase ||
      ink != old.ink ||
      paper != old.paper;
}
