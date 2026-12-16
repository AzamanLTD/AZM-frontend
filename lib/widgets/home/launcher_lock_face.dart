// =============================================================================
// AZAMAN — LAUNCHER LOCK FACE
//
// The main face of the floating launcher while the member's money is locked.
// It replaces the Azaman logo on the button (same box, same tone) so nobody has
// to find a corner badge to learn that the money is locked.
//
// The glyph is drawn in code, in the outline vocabulary of the Hugeicons lock
// (24 unit grid, 1.5 unit round stroke, rounded body, keyhole dot), because the
// unlock needs a shackle that lifts and swings open, which a font glyph cannot
// do. Nothing is fetched.
//
// [LauncherLockFace] is driven by one progress value from its owner:
//   0 = closed lock (locked)        1 = the Azaman logo (unlocked)
// so the unlock plays forward and a re-lock plays the exact reverse.
//
// Tiers (plan U.4): Full lifts and swings the shackle, then morphs into the
// logo. Lite is a plain cross-fade between the closed lock and the logo. Still
// never animates: the progress only ever rests at 0 or 1, so one face is shown.
// =============================================================================

import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'package:azaman/visual/az_tier.dart';

/// Share of the morph spent opening the shackle before the face changes over.
const double kLauncherLockOpenShare = 0.6;

/// A lock glyph with an adjustable shackle. [open] is 0 for closed and 1 for
/// fully open (lifted and swung clear of the body).
class LauncherLockPainter extends CustomPainter {
  const LauncherLockPainter({
    required this.open,
    required this.color,
    this.strokeUnits = 1.5,
  });

  final double open;
  final Color color;

  /// Stroke width on the 24 unit grid.
  final double strokeUnits;

  static const double _grid = 24;

  @override
  void paint(Canvas canvas, Size size) {
    final k = size.shortestSide / _grid;
    canvas.save();
    canvas.scale(k);

    final stroke = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeUnits
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..isAntiAlias = true;

    // Body.
    canvas.drawRRect(
      RRect.fromLTRBR(3.5, 10.5, 20.5, 22, const Radius.circular(3.5)),
      stroke,
    );
    // Keyhole dot: filled, so the glyph reads as a lock at small sizes.
    canvas.drawCircle(
      const Offset(12, 16.25),
      1.25,
      Paint()
        ..color = color
        ..isAntiAlias = true,
    );

    // Shackle. It lifts first (the legs lengthen, the foot on the left stays
    // seated in the body), then swings counter-clockwise about that left foot
    // so the right leg clears the body.
    final o = open.clamp(0.0, 1.0);
    final lift = Curves.easeOut.transform((o / 0.5).clamp(0.0, 1.0)) * 1.5;
    final swing =
        Curves.easeInOut.transform(((o - 0.35) / 0.65).clamp(0.0, 1.0)) *
        (28 * math.pi / 180);
    const footX = 7.5;
    const footY = 10.5;
    canvas.save();
    canvas.translate(footX, footY);
    canvas.rotate(-swing);
    canvas.translate(-footX, -footY);
    final path = Path()
      ..moveTo(footX, footY)
      ..lineTo(footX, 7.5 - lift)
      ..arcToPoint(
        Offset(16.5, 7.5 - lift),
        radius: const Radius.circular(4.5),
        clockwise: true,
      )
      ..lineTo(16.5, footY);
    canvas.drawPath(path, stroke);
    canvas.restore();

    canvas.restore();
  }

  @override
  bool shouldRepaint(LauncherLockPainter old) =>
      old.open != open || old.color != color || old.strokeUnits != strokeUnits;
}

/// The launcher button's face: the closed or opening lock, the Azaman [logo],
/// or a blend of the two, depending on [progress].
class LauncherLockFace extends StatelessWidget {
  const LauncherLockFace({
    super.key,
    required this.progress,
    required this.tier,
    required this.size,
    required this.color,
    required this.logo,
  });

  /// 0 = locked (closed lock), 1 = unlocked (logo).
  final double progress;
  final AzTier tier;

  /// The size of the glyph box; the same box the logo occupies.
  final double size;
  final Color color;
  final Widget logo;

  @override
  Widget build(BuildContext context) {
    final p = progress.clamp(0.0, 1.0);
    final double open;
    final double lockOpacity;
    final double lockScale;
    final double logoOpacity;
    final double logoScale;
    if (tier == AzTier.full) {
      // Beat one: the shackle opens. Beat two: lock and logo swap over.
      open = (p / kLauncherLockOpenShare).clamp(0.0, 1.0);
      final s = Curves.easeInOut.transform(
        ((p - kLauncherLockOpenShare) / (1 - kLauncherLockOpenShare)).clamp(
          0.0,
          1.0,
        ),
      );
      lockOpacity = 1 - s;
      lockScale = 1 - 0.25 * s;
      logoOpacity = s;
      logoScale = 0.75 + 0.25 * s;
    } else {
      // Lite (and Still, which only rests at 0 or 1): a straight cross-fade.
      open = 0;
      lockOpacity = 1 - p;
      lockScale = 1;
      logoOpacity = p;
      logoScale = 1;
    }
    return RepaintBoundary(
      child: SizedBox(
        width: size,
        height: size,
        child: Stack(
          alignment: Alignment.center,
          clipBehavior: Clip.none,
          children: [
            if (lockOpacity > 0)
              Opacity(
                opacity: lockOpacity,
                child: Transform.scale(
                  scale: lockScale,
                  child: CustomPaint(
                    key: const ValueKey('plus-launcher-lock-face'),
                    size: Size.square(size),
                    painter: LauncherLockPainter(open: open, color: color),
                  ),
                ),
              ),
            if (logoOpacity > 0)
              Opacity(
                opacity: logoOpacity,
                child: Transform.scale(
                  key: const ValueKey('plus-launcher-logo-face'),
                  scale: logoScale,
                  child: logo,
                ),
              ),
          ],
        ),
      ),
    );
  }
}
