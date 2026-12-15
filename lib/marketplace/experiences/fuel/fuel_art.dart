// =============================================================================
// FUEL: the forecourt at dusk, painted.
//
// One original illustration, painted in code so it is crisp at any size and
// costs no asset: a dusk sky with a few stars, a skyline and two palms, a
// station canopy with a lit soffit, four pumps with status lamps, a parked car
// with its headlights on and a price pylon in the station's own colour. No
// brand mark is drawn; the station's colour and name stand for it.
//
// Motion (Full and Lite only): stars twinkle, the pump lamps take turns and the
// soffit lights breathe. Still passes a null clock and paints one frame. The
// art is flat: no blur and no glow, only tints and light cones.
// =============================================================================

import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

/// One line on the pylon: the grade's short label and its price text.
typedef FuelPylonRow = ({String label, String price, Color color});

const double _w = 342;
const double _h = 210;
const double _horizon = 150;

class FuelDuskPainter extends CustomPainter {
  FuelDuskPainter({
    required this.accent,
    this.pylon = const <FuelPylonRow>[],
    this.clock,
  }) : super(repaint: clock);

  final Color accent;
  final List<FuelPylonRow> pylon;
  final ValueListenable<double>? clock;

  double get _t => clock?.value ?? 0;
  bool get _alive => clock != null;

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.width / _w;
    final sceneH = _h * s;
    // Short boxes keep the roofline and crop the sky; tall boxes sit on the
    // ground line.
    final dy = size.height >= sceneH
        ? size.height - sceneH
        : -(sceneH - size.height) * .35;
    canvas.save();
    canvas.clipRect(Offset.zero & size);
    canvas.drawRect(
      Offset.zero & size,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Color(0xFF0E1236),
            Color(0xFF28286A),
            Color(0xFF7E3A7C),
            Color(0xFFEF8A3F),
          ],
          stops: [0, .42, .78, 1],
        ).createShader(Rect.fromLTWH(0, dy, size.width, _horizon * s)),
    );
    canvas.translate(0, dy);
    canvas.scale(s);
    _stars(canvas);
    _skyline(canvas);
    _ground(canvas, size.height / s - dy / s);
    _canopy(canvas);
    _pumps(canvas);
    _pylon(canvas);
    _car(canvas);
    canvas.restore();
  }

  Paint _p(Color c, [double alpha = 1]) =>
      Paint()..color = c.withValues(alpha: alpha);

  void _stars(Canvas c) {
    const pts = <List<double>>[
      [22, 18],
      [58, 40],
      [96, 12],
      [132, 30],
      [170, 16],
      [214, 36],
      [246, 10],
      [284, 26],
      [318, 14],
      [40, 62],
      [190, 58],
      [268, 54],
    ];
    for (var i = 0; i < pts.length; i++) {
      final tw = _alive ? .55 + .45 * math.sin(_t * 1.7 + i * 1.9) : .85;
      c.drawCircle(
        Offset(pts[i][0], pts[i][1]),
        i.isEven ? 1.1 : .8,
        _p(Colors.white, .75 * tw),
      );
    }
    // A thin moon, far from the lights.
    c.drawCircle(const Offset(300, 44), 9, _p(const Color(0xFFFDF4DC), .92));
    c.drawCircle(const Offset(304, 41), 9, _p(const Color(0xFF28286A)));
  }

  void _skyline(Canvas c) {
    const b = <List<double>>[
      [0, 22, 30],
      [22, 16, 44],
      [38, 20, 26],
      [58, 14, 36],
      [220, 18, 30],
      [238, 22, 46],
      [260, 16, 28],
      [276, 24, 38],
      [300, 18, 24],
      [318, 24, 34],
    ];
    final fill = _p(const Color(0xFF1A1232));
    for (final r in b) {
      c.drawRect(Rect.fromLTWH(r[0], _horizon - r[2], r[1], r[2]), fill);
    }
    // Warm windows on some of the towers.
    var k = 0;
    for (final r in b) {
      for (var y = _horizon - r[2] + 6; y < _horizon - 6; y += 9) {
        if ((k++ * 7 + y.toInt()) % 3 == 0) {
          c.drawRect(
            Rect.fromLTWH(r[0] + 4, y, 3, 3),
            _p(const Color(0xFFFFD27A), .85),
          );
        }
      }
    }
    _palm(c, 14, _horizon, 54, -1);
    _palm(c, 334, _horizon, 62, 1);
  }

  void _palm(Canvas c, double x, double y, double h, double lean) {
    final dark = _p(const Color(0xFF110C24));
    final trunk = Path()
      ..moveTo(x - 2, y)
      ..quadraticBezierTo(x + lean * 6, y - h * .5, x + lean * 4, y - h)
      ..lineTo(x + lean * 4 + 2.4, y - h)
      ..quadraticBezierTo(x + lean * 8, y - h * .5, x + 2, y)
      ..close();
    c.drawPath(trunk, dark);
    final top = Offset(x + lean * 4, y - h);
    for (var i = 0; i < 6; i++) {
      final a = -math.pi / 2 + (i - 2.5) * .62;
      final tip = top + Offset(math.cos(a) * 22, math.sin(a) * 14 + 8);
      final mid = top + Offset(math.cos(a) * 12, math.sin(a) * 14 - 4);
      c.drawPath(
        Path()
          ..moveTo(top.dx, top.dy)
          ..quadraticBezierTo(mid.dx, mid.dy, tip.dx, tip.dy)
          ..quadraticBezierTo(mid.dx, mid.dy + 3, top.dx, top.dy + 1.5),
        dark,
      );
    }
  }

  void _ground(Canvas c, double bottom) {
    final rect = Rect.fromLTRB(-40, _horizon, _w + 40, math.max(bottom, _h));
    c.drawRect(
      rect,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFF2B2640), Color(0xFF15131F)],
        ).createShader(rect),
    );
    // Painted lane lines running toward the viewer.
    final line = _p(Colors.white, .10);
    for (var x = 20.0; x < _w; x += 62) {
      c.drawPath(
        Path()
          ..moveTo(x + 8, _horizon + 2)
          ..lineTo(x + 12, _horizon + 2)
          ..lineTo(x + (x - 171) * .5 + 16, _h + 20)
          ..lineTo(x + (x - 171) * .5 + 4, _h + 20)
          ..close(),
        line,
      );
    }
    // The wet ground under the canopy takes the soffit light.
    c.drawRect(
      const Rect.fromLTWH(10, _horizon, 262, 14),
      _p(const Color(0xFFFFE2A0), .10),
    );
  }

  void _canopy(Canvas c) {
    // Pillars first, the roof sits over them.
    for (final x in const [40.0, 140.0, 240.0]) {
      c.drawRect(
        Rect.fromLTWH(x, 82, 7, _horizon - 82),
        _p(const Color(0xFF3A3A5C)),
      );
      c.drawRect(Rect.fromLTWH(x, 128, 7, 22), _p(accent, .9));
    }
    // Light cones from the soffit to the ground: flat tints.
    for (var i = 0; i < 5; i++) {
      final x = 34.0 + i * 52;
      final breathe = _alive ? .06 * math.sin(_t * 1.3 + i) : 0;
      c.drawPath(
        Path()
          ..moveTo(x, 84)
          ..lineTo(x + 18, 84)
          ..lineTo(x + 40, _horizon + 6)
          ..lineTo(x - 22, _horizon + 6)
          ..close(),
        _p(const Color(0xFFFFE9B0), .07 + breathe),
      );
    }
    // Roof slab, its accent fascia and the lit soffit under it.
    c.drawRRect(
      RRect.fromLTRBR(8, 52, 274, 76, const Radius.circular(5)),
      _p(const Color(0xFF2D2F4D)),
    );
    c.drawRRect(
      RRect.fromLTRBR(8, 52, 274, 56, const Radius.circular(3)),
      _p(Colors.white, .22),
    );
    c.drawRect(const Rect.fromLTRB(8, 70, 274, 76), _p(accent));
    c.drawRect(
      const Rect.fromLTRB(10, 76, 272, 84),
      _p(const Color(0xFFFFE9B0), .9),
    );
    for (var i = 0; i < 14; i++) {
      c.drawCircle(
        Offset(20 + i * 18.6, 80),
        1.5,
        _p(Colors.white, _alive ? .75 + .25 * math.sin(_t * 2 + i * .8) : 1),
      );
    }
  }

  void _pumps(Canvas c) {
    const xs = <double>[62, 100, 160, 198];
    for (var i = 0; i < xs.length; i++) {
      final x = xs[i];
      // Island kerb.
      c.drawRRect(
        RRect.fromLTRBR(
          x - 10,
          _horizon - 4,
          x + 32,
          _horizon + 2,
          const Radius.circular(2),
        ),
        _p(const Color(0xFF8E90AB)),
      );
      // Body.
      c.drawRRect(
        RRect.fromLTRBR(x, 106, x + 22, _horizon - 4, const Radius.circular(3)),
        _p(const Color(0xFFE5E8F2)),
      );
      c.drawRRect(
        RRect.fromLTRBR(x, 106, x + 22, 119, const Radius.circular(3)),
        _p(accent),
      );
      // Screen takes the light.
      c.drawRRect(
        RRect.fromLTRBR(x + 3, 122, x + 19, 131, const Radius.circular(1.5)),
        _p(const Color(0xFFFFEFB8)),
      );
      c.drawRect(
        Rect.fromLTWH(x + 5, 126, 7 + (i % 3) * 2.0, 1.4),
        _p(const Color(0xFF3A3A5C), .6),
      );
      // Hose.
      c.drawPath(
        Path()
          ..moveTo(x + 22, 124)
          ..quadraticBezierTo(x + 30, 134, x + 25, _horizon - 8),
        Paint()
          ..color = const Color(0xFF1B1B2A)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.6,
      );
      // Status lamp: the lamps take turns, so the forecourt looks lived in.
      final on = _alive ? (((_t * .8) + i * .27) % 1.0) < .5 : i == 1;
      c.drawCircle(
        Offset(x + 11, 112.5),
        2,
        _p(on ? const Color(0xFF6BFF9A) : const Color(0xFF2E5A40)),
      );
    }
  }

  void _pylon(Canvas c) {
    // Pole.
    c.drawRect(
      const Rect.fromLTWH(305, 92, 6, _horizon - 92),
      _p(const Color(0xFF3A3A5C)),
    );
    final box = RRect.fromLTRBR(286, 22, 330, 98, const Radius.circular(6));
    c.drawRRect(box, _p(const Color(0xFF14142A)));
    c.drawRRect(
      RRect.fromLTRBR(286, 22, 330, 38, const Radius.circular(6)),
      _p(accent),
    );
    c.drawCircle(const Offset(308, 30), 3.4, _p(Colors.white, .95));
    for (var i = 0; i < 3; i++) {
      final y = 44.0 + i * 17;
      if (i < pylon.length) {
        final r = pylon[i];
        c.drawRRect(
          RRect.fromLTRBR(290, y + 2, 295, y + 12, const Radius.circular(1.5)),
          _p(r.color),
        );
        _text(c, r.price, Offset(298, y), 10.5, FontWeight.w700);
      } else {
        c.drawRect(Rect.fromLTWH(290, y + 6, 36, 1.6), _p(Colors.white, .18));
      }
    }
  }

  void _text(Canvas c, String t, Offset o, double size, FontWeight w) {
    final tp = TextPainter(
      text: TextSpan(
        text: t,
        style: TextStyle(
          color: const Color(0xFFFFF3C4),
          fontSize: size,
          fontWeight: w,
          letterSpacing: -.2,
          fontFeatures: const [FontFeature.tabularFigures()],
        ),
      ),
      textDirection: TextDirection.ltr,
      maxLines: 1,
    )..layout(maxWidth: 40);
    tp.paint(c, o);
  }

  void _car(Canvas c) {
    const x = 128.0;
    const y = 150.0;
    // Headlight beam first, so the car sits over it.
    c.drawPath(
      Path()
        ..moveTo(x + 94, y + 20)
        ..lineTo(x + 200, y + 6)
        ..lineTo(x + 200, y + 52)
        ..close(),
      _p(const Color(0xFFFFF0B8), _alive ? .14 + .03 * math.sin(_t * 2) : .15),
    );
    // Shadow on the ground.
    c.drawOval(
      const Rect.fromLTWH(x - 4, y + 38, 108, 8),
      _p(Colors.black, .35),
    );
    // Body and cabin.
    final body = Path()
      ..moveTo(x, y + 34)
      ..lineTo(x, y + 24)
      ..quadraticBezierTo(x + 2, y + 18, x + 12, y + 17)
      ..lineTo(x + 28, y + 6)
      ..quadraticBezierTo(x + 34, y + 1, x + 44, y + 1)
      ..lineTo(x + 62, y + 1)
      ..quadraticBezierTo(x + 72, y + 2, x + 80, y + 14)
      ..lineTo(x + 92, y + 18)
      ..quadraticBezierTo(x + 98, y + 20, x + 98, y + 28)
      ..lineTo(x + 98, y + 34)
      ..close();
    c.drawPath(body, _p(const Color(0xFF0E0F1F)));
    c.drawPath(
      Path()
        ..moveTo(x + 4, y + 22)
        ..quadraticBezierTo(x + 50, y + 15, x + 96, y + 22)
        ..lineTo(x + 96, y + 24)
        ..quadraticBezierTo(x + 50, y + 17, x + 4, y + 24)
        ..close(),
      _p(accent, .85),
    );
    // Glass.
    c.drawPath(
      Path()
        ..moveTo(x + 18, y + 16)
        ..lineTo(x + 32, y + 6)
        ..quadraticBezierTo(x + 36, y + 4, x + 42, y + 4)
        ..lineTo(x + 60, y + 4)
        ..quadraticBezierTo(x + 66, y + 4, x + 72, y + 14)
        ..close(),
      _p(const Color(0xFF8DA0D8), .55),
    );
    // Lamps.
    c.drawRRect(
      RRect.fromLTRBR(x + 91, y + 20, x + 98, y + 25, const Radius.circular(2)),
      _p(const Color(0xFFFFF6D0)),
    );
    c.drawRect(
      const Rect.fromLTWH(x, y + 22, 3, 4),
      _p(const Color(0xFFFF4D4D), .95),
    );
    // Wheels.
    for (final wx in const [x + 20, x + 76]) {
      c.drawCircle(Offset(wx, y + 34), 8, _p(const Color(0xFF07070F)));
      c.drawCircle(Offset(wx, y + 34), 3.6, _p(const Color(0xFF9094B0)));
    }
  }

  @override
  bool shouldRepaint(FuelDuskPainter old) =>
      old.accent != accent ||
      old.clock != clock ||
      !listEquals(old.pylon, pylon);
}

/// The dusk scene as a widget, filling its box. The art does its own clock.
class FuelDuskScene extends StatelessWidget {
  const FuelDuskScene({
    super.key,
    required this.accent,
    required this.clock,
    this.pylon = const <FuelPylonRow>[],
  });

  final Color accent;
  final ValueListenable<double>? clock;
  final List<FuelPylonRow> pylon;

  @override
  Widget build(BuildContext context) => RepaintBoundary(
    child: CustomPaint(
      painter: FuelDuskPainter(accent: accent, pylon: pylon, clock: clock),
      size: Size.infinite,
    ),
  );
}
