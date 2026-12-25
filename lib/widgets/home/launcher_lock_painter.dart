// =============================================================================
// AZAMAN — THE LAUNCHER'S LOCK
//
// Shown in the preview above the launcher while the person's money is locked,
// so nobody has to open anything to learn that it is.
//
// Drawn in code, in the outline vocabulary of the Hugeicons lock (24 unit grid,
// round stroke, rounded body, keyhole dot), because a shackle that lifts and
// swings open cannot come from a font.
// =============================================================================

import 'dart:math' as math;

import 'package:flutter/material.dart';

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
