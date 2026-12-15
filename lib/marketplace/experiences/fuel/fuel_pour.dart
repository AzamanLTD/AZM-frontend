// =============================================================================
// FUEL: the pouring gauge.
//
// A round gauge that fills with fuel as the pump runs. While the station is
// still answering, [progress] is null and the gauge shows a low, restless
// level (a wait, not a fill: nothing is done yet). Once the server has
// confirmed, the parent runs [progress] from 0 to 1 and the litres count up.
// Full and Lite wave the surface on the shared clock; Still holds one level.
// =============================================================================

import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

class FuelPourGauge extends StatelessWidget {
  const FuelPourGauge({
    super.key,
    required this.progress,
    required this.color,
    required this.centre,
    required this.clock,
    this.size = 232,
  });

  /// 0..1 while pouring, or null while waiting for the station.
  final double? progress;
  final Color color;
  final Widget centre;
  final ValueListenable<double>? clock;
  final double size;

  @override
  Widget build(BuildContext context) {
    return SizedBox.square(
      dimension: size,
      child: RepaintBoundary(
        child: CustomPaint(
          painter: _GaugePainter(
            progress: progress,
            color: color,
            clock: clock,
          ),
          child: Center(child: centre),
        ),
      ),
    );
  }
}

class _GaugePainter extends CustomPainter {
  _GaugePainter({
    required this.progress,
    required this.color,
    required this.clock,
  }) : super(repaint: clock);

  final double? progress;
  final Color color;
  final ValueListenable<double>? clock;

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final r = size.width / 2 - 12;
    final t = clock?.value ?? 0;
    final disc = Rect.fromCircle(center: c, radius: r);

    // The session ring: the pour's progress round the outside.
    final ring = Rect.fromCircle(center: c, radius: r + 5);
    canvas.drawArc(
      ring,
      0,
      math.pi * 2,
      false,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 5
        ..color = Colors.white.withValues(alpha: .14),
    );
    final done = progress;
    if (done != null && done > 0) {
      canvas.drawArc(
        ring,
        -math.pi / 2,
        math.pi * 2 * done.clamp(0.0, 1.0),
        false,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 5
          ..strokeCap = StrokeCap.round
          ..color = color,
      );
    }
    canvas.drawCircle(c, r, Paint()..color = const Color(0xFF14131F));

    // The level: a wait sits low and rocks; a pour rises with the litres.
    final level = progress ?? (.10 + .03 * math.sin(t * 2));
    final top = disc.bottom - disc.height * level.clamp(0.0, 1.0);
    canvas.save();
    canvas.clipPath(Path()..addOval(disc));
    for (var layer = 0; layer < 2; layer++) {
      final amp = layer == 0 ? 5.0 : 3.5;
      final phase = t * (layer == 0 ? 2.4 : -1.9) + layer * 1.7;
      final path = Path()..moveTo(disc.left, disc.bottom);
      for (var x = 0.0; x <= disc.width; x += 3) {
        final y = top + amp * math.sin(x / disc.width * math.pi * 2.4 + phase);
        path.lineTo(disc.left + x, y);
      }
      path
        ..lineTo(disc.right, disc.bottom)
        ..close();
      canvas.drawPath(
        path,
        Paint()..color = color.withValues(alpha: layer == 0 ? .95 : .55),
      );
    }
    canvas.restore();

    // Ring and gauge ticks.
    canvas.drawCircle(
      c,
      r,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3
        ..color = Colors.white.withValues(alpha: .85),
    );
    for (var i = 0; i < 4; i++) {
      final y = disc.bottom - disc.height * (i + 1) / 5;
      final half = math.sqrt(math.max(0, r * r - (y - c.dy) * (y - c.dy)));
      canvas.drawLine(
        Offset(c.dx + half - 14, y),
        Offset(c.dx + half - 4, y),
        Paint()
          ..color = Colors.white.withValues(alpha: .5)
          ..strokeWidth = 2
          ..strokeCap = StrokeCap.round,
      );
    }
  }

  @override
  bool shouldRepaint(_GaugePainter old) =>
      old.progress != progress || old.color != color || old.clock != clock;
}
