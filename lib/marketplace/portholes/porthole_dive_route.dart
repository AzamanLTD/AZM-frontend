// =============================================================================
// DIVING IN  (approved mock, 15 Dec 2026)
//
// The tapped porthole grows to fill the screen, its scene scales up and
// cross-fades into the vertical's entrance, and the rim fades before landing.
// Going back plays the same thing in reverse.
//
//   Full  - 520 ms, circular reveal, scene cross-fade, a lens hint (the
//           entrance scales by up to 3 percent at the mid-point), a rim.
//   Lite  - 380 ms, circular reveal only.
//   Still - 160 ms cross-fade. Reduced motion always gives Still.
//
// No custom shader is used yet: the lens hint is a transform, which costs
// nothing on a low-end phone. A refracting porthole.frag can replace it later
// behind the same tier switch.
// =============================================================================

import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'package:azaman/marketplace/portholes/porthole_row.dart';
import 'package:azaman/marketplace/portholes/porthole_vertical.dart';
import 'package:azaman/visual/az_tier.dart';

Duration portholeDiveDuration(AzTier tier) => switch (tier) {
  AzTier.full => const Duration(milliseconds: 520),
  AzTier.lite => const Duration(milliseconds: 380),
  AzTier.still => const Duration(milliseconds: 160),
};

class PortholeDiveRoute<T> extends PageRouteBuilder<T> {
  PortholeDiveRoute({
    required this.vertical,
    required this.origin,
    required this.tier,
    required this.isDark,
    required WidgetBuilder builder,
  }) : super(
         transitionDuration: portholeDiveDuration(tier),
         reverseTransitionDuration: portholeDiveDuration(tier),
         opaque: true,
         pageBuilder: (context, _, _) => builder(context),
         transitionsBuilder: (context, anim, _, child) =>
             _dive(context, anim, child, vertical, origin, tier, isDark),
       );

  final PortholeVertical vertical;

  /// The porthole's rectangle in global coordinates.
  final Rect origin;
  final AzTier tier;
  final bool isDark;
}

Widget _dive(
  BuildContext context,
  Animation<double> anim,
  Widget child,
  PortholeVertical vertical,
  Rect origin,
  AzTier tier,
  bool isDark,
) {
  if (tier == AzTier.still || origin.isEmpty) {
    return FadeTransition(opacity: anim, child: child);
  }
  final size = MediaQuery.sizeOf(context);
  final centre = origin.center;
  final maxR = [
    (centre - Offset.zero).distance,
    (centre - Offset(size.width, 0)).distance,
    (centre - Offset(0, size.height)).distance,
    (centre - Offset(size.width, size.height)).distance,
  ].reduce(math.max);
  return AnimatedBuilder(
    animation: anim,
    builder: (context, _) {
      final p = Curves.easeInOutCubic.transform(anim.value.clamp(0.0, 1.0));
      final r = origin.width / 2 + (maxR - origin.width / 2) * p;
      Widget page = child;
      if (tier == AzTier.full) {
        final lens = 1 + .03 * math.sin(math.pi * p);
        page = Transform.scale(scale: lens, origin: centre, child: page);
      }
      final scene = tier == AzTier.full
          ? _sceneOverlay(centre, r, p, vertical, isDark)
          : null;
      return Stack(
        children: [
          Positioned.fill(
            child: ClipPath(clipper: _CircleReveal(centre, r), child: page),
          ),
          if (scene != null) scene,
        ],
      );
    },
  );
}

Widget _sceneOverlay(
  Offset centre,
  double r,
  double p,
  PortholeVertical v,
  bool isDark,
) {
  // The porthole's own scene, scaled with the circle, fading out by 60 percent.
  final fade = 1 - ((p - .15) / .45).clamp(0.0, 1.0);
  if (fade <= 0) return const SizedBox.shrink();
  final rim = ((1 - p) * 1.4).clamp(0.0, 1.0);
  return Positioned(
    left: centre.dx - r,
    top: centre.dy - r,
    width: r * 2,
    height: r * 2,
    child: IgnorePointer(
      child: Stack(
        fit: StackFit.expand,
        children: [
          Opacity(
            opacity: fade,
            child: PortholeDisc(
              vertical: v,
              isDark: isDark,
              animated: false,
              size: r * 2,
            ),
          ),
          if (rim > 0)
            DecoratedBox(
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(
                  color: Colors.white.withValues(alpha: .55 * rim),
                  width: 3,
                ),
              ),
            ),
        ],
      ),
    ),
  );
}

class _CircleReveal extends CustomClipper<Path> {
  const _CircleReveal(this.centre, this.radius);
  final Offset centre;
  final double radius;

  @override
  Path getClip(Size size) =>
      Path()..addOval(Rect.fromCircle(center: centre, radius: radius));

  @override
  bool shouldReclip(_CircleReveal old) =>
      old.centre != centre || old.radius != radius;
}
