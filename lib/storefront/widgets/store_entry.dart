import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:azaman/router/back_aware_route.dart';
import 'package:azaman/theme/az_motion.dart';
import 'package:azaman/visual/az_tier.dart';
import 'package:azaman/widgets/two_tone/tone_tide.dart';

/// Keep the previous route visible above the advancing edge. The clock
/// belongs to navigation, so no request can delay or restart the rise.
class StoreEntryPage extends Page<void> {
  const StoreEntryPage({
    required this.child,
    super.key,
    super.name,
    super.restorationId,
  });
  final Widget child;
  @override
  Route<void> createRoute(BuildContext context) => _route(
    this,
    (context) => (ModalRoute.of(context)!.settings as StoreEntryPage).child,
  );
}

Future<void> pushStoreEntry(BuildContext context, Widget child) =>
    Navigator.of(context).push<void>(_route(null, (_) => child));

AzPageRoute<void> _route(Page<void>? settings, WidgetBuilder build) =>
    AzPageRoute<void>(
      settings: settings,
      transitionDuration: ToneTideHost.duration,
      reverseTransitionDuration: const Duration(milliseconds: 300),
      pageBuilder: (context, _, _) => StoreEntrySurface(child: build(context)),
      transitionsBuilder: (_, animation, _, child) =>
          _Opening(animation: animation, child: child),
    );

class StoreEntrySurface extends InheritedWidget {
  const StoreEntrySurface({super.key, required super.child});
  static bool of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<StoreEntrySurface>() != null;
  @override
  bool updateShouldNotify(StoreEntrySurface oldWidget) => false;
}

class _Opening extends StatefulWidget {
  const _Opening({required this.animation, required this.child});
  final Animation<double> animation;
  final Widget child;
  @override
  State<_Opening> createState() => _OpeningState();
}

class _OpeningState extends State<_Opening> {
  late final double start;
  @override
  void initState() {
    super.initState();
    start = ToneTideHost.departureFraction(context) ?? 1;
  }

  @override
  Widget build(BuildContext context) => AzTierBuilder(
    builder: (context, tier) {
      final still =
          tier == AzTier.still ||
          !AzMotion.of(context).travel ||
          MediaQuery.disableAnimationsOf(context);
      if (still) return widget.child;
      return AnimatedBuilder(
        animation: widget.animation,
        child: widget.child,
        builder: (context, child) {
          final t = widget.animation.value;
          final full = tier == AzTier.full;
          // Let visible choices respond while the logo settles. Lite has
          // finished fading in at 250 ms and must not inherit a wave hit mask.
          final leaving = widget.animation.status == AnimationStatus.reverse;
          return IgnorePointer(
            ignoring: leaving || t < (full ? .76 : .38),
            child: Opacity(
              opacity: (t / (full ? .24 : .38)).clamp(0.0, 1.0),
              child: Stack(
                fit: StackFit.expand,
                children: [
                  if (full && t < 1) CustomPaint(painter: _Crest(start, t)),
                  ClipPath(
                    key: const ValueKey('store-entry-rise'),
                    clipBehavior: full && t < 1 ? Clip.antiAlias : Clip.none,
                    clipper: full && t < 1 ? _Edge(start, t) : null,
                    child: child,
                  ),
                ],
              ),
            ),
          );
        },
      );
    },
  );
}

class _Edge extends CustomClipper<Path> {
  const _Edge(this.start, this.progress);
  final double start, progress;
  @override
  Path getClip(Size size) => _path(size, false);
  Path _path(Size size, bool rear) {
    final energy = math.sin(math.pi * progress);
    final line =
        size.height * start * (1 - Curves.easeInOutCubic.transform(progress));
    final path = Path()..moveTo(0, size.height);
    for (var i = 0; i <= 40; i++) {
      final x = i / 40;
      final angle =
          6.8 * x + (rear ? 1.6 - progress * 1.8 : -.3 + progress * 1.75);
      path.lineTo(
        x * size.width,
        line +
            energy *
                (16 * math.sin(angle) +
                    4 * math.sin(2 * angle + .7) -
                    (rear ? 11 : 0)),
      );
    }
    return path
      ..lineTo(size.width, size.height)
      ..close();
  }

  @override
  bool shouldReclip(_Edge old) =>
      start != old.start || progress != old.progress;
}

class _Crest extends CustomPainter {
  const _Crest(this.start, this.progress);
  final double start, progress;
  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawPath(
      _Edge(start, progress)._path(size, true),
      Paint()..color = const Color(0x80ffffff),
    );
  }

  @override
  bool shouldRepaint(_Crest old) =>
      start != old.start || progress != old.progress;
}
