import 'package:flutter/material.dart';

/// Illustrations for the local sample catalogue's fashion addresses only.
/// The views correspond to the tee, printed shirt, wrap skirt and slides.
class CatalogueFashionArt extends CustomPainter {
  const CatalogueFashionArt(this.view);
  final int view;

  @override
  void paint(Canvas canvas, Size size) {
    final scale = size.shortestSide / 200;
    canvas.translate(size.width / 2, size.height / 2);
    canvas.scale(scale);
    canvas.translate(-100, -100);
    final ink = Paint()..isAntiAlias = true;
    void fill(Path path, Color color) =>
        canvas.drawPath(path, Paint()..color = color);
    void seam(Path path, Color color, [double width = 1.5]) => canvas.drawPath(
      path,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = width
        ..strokeCap = StrokeCap.round,
    );
    void cloth(Path p, List<Color> colors) {
      canvas.drawPath(
        p,
        ink
          ..shader = LinearGradient(colors: colors).createShader(p.getBounds()),
      );
      ink.shader = null;
    }

    const dark = Color(0xff1e2730);
    const cream = Color(0xffffe6b2);
    const coral = Color(0xffd95536);
    const teal = Color(0xff11665e);
    const gold = Color(0xfff8ac39);
    const seamColor = Color(0x48000000);
    canvas.drawOval(
      const Rect.fromLTWH(31, 184, 138, 8),
      ink..color = const Color(0x22000000),
    );
    if (view == 9) {
      for (final x in [61.0, 139.0]) {
        canvas.save();
        canvas.translate(x, 100);
        canvas.rotate(x < 100 ? -.14 : .14);
        final sole = Path()
          ..addRRect(
            RRect.fromRectAndRadius(
              const Rect.fromLTWH(-32, -78, 64, 156),
              const Radius.circular(31),
            ),
          );
        fill(sole.shift(const Offset(0, 5)), dark);
        cloth(sole, const [
          Color(0xff8c4a30),
          Color(0xffd7914a),
          Color(0xff9a4e2d),
        ]);
        final band = Path()
          ..moveTo(-34, -41)
          ..quadraticBezierTo(0, -63, 34, -41)
          ..lineTo(34, 4)
          ..quadraticBezierTo(0, -11, -34, 4)
          ..close();
        cloth(band, const [dark, Color(0xff424145), dark]);
        seam(
          Path()
            ..moveTo(-30, -38)
            ..quadraticBezierTo(0, -56, 30, -38),
          cream,
          1,
        );
        canvas.restore();
      }
      return;
    }

    final printed = view >= 6;
    final skirt = view == 8;
    final back = view == 4 || view == 7;
    if (view == 2 || view == 5) {
      canvas.translate(view == 2 ? 35 : 15, 0);
      canvas.scale(.75, 1);
      canvas.skew(view == 2 ? -.05 : .05, 0);
    }
    final shape = skirt
        ? (Path()
            ..moveTo(58, 20)
            ..lineTo(142, 20)
            ..lineTo(178, 169)
            ..quadraticBezierTo(106, 191, 22, 169)
            ..close())
        : (Path()
            ..moveTo(76, 18)
            ..quadraticBezierTo(100, 30, 124, 18)
            ..lineTo(160, 32)
            ..lineTo(192, 76)
            ..lineTo(158, 95)
            ..lineTo(148, 81)
            ..lineTo(154, 174)
            ..quadraticBezierTo(100, 185, 46, 174)
            ..lineTo(52, 81)
            ..lineTo(42, 95)
            ..lineTo(8, 76)
            ..lineTo(40, 32)
            ..close());
    fill(shape, printed ? teal : const Color(0xffe59667));
    canvas.save();
    canvas.clipPath(shape);
    if (printed) {
      for (int y = 0; y < 10; y++) {
        for (int x = 0; x < 10; x++) {
          canvas.save();
          canvas.translate(22.0 * x, 20.0 * y);
          final diamond = Path()
            ..moveTo(0, -10)
            ..lineTo(11, 0)
            ..lineTo(0, 10)
            ..lineTo(-11, 0)
            ..close();
          fill(diamond, [cream, coral, gold, dark][(x + y * 2) % 4]);
          canvas.scale(.48);
          fill(diamond, teal);
          canvas.restore();
        }
      }
    }
    cloth(shape, const [
      Color(0x55000000),
      Color(0x25ffffff),
      Color(0x45000000),
      Color(0x00ffffff),
      Color(0x30ffffff),
      Color(0x34000000),
      Color(0x20ffffff),
      Color(0x53000000),
    ]);
    if (skirt) {
      fill(Path()..addRect(const Rect.fromLTWH(40, 19, 120, 16)), dark);
      seam(
        Path()
          ..moveTo(135, 30)
          ..quadraticBezierTo(118, 150, 42, 173),
        dark,
        4,
      );
    } else {
      seam(
        Path()
          ..moveTo(44, 168)
          ..quadraticBezierTo(100, 178, 156, 168),
        seamColor,
      );
      for (final mirror in [false, true]) {
        canvas.save();
        if (mirror) {
          canvas.translate(200, 0);
          canvas.scale(-1, 1);
        }
        seam(
          Path()
            ..moveTo(12, 70)
            ..lineTo(46, 90),
          seamColor,
        );
        seam(
          Path()
            ..moveTo(40, 32)
            ..quadraticBezierTo(58, 57, 52, 81),
          seamColor,
        );
        canvas.restore();
      }
      final neck = Path()
        ..moveTo(74, 17)
        ..quadraticBezierTo(100, back ? 45 : 71, 126, 17)
        ..close();
      fill(neck, printed ? dark : const Color(0xff9f492e));
      seam(neck, printed ? dark : const Color(0xffcf754d), 5);
      if (printed && !back) {
        seam(
          Path()
            ..moveTo(100, 44)
            ..lineTo(100, 182),
          dark,
          9,
        );
        for (double y = 53; y < 175; y += 22) {
          canvas.drawCircle(Offset(100, y), 2, ink..color = cream);
        }
      }
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(CatalogueFashionArt oldDelegate) =>
      view != oldDelegate.view;
}
