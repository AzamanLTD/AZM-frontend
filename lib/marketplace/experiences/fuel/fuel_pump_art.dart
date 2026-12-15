// =============================================================================
// FUEL: the pump, as a layered painted object.
//
// A three-quarter pump drawn in layers so it reads as a lit 3D object: a
// ground shadow, a body with a rounded horizontal shading and a darker side
// face, an accent head, a display, a holster with a hose and a nozzle. Full and
// Lite animate it (the hose sways, the nozzle ring breathes, the display's last
// digit ticks while the pump is running); Still paints one frame.
//
// The 3D render from AZM-assets replaces this when it exists; the widget keeps
// the same box so nothing around it moves.
//
// The display only shows figures it was given. Unknown shows "—".
// =============================================================================

import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

class FuelPumpArt extends StatelessWidget {
  const FuelPumpArt({
    super.key,
    required this.accent,
    required this.nozzle,
    required this.clock,
    this.number,
    this.amountText = '—',
    this.litresText = '—',
    this.running = false,
    this.height = 168,
  });

  final Color accent;

  /// The handle colour of the chosen grade.
  final Color nozzle;
  final ValueListenable<double>? clock;
  final int? number;
  final String amountText;
  final String litresText;

  /// True while fuel is flowing: the display ticks and the nozzle ring pulses
  /// faster.
  final bool running;
  final double height;

  @override
  Widget build(BuildContext context) => Semantics(
    image: true,
    label: number == null ? 'Fuel pump' : 'Fuel pump $number',
    child: SizedBox(
      width: height * .74,
      height: height,
      child: RepaintBoundary(
        child: CustomPaint(
          painter: _PumpPainter(
            accent: accent,
            nozzle: nozzle,
            clock: clock,
            number: number,
            amountText: amountText,
            litresText: litresText,
            running: running,
          ),
        ),
      ),
    ),
  );
}

class _PumpPainter extends CustomPainter {
  _PumpPainter({
    required this.accent,
    required this.nozzle,
    required this.clock,
    required this.number,
    required this.amountText,
    required this.litresText,
    required this.running,
  }) : super(repaint: clock);

  final Color accent;
  final Color nozzle;
  final ValueListenable<double>? clock;
  final int? number;
  final String amountText;
  final String litresText;
  final bool running;

  Paint _p(Color c, [double a = 1]) => Paint()..color = c.withValues(alpha: a);

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.height / 168;
    canvas.save();
    canvas.scale(s);
    final w = size.width / s;
    final t = clock?.value;

    // Ground shadow.
    canvas.drawOval(Rect.fromLTWH(14, 152, w - 22, 12), _p(Colors.black, .4));

    // Body: shaded across so it reads round, with a darker side face.
    final body = RRect.fromLTRBR(
      26,
      20,
      w - 26,
      156,
      const Radius.circular(14),
    );
    canvas.drawRRect(
      body,
      Paint()
        ..shader = const LinearGradient(
          colors: [Color(0xFFF4F6FB), Color(0xFFD3D7E4), Color(0xFFA9AEC4)],
          stops: [0, .6, 1],
        ).createShader(body.outerRect),
    );
    final side = Path()
      ..moveTo(w - 26, 28)
      ..lineTo(w - 14, 36)
      ..lineTo(w - 14, 150)
      ..lineTo(w - 26, 156)
      ..close();
    canvas.drawPath(side, _p(const Color(0xFF6E7391)));
    // Kerb.
    canvas.drawRRect(
      RRect.fromLTRBR(18, 150, w - 10, 160, const Radius.circular(4)),
      _p(const Color(0xFF8E90AB)),
    );

    // Head in the station's colour with a lit top edge.
    final head = RRect.fromLTRBR(22, 6, w - 22, 44, const Radius.circular(14));
    canvas.drawRRect(
      head,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Color.lerp(accent, Colors.white, .22)!,
            accent,
            Color.lerp(accent, Colors.black, .25)!,
          ],
        ).createShader(head.outerRect),
    );
    canvas.drawRRect(
      RRect.fromLTRBR(30, 9, w - 30, 12, const Radius.circular(2)),
      _p(Colors.white, .5),
    );

    // Display.
    final disp = RRect.fromLTRBR(36, 52, w - 36, 98, const Radius.circular(8));
    canvas.drawRRect(disp, _p(const Color(0xFF0E1220)));
    canvas.drawRRect(
      disp.deflate(1.5),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1
        ..color = Colors.white.withValues(alpha: .12),
    );
    // The last digit ticks while the pump runs.
    var litres = litresText;
    if (running && t != null) {
      final m = RegExp(r'\d(?=\D*$)').firstMatch(litres);
      if (m != null) {
        litres = litres.replaceRange(
          m.start,
          m.end,
          ((t * 12).floor() % 10).toString(),
        );
      }
    }
    _text(canvas, amountText, const Offset(42, 57), w - 84, 10.5, 0xFF8CF5B8);
    _text(canvas, litres, const Offset(42, 77), w - 84, 10.5, 0xFFFFD27A);

    // Number plate.
    if (number != null) {
      canvas.drawRRect(
        RRect.fromLTRBR(
          w / 2 - 14,
          108,
          w / 2 + 14,
          132,
          const Radius.circular(8),
        ),
        _p(const Color(0xFF1B1D2E)),
      );
      _text(
        canvas,
        '$number',
        Offset(w / 2 - 14, 112),
        28,
        15,
        0xFFFFFFFF,
        center: true,
      );
    }

    // Holster and hose on the left; the hose sways a little.
    final sway = t == null ? 0.0 : math.sin(t * (running ? 2.6 : 1.1)) * 3.2;
    canvas.drawRRect(
      RRect.fromLTRBR(10, 70, 28, 104, const Radius.circular(6)),
      _p(const Color(0xFF3A3D57)),
    );
    final hose = Path()
      ..moveTo(w - 26, 100)
      ..cubicTo(w + 6 + sway, 112, w + 4 + sway, 140, w - 14 + sway, 146);
    canvas.drawPath(
      hose,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 4.2
        ..strokeCap = StrokeCap.round
        ..color = const Color(0xFF1A1B2A),
    );
    // Nozzle at the hose end, with a breathing ring round the tip.
    final tip = Offset(w - 14 + sway, 146);
    final pulse = t == null ? .5 : .5 + .5 * math.sin(t * (running ? 6 : 2.2));
    canvas.drawCircle(tip, 9 + 4 * pulse, _p(nozzle, .22 + .12 * pulse));
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromCenter(center: tip, width: 9, height: 14),
        const Radius.circular(3),
      ),
      _p(const Color(0xFF22243A)),
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromCenter(center: tip + const Offset(0, -2), width: 9, height: 5),
        const Radius.circular(2),
      ),
      _p(nozzle),
    );
    canvas.restore();
  }

  void _text(
    Canvas c,
    String t,
    Offset o,
    double width,
    double size,
    int color, {
    bool center = false,
  }) {
    final tp = TextPainter(
      text: TextSpan(
        text: t,
        style: TextStyle(
          color: Color(color),
          fontSize: size,
          fontWeight: FontWeight.w700,
          fontFeatures: const [FontFeature.tabularFigures()],
        ),
      ),
      textDirection: TextDirection.ltr,
      maxLines: 1,
      textAlign: center ? TextAlign.center : TextAlign.left,
    )..layout(minWidth: center ? width : 0, maxWidth: width);
    tp.paint(c, o);
  }

  @override
  bool shouldRepaint(_PumpPainter old) =>
      old.accent != accent ||
      old.nozzle != nozzle ||
      old.clock != clock ||
      old.number != number ||
      old.amountText != amountText ||
      old.litresText != litresText ||
      old.running != running;
}
