import 'package:flutter/material.dart';

/// The plate repeats what the customer typed. It is not a pump status light.
class PumpDisplay extends StatelessWidget {
  const PumpDisplay({
    super.key,
    required this.number,
    required this.tone,
    required this.height,
  });
  final String number;
  final Color tone;
  final double height;

  @override
  Widget build(BuildContext context) => Semantics(
    liveRegion: true,
    label: number.isEmpty ? 'No pump chosen' : 'Pump $number',
    child: ExcludeSemantics(
      child: SizedBox(
        height: height,
        width: double.infinity,
        child: FittedBox(
          child: SizedBox(
            width: 300,
            height: 254,
            child: CustomPaint(
              painter: _Dispenser(tone),
              child: Stack(
                children: [
                  const Positioned(
                    left: 61,
                    top: 20,
                    width: 150,
                    child: Text(
                      'PUMP',
                      textScaler: TextScaler.noScaling,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontWeight: FontWeight.w800,
                        fontSize: 16,
                        letterSpacing: 4,
                        color: Colors.white,
                      ),
                    ),
                  ),
                  Positioned(
                    left: 77,
                    top: 64,
                    width: 118,
                    height: 74,
                    child: Center(
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          number.isEmpty ? '—' : number,
                          key: const ValueKey('pump-plate'),
                          textScaler: TextScaler.noScaling,
                          style: const TextStyle(
                            fontSize: 62,
                            height: 1.1,
                            fontWeight: FontWeight.w700,
                            fontFeatures: [FontFeature.tabularFigures()],
                            color: Color(0xffe1f7af),
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

class _Dispenser extends CustomPainter {
  const _Dispenser(this.tone);
  final Color tone;

  @override
  void paint(Canvas c, Size size) {
    const dark = Color(0xff18342f),
        cream = Color(0xfffffaea),
        coral = Color(0xffff8754);
    final brush = Paint();
    void box(double x, double y, double w, double h, double r, Color color) =>
        c.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTWH(x, y, w, h),
            Radius.circular(r),
          ),
          brush..color = color,
        );
    void line(Path path, Color color, double width) => c.drawPath(
      path,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = width
        ..strokeJoin = StrokeJoin.round,
    );
    c.drawOval(
      const Rect.fromLTWH(7, 233, 279, 17),
      brush..color = const Color(0x2216342c),
    );
    line(
      Path()
        ..moveTo(212, 81)
        ..quadraticBezierTo(275, 73, 275, 132)
        ..lineTo(275, 194)
        ..quadraticBezierTo(275, 227, 250, 227)
        ..quadraticBezierTo(228, 227, 228, 201)
        ..lineTo(228, 142),
      dark,
      10,
    );
    line(
      Path()
        ..moveTo(224, 90)
        ..lineTo(217, 53)
        ..lineTo(236, 62)
        ..lineTo(243, 96),
      const Color(0xff737565),
      8,
    );
    c.drawPath(
      Path()
        ..moveTo(214, 85)
        ..lineTo(242, 85)
        ..lineTo(251, 124)
        ..lineTo(239, 166)
        ..lineTo(214, 166)
        ..close(),
      brush..color = dark,
    );
    c.drawPath(
      Path()
        ..moveTo(218, 92)
        ..lineTo(237, 92)
        ..lineTo(243, 123)
        ..lineTo(235, 143)
        ..lineTo(218, 143)
        ..close(),
      brush..color = coral,
    );
    box(60, 11, 159, 223, 16, dark);
    box(59, 9, 154, 222, 16, dark);
    box(62, 12, 148, 215, 13, cream);
    box(62, 12, 148, 38, 12, tone);
    box(62, 34, 148, 16, 0, tone);
    box(73, 60, 126, 82, 8, const Color(0xff152b26));
    c.drawCircle(const Offset(84, 156), 5, brush..color = coral);
    for (final y in [151.0, 158.0]) {
      box(158, y, 39, 3, 1, dark);
    }
    box(62, 170, 148, 56, 0, tone);
    c.drawPath(
      Path()
        ..moveTo(62, 191)
        ..lineTo(132, 170)
        ..lineTo(180, 170)
        ..lineTo(62, 207)
        ..close(),
      brush..color = cream,
    );
    c.drawPath(
      Path()
        ..moveTo(62, 210)
        ..lineTo(191, 170)
        ..lineTo(210, 170)
        ..lineTo(210, 179)
        ..lineTo(62, 225)
        ..close(),
      brush..color = coral,
    );
    box(51, 224, 176, 15, 4, dark);
  }

  @override
  bool shouldRepaint(_Dispenser oldDelegate) => oldDelegate.tone != tone;
}
