// =============================================================================
// AZAMAN — THE TOUR'S PAGE TURN
//
// A liquid turn of our own: the next page is revealed from the edge the
// finger pulls from, through a boundary that bulges toward the finger like a
// drop being drawn across the glass, with a band of the member's card colour
// running just ahead of it. At rest the band has no width, so nothing is
// drawn between turns.
// =============================================================================
import 'dart:math' as math;

import 'package:flutter/widgets.dart';

/// The reveal shape for a turn at [progress] (0..1).
///
/// [forward] reveals from the right edge (going to the next page); otherwise
/// from the left. [anchorY] is where the bulge is centred, usually the
/// finger. [lead] widens the shape a little in the middle of the turn, for
/// the coloured band that runs ahead of the page.
class IntroLiquidClipper extends CustomClipper<Path> {
  const IntroLiquidClipper({
    required this.progress,
    required this.forward,
    required this.anchorY,
    this.lead = 0,
  });

  final double progress;
  final bool forward;
  final double anchorY;
  final double lead;

  /// The boundary's distance from the revealing edge at [y].
  static Path shape(
    Size size, {
    required double progress,
    required bool forward,
    required double anchorY,
    double lead = 0,
  }) {
    final w = size.width;
    final h = size.height;
    final p = progress.clamp(0.0, 1.0);
    if (p >= 1) return Path()..addRect(Offset.zero & size);
    final wave = math.sin(math.pi * p);
    // The straight part of the boundary reaches all the way across at the
    // end; the bulge is widest mid-turn and gone at both ends.
    final reveal = w * Curves.easeIn.transform(p) + lead * wave;
    final bulge = w * 0.42 * wave;
    final spread = h * (0.16 + 0.22 * p);
    final y = anchorY.clamp(0.0, h);

    double x(double d) => forward ? w - d : d;

    final path = Path()
      ..moveTo(x(0), 0)
      ..lineTo(x(reveal), 0)
      ..lineTo(x(reveal), math.max(0, y - spread))
      ..cubicTo(
        x(reveal),
        y - spread * 0.45,
        x(reveal + bulge),
        y - spread * 0.55,
        x(reveal + bulge),
        y,
      )
      ..cubicTo(
        x(reveal + bulge),
        y + spread * 0.55,
        x(reveal),
        y + spread * 0.45,
        x(reveal),
        math.min(h, y + spread),
      )
      ..lineTo(x(reveal), h)
      ..lineTo(x(0), h)
      ..close();
    return path;
  }

  @override
  Path getClip(Size size) => shape(
    size,
    progress: progress,
    forward: forward,
    anchorY: anchorY,
    lead: lead,
  );

  @override
  bool shouldReclip(IntroLiquidClipper old) =>
      old.progress != progress ||
      old.forward != forward ||
      old.anchorY != anchorY ||
      old.lead != lead;
}

/// Paints the coloured band that runs ahead of the incoming page.
class IntroLiquidBand extends StatelessWidget {
  const IntroLiquidBand({
    super.key,
    required this.progress,
    required this.forward,
    required this.anchorY,
    required this.color,
  });

  final double progress;
  final bool forward;
  final double anchorY;
  final Color color;

  /// How far the band runs ahead of the page, mid-turn.
  static const double width = 30;

  @override
  Widget build(BuildContext context) {
    if (progress <= 0 || progress >= 1) return const SizedBox.shrink();
    return IgnorePointer(
      child: ClipPath(
        clipper: IntroLiquidClipper(
          progress: progress,
          forward: forward,
          anchorY: anchorY,
          lead: width,
        ),
        child: ColoredBox(color: color, child: const SizedBox.expand()),
      ),
    );
  }
}
