// =============================================================================
// AZAMAN — THE OUTLINE OF THE BOTTOM BAR'S ONE BUBBLE
//
// One path from the bar's left end to its right end. In the middle it swells
// around the launcher, and [rise] stretches that swelling upward into the
// preview that shows above the finger, the way a key on a phone keyboard
// does. Because it is one path, the preview is the bubble itself and not a
// second pane that appears above it.
//
// The points are written as (distance from the centre, height above the top of
// the bar) for the resting shape and for the fully raised one, and every point
// travels in a straight line between the two.
// =============================================================================

import 'dart:ui' show lerpDouble;

import 'package:flutter/material.dart';

import 'package:azaman/widgets/glass/az_glass.dart';

class NavBubbleOutline extends AzGlassOutline {
  const NavBubbleOutline({
    required this.barWidth,
    required this.barHeight,
    this.rise = 0,
  });

  final double barWidth;
  final double barHeight;

  /// 0 = at rest, 1 = the preview fully up. A spring may pass 1 a little.
  final double rise;

  /// How far the resting swelling stands above the bar.
  static const double swell = 11;

  /// How far the raised preview reaches above the bar.
  static const double reach = 118;

  /// The room the glass needs above the bar for a [rise].
  static double headroomFor(double rise) =>
      rise <= 0 ? swell + 2 : swell + 2 + (reach + 12 - swell) * rise;

  static const _rest = <Offset>[
    Offset(60, 0),
    Offset(52, 0),
    Offset(46, 2),
    Offset(40, 4.5),
    Offset(33, 7.5),
    Offset(26, 9.5),
    Offset(18, 10.5),
    Offset(12, swell),
    Offset(7, swell),
    Offset(0, swell),
  ];

  static const _raised = <Offset>[
    Offset(70, 0),
    Offset(50, 0),
    Offset(37, 10),
    Offset(37, 30),
    Offset(37, 42),
    Offset(52, 46),
    Offset(52, 66),
    Offset(52, 104),
    Offset(52, reach),
    Offset(18, reach),
  ];

  @override
  Path pathFor(Size size) {
    final cx = size.width / 2;
    final bottom = size.height;
    final top = bottom - barHeight;
    final r = barHeight / 2;
    // A bar still opening out of the launcher is narrower than the swelling.
    final squeeze = (barWidth / 190).clamp(0.0, 1.0);

    Offset at(int i, double side) => Offset(
      cx + side * squeeze * lerpDouble(_rest[i].dx, _raised[i].dx, rise)!,
      top - lerpDouble(_rest[i].dy, _raised[i].dy, rise)!,
    );
    void curve(Path p, int a, int b, int c, double side) => p.cubicTo(
      at(a, side).dx,
      at(a, side).dy,
      at(b, side).dx,
      at(b, side).dy,
      at(c, side).dx,
      at(c, side).dy,
    );

    final left = cx - barWidth / 2;
    final right = cx + barWidth / 2;
    final path = Path()
      ..moveTo(left + r, bottom)
      ..arcToPoint(Offset(left + r, top), radius: Radius.circular(r))
      ..lineTo(at(0, -1).dx, at(0, -1).dy);
    curve(path, 1, 2, 3, -1);
    curve(path, 4, 5, 6, -1);
    curve(path, 7, 8, 9, -1);
    path.lineTo(at(9, 1).dx, at(9, 1).dy);
    curve(path, 8, 7, 6, 1);
    curve(path, 5, 4, 3, 1);
    curve(path, 2, 1, 0, 1);
    return path
      ..lineTo(right - r, top)
      ..arcToPoint(Offset(right - r, bottom), radius: Radius.circular(r))
      ..close();
  }

  @override
  bool operator ==(Object other) =>
      other is NavBubbleOutline &&
      other.barWidth == barWidth &&
      other.barHeight == barHeight &&
      other.rise == rise;

  @override
  int get hashCode => Object.hash(barWidth, barHeight, rise);
}
