// =============================================================================
// THE PORTHOLE SCENES
//
// Five small living scenes, each drawn in a 56 x 56 unit box so it reads at a
// glance: Eat is a bowl of jollof with fried plantain and steam; Shop is a
// storefront with an awning and two shelves of goods; Stay is a hotel facade
// at dusk with a bed in one warm window, a curtain in another and a key tag;
// Ride is a tro-tro on a moving road; Fuel is a forecourt with a canopy and a
// pump. The same numbers drive the approved mock
// (AZM-Planning/design-notes/mocks/marketplace-portholes.html).
//
// [t] is seconds on the scene clock. [animated] false paints the still frame
// (steam half faded, nothing moving). Painters never allocate per frame beyond
// the paths they draw, and the whole row repaints from one clock.
// =============================================================================

import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

import 'package:azaman/marketplace/portholes/porthole_vertical.dart';

class PortholeScenePainter extends CustomPainter {
  PortholeScenePainter({
    required this.vertical,
    this.clock,
    this.animated = true,
  }) : super(repaint: clock);

  final PortholeVertical vertical;

  /// Scene seconds. Null with [animated] false for the still frame.
  final ValueListenable<double>? clock;
  final bool animated;

  double get _t => animated ? (clock?.value ?? 0) : 0;

  static const double box = 56;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    // Wide cards extend the roadside, keeping the vehicle and pump in proportion.
    final wide =
        (vertical == PortholeVertical.ride ||
            vertical == PortholeVertical.fuel) &&
        size.width > size.height &&
        size.height > 0;
    final margin = wide ? (size.width / size.height - 1) * box / 2 : 0.0;
    canvas.scale((wide ? size.height : size.width) / box, size.height / box);
    canvas.translate(margin, 0);
    canvas.clipRect(Rect.fromLTWH(-margin, 0, box + 2 * margin, box));
    switch (vertical) {
      case PortholeVertical.eat:
        _eat(canvas);
      case PortholeVertical.shop:
        _shop(canvas);
      case PortholeVertical.stay:
        _stay(canvas);
      case PortholeVertical.ride:
        _ride(canvas, margin);
      case PortholeVertical.fuel:
        _fuel(canvas, margin);
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(PortholeScenePainter old) =>
      old.vertical != vertical ||
      old.animated != animated ||
      old.clock != clock;

  // ── helpers ────────────────────────────────────────────────────────────────

  static Paint _fill(int argb, [double opacity = 1]) => Paint()
    ..color = Color(argb).withValues(alpha: opacity)
    ..style = PaintingStyle.fill;

  static Paint _stroke(int argb, double w, [double opacity = 1]) => Paint()
    ..color = Color(argb).withValues(alpha: opacity)
    ..style = PaintingStyle.stroke
    ..strokeWidth = w
    ..strokeCap = StrokeCap.round
    ..strokeJoin = StrokeJoin.round;

  static void _rect(
    Canvas c,
    double x,
    double y,
    double w,
    double h,
    Paint p, [
    double r = 0,
  ]) {
    if (r == 0) {
      c.drawRect(Rect.fromLTWH(x, y, w, h), p);
    } else {
      c.drawRRect(
        RRect.fromRectAndRadius(Rect.fromLTWH(x, y, w, h), Radius.circular(r)),
        p,
      );
    }
  }

  static void _oval(
    Canvas c,
    double cx,
    double cy,
    double rx,
    double ry,
    Paint p,
  ) => c.drawOval(
    Rect.fromCenter(center: Offset(cx, cy), width: rx * 2, height: ry * 2),
    p,
  );

  static void _dot(Canvas c, double x, double y, double r, Paint p) =>
      c.drawCircle(Offset(x, y), r, p);

  static void _line(
    Canvas c,
    double x1,
    double y1,
    double x2,
    double y2,
    Paint p,
  ) => c.drawLine(Offset(x1, y1), Offset(x2, y2), p);

  /// Draws [draw] rotated by [deg] about ([cx],[cy]).
  static void _rot(
    Canvas c,
    double deg,
    double cx,
    double cy,
    void Function() draw,
  ) {
    c.save();
    c.translate(cx, cy);
    c.rotate(deg * math.pi / 180);
    c.translate(-cx, -cy);
    draw();
    c.restore();
  }

  // ── Eat: a bowl of jollof with plantain, a tomato slice and steam ─────────

  void _eat(Canvas c) {
    _rect(c, 0, 44, 56, 12, _fill(0xFF7A3B1E));
    _rect(c, 0, 44, 56, 1.6, _fill(0xFFFFFFFF, .25));
    _oval(c, 28, 48.5, 19, 2.4, _fill(0xFF000000, .22));
    // bowl body and its red band
    final bowl = Path()
      ..moveTo(8, 31)
      ..lineTo(48, 31)
      ..cubicTo(48, 41, 40, 48, 28, 48)
      ..cubicTo(16, 48, 8, 41, 8, 31)
      ..close();
    c.drawPath(bowl, _fill(0xFFFFF8EC));
    final band = Path()
      ..moveTo(9.6, 37)
      ..lineTo(46.4, 37)
      ..cubicTo(44.8, 43.5, 38.4, 48, 28, 48)
      ..cubicTo(17.6, 48, 11.2, 43.5, 9.6, 37)
      ..close();
    c.drawPath(band, _fill(0xFFE4572E, .9));
    _oval(c, 28, 31, 20, 4.8, _fill(0xFFFFF8EC));
    _oval(c, 28, 31, 17.5, 3.8, _fill(0xFFD9D0BF));
    // the rice
    final mound = Path()
      ..moveTo(11, 31)
      ..cubicTo(12, 22, 19, 18, 28, 18)
      ..cubicTo(37, 18, 44, 22, 45, 31)
      ..cubicTo(41, 34, 36, 35.2, 28, 35.2)
      ..cubicTo(20, 35.2, 15, 34, 11, 31)
      ..close();
    c.drawPath(mound, _fill(0xFFD8451A));
    final top = Path()
      ..moveTo(15, 28)
      ..cubicTo(17, 22, 22, 19.5, 28, 19.5)
      ..cubicTo(34, 19.5, 38, 22, 40, 28)
      ..cubicTo(36, 29.8, 32, 30.6, 28, 30.6)
      ..cubicTo(24, 30.6, 19, 29.8, 15, 28)
      ..close();
    c.drawPath(top, _fill(0xFFF0702D));
    final dark = _fill(0xFF8F2A0E);
    _dot(c, 21, 27, 1, dark);
    _dot(c, 26, 23.5, .9, dark);
    _dot(c, 32, 25, 1, dark);
    _dot(c, 36, 28, .9, dark);
    _dot(c, 29, 28.5, .9, dark);
    _dot(c, 23.5, 30, .8, dark);
    final pale = _fill(0xFFFFC58A);
    _dot(c, 24, 25, .8, pale);
    _dot(c, 30, 22.5, .8, pale);
    _dot(c, 34, 27, .8, pale);
    _dot(c, 19, 29, .8, pale);
    // fried plantain
    _rot(c, -18, 40, 27, () {
      _oval(c, 40, 27, 6.5, 3.4, _fill(0xFFF6C23E));
      c.drawOval(
        Rect.fromCenter(center: const Offset(40, 27), width: 13, height: 6.8),
        _stroke(0xFF9A5B12, 1),
      );
      _line(c, 35.5, 27, 44.5, 27, _stroke(0xFF9A5B12, .7));
    });
    _rot(c, 12, 18, 28, () {
      _oval(c, 17.5, 28, 5.5, 3, _fill(0xFFF6C23E));
      c.drawOval(
        Rect.fromCenter(center: const Offset(17.5, 28), width: 11, height: 6),
        _stroke(0xFF9A5B12, 1),
      );
    });
    // a tomato slice and its stem curl
    _dot(c, 28, 25, 3.6, _fill(0xFF2E8B4B));
    final curl = Path()
      ..moveTo(28, 21.4)
      ..cubicTo(28.6, 23.2, 30.2, 24, 31.4, 24.6);
    c.drawPath(curl, _stroke(0xFF1E6B38, .9));
    // steam
    final steam = _stroke(0xFFFFFFFF, 2);
    const delays = [0.0, .9, 1.7];
    for (var i = 0; i < 3; i++) {
      double dy = 0, dx = 0, alpha = .55;
      if (animated) {
        final p = ((_t + delays[i]) / 2.6) % 1.0;
        dy = 3 + (-9 - 3) * p;
        // each wisp curls a little as it rises, never in step with the others
        dx = math.sin((p * 1.6 + i * .37) * math.pi * 2) * 1.1 * p;
        alpha = p < .25 ? .85 * (p / .25) : .85 * (1 - (p - .25) / .75);
      }
      final x = [22.0, 28.0, 34.0][i];
      final y0 = [16.0, 14.0, 16.0][i];
      final h = [8.5, 9.0, 8.5][i];
      final w = Path()
        ..moveTo(x, y0)
        ..relativeCubicTo(-2.5, -3, 2.5, -5, 0, -h);
      c.save();
      c.translate(dx, dy);
      steam.color = const Color(
        0xFFFFFFFF,
      ).withValues(alpha: alpha.clamp(0.0, 1.0));
      c.drawPath(w, steam);
      c.restore();
    }
  }

  // ── Shop: a storefront with an awning, two shelves and a glint ────────────

  void _shop(Canvas c) {
    _rect(c, 0, 0, 56, 56, _fill(0xFF4B368F, .35));
    _rect(c, 6, 16, 44, 34, _fill(0xFFF4EEFF));
    _rect(c, 8, 19, 40, 28, _fill(0xFF2F2160));
    _rect(c, 8, 33, 40, 2, _fill(0xFFC9B8FF));
    _rect(c, 8, 46, 40, 2, _fill(0xFFC9B8FF));
    // top shelf: a tin, a bottle, a pink box, a bag
    _rect(c, 11, 25.5, 7, 7.5, _fill(0xFFFFD166), 1.2);
    _rect(c, 11, 25.5, 7, 2.4, _fill(0xFFFFFFFF, .6), 1);
    _rect(c, 21, 23, 4.5, 10, _fill(0xFFFFFFFF), 1.5);
    _rect(c, 22, 21, 2.5, 2.6, _fill(0xFFC9B8FF), .6);
    _rect(c, 28, 26.5, 6, 6.5, _fill(0xFFFF8FA3), 1.2);
    _rect(c, 29.5, 24.5, 3, 2, _fill(0xFFFFFFFF));
    final bag = Path()
      ..moveTo(37, 33)
      ..lineTo(37, 26)
      ..lineTo(45, 26)
      ..lineTo(46, 33)
      ..close();
    c.drawPath(bag, _fill(0xFFFFD166));
    c.drawPath(
      Path()
        ..moveTo(39, 26)
        ..relativeCubicTo(0, -3, 5, -3, 5, 0),
      _stroke(0xFFFFD166, 1.3),
    );
    // bottom shelf
    _rect(c, 11, 38, 9, 8, _fill(0xFF7B5CD6), 1.4);
    _rect(c, 11, 38, 9, 2.6, _fill(0xFFFFFFFF, .35));
    _rect(c, 23, 37.5, 5, 8.5, _fill(0xFF8FE0B0), 1.6);
    _rect(c, 30, 39, 5, 7, _fill(0xFFFFFFFF), 1.6);
    _rect(c, 37, 40, 9, 6, _fill(0xFFFF8FA3), 1.4);
    final seam = _stroke(0xFFFFFFFF, .7, .6);
    for (final x in [38.5, 41.5, 44.5]) {
      _line(c, x, 40, x, 46, seam);
    }
    // glint on the glass
    c.save();
    c.clipRect(const Rect.fromLTWH(8, 19, 40, 28));
    if (animated) {
      final p = (_t / 3.6) % 1.0;
      final x = p < .55 ? -30.0 : -30 + 70 * ((p - .55) / .45);
      c.translate(x, 0);
    } else {
      c.translate(8, 0);
    }
    c.transform(
      (Matrix4.identity()..setEntry(0, 1, -math.tan(20 * math.pi / 180)))
          .storage,
    );
    _rect(c, 2, 14, 6, 40, _fill(0xFFFFFFFF, .42));
    c.restore();
    // awning with scallops, striped
    for (var i = 0; i < 9; i++) {
      final cx = 4.9 + i * 5.8;
      _dot(c, cx, 19, 2.9, _fill(i.isEven ? 0xFFFFFFFF : 0xFF7B5CD6));
    }
    final awning = Path()
      ..moveTo(4, 8)
      ..lineTo(52, 8)
      ..lineTo(54, 19)
      ..lineTo(2, 19)
      ..close();
    c.drawPath(awning, _fill(0xFFFFFFFF));
    final purple = _fill(0xFF7B5CD6);
    for (final s in const [
      [4.0, 10.4, 9.2, 2.0],
      [16.8, 23.2, 22.6, 15.8],
      [29.6, 36.0, 36.6, 29.8],
      [42.4, 48.8, 51.2, 44.4],
    ]) {
      c.drawPath(
        Path()
          ..moveTo(s[0], 8)
          ..lineTo(s[1], 8)
          ..lineTo(s[2], 19)
          ..lineTo(s[3], 19)
          ..close(),
        purple,
      );
    }
  }

  // ── Stay: a hotel facade at dusk ──────────────────────────────────────────

  void _stay(Canvas c) {
    _rect(c, 0, 0, 56, 56, _fill(0xFF0A3F4A, .5));
    _dot(c, 46, 9, 3.6, _fill(0xFFFFF3C4));
    _dot(c, 47.6, 8, 3, _fill(0xFF0A3F4A, .5));
    _dot(c, 9, 10, .8, _fill(0xFFFFFFFF));
    _dot(c, 15, 6, .6, _fill(0xFFFFFFFF));
    _rect(c, 9, 14, 38, 36, _fill(0xFFE9F6F7));
    _rect(c, 7, 11, 42, 4.5, _fill(0xFF0A5C65), 1);
    _rect(c, 22, 5, 12, 6, _fill(0xFF0A5C65), 1.2);
    _line(c, 24.5, 8.2, 31.5, 8.2, _stroke(0xFFFFD98A, 1.2));
    final frame = _stroke(0xFF0A5C65, 1.5);
    // left window: lit, with a bed
    _rect(c, 12, 18, 14, 12, _fill(0xFFFFC95C), 1.5);
    _rect(c, 13.5, 25, 11, 3.6, _fill(0xFFFFFFFF), .8);
    _rect(c, 13.5, 22.6, 3.8, 3, _fill(0xFFFFFFFF), 1);
    _rect(c, 13.5, 24.2, 11, 1.2, _fill(0xFF0E9AA7));
    c.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(12, 18, 14, 12),
        const Radius.circular(1.5),
      ),
      frame,
    );
    // right window: lit, with a swaying curtain
    _rect(c, 30, 18, 14, 12, _fill(0xFFFFC95C), 1.5);
    c.save();
    c.translate(33.6, 18.8);
    if (animated) {
      final sway = math.sin(_t / 3.2 * math.pi * 2) * 5 * math.pi / 180;
      c.transform((Matrix4.identity()..setEntry(0, 1, math.tan(sway))).storage);
    }
    c.translate(-33.6, -18.8);
    // the hem breathes: a slow second wave under the sway
    final billow = animated ? math.sin(_t / 2.1 * math.pi * 2 + 1) * .9 : 0.0;
    final curtain = Path()
      ..moveTo(30.8, 18.8)
      ..lineTo(36.4, 18.8)
      ..lineTo(35.6, 22.3)
      ..cubicTo(35 + billow, 24.8, 34.8 - billow, 26.8, 35.2, 29.3)
      ..lineTo(35.6, 30.3)
      ..lineTo(30.8, 30.3)
      ..close();
    c.drawPath(curtain, _fill(0xFFF4F1EA));
    c.restore();
    final flicker = animated && (_t % 5.0) > 2.4 && (_t % 5.0) < 2.6;
    _rect(c, 38, 22, 5, 7, _fill(0xFFFFFFFF, flicker ? .09 : .25));
    c.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(30, 18, 14, 12),
        const Radius.circular(1.5),
      ),
      frame,
    );
    _line(c, 37, 18, 37, 30, _stroke(0xFF0A5C65, 1));
    _line(c, 12, 34, 44, 34, _stroke(0xFF0A5C65, .8, .4));
    _rect(c, 12, 35, 7, 6, _fill(0xFFFFC95C, .85), 1);
    _rect(c, 37, 35, 7, 6, _fill(0xFFFFC95C, .85), 1);
    // arched door
    final door = Path()
      ..moveTo(22, 50)
      ..lineTo(22, 41)
      ..cubicTo(22, 35, 34, 35, 34, 41)
      ..lineTo(34, 50)
      ..close();
    c.drawPath(door, _fill(0xFFFFD98A));
    c.drawPath(door, _stroke(0xFF0A5C65, 1.5));
    _line(c, 28, 36, 28, 50, _stroke(0xFF0A5C65, .9));
    // the key tag
    c.save();
    c.translate(36.5, 40);
    _line(c, 0, 0, 0, 2, _stroke(0xFF0A5C65, .8));
    _dot(c, 0, 4.2, 2.2, _fill(0xFFFFB020));
    _dot(c, 0, 3.6, .7, _fill(0xFF0A5C65));
    final key = _stroke(0xFFFFB020, 1);
    _line(c, 0, 6.2, 0, 9, key);
    _line(c, 0, 7.8, 1.4, 7.8, key);
    _line(c, 0, 9, 1, 9, key);
    c.restore();
    _rect(c, 3, 50, 50, 6, _fill(0xFF0A5C65));
    _rect(c, 3, 50, 50, 1.4, _fill(0xFFFFFFFF, .28));
  }

  // ── Ride: a tro-tro on a moving road ──────────────────────────────────────

  void _ride(Canvas c, double margin) {
    _rect(c, -margin, 0, 56 + margin * 2, 56, _fill(0xFF0F4A2A, .25));
    _rect(c, -margin, 43, 56 + margin * 2, 13, _fill(0xFF2A2F2C));
    _rect(c, -margin, 43, 56 + margin * 2, 1.6, _fill(0xFFFFFFFF, .3));
    // moving dashes
    final shift = animated ? ((_t / .5) % 1.0) * 16 : 0.0;
    final dash = _fill(0xFFFFE8A0);
    final extra = (margin / 16).ceil();
    for (var i = -1 - extra; i < 4 + extra; i++) {
      _rect(c, i * 16 + shift, 50, 9, 1.8, dash, .9);
    }
    // headlight beam
    final u = animated ? (_t / 3.4) % 1.0 : 0.0;
    final angle = animated
        ? -18 + 32 * (.5 - .5 * math.cos(u * math.pi * 2))
        : 0.0;
    _rot(c, angle, 50, 37, () {
      c.drawPath(
        Path()
          ..moveTo(50, 36)
          ..lineTo(72, 28)
          ..lineTo(72, 46)
          ..close(),
        Paint()
          ..shader = ui.Gradient.linear(
            const Offset(50, 37),
            const Offset(72, 37),
            [const Color(0xBFFFF6C9), const Color(0x00FFF6C9)],
          ),
      );
    });
    // roof rack and luggage
    _rect(c, 8.5, 12, 30, 1.6, _fill(0xFF2A2F2C), .8);
    _line(c, 10, 13.6, 10, 15.6, _stroke(0xFF2A2F2C, 1));
    _line(c, 37, 13.6, 37, 15.6, _stroke(0xFF2A2F2C, 1));
    _rect(c, 12, 7.2, 9, 4.8, _fill(0xFFFF8A3D), 1.4);
    _rect(c, 23, 8.5, 11, 3.5, _fill(0xFF8E6FDB), 1.2);
    // the body
    final body = Path()
      ..moveTo(7, 41)
      ..lineTo(7, 19)
      ..cubicTo(7, 17, 8.4, 15.6, 10.4, 15.6)
      ..lineTo(37, 15.6)
      ..cubicTo(39.4, 15.6, 40.7, 16.6, 41.8, 18.4)
      ..lineTo(47, 28.5)
      ..cubicTo(47.8, 29.7, 48.2, 30.9, 48.2, 32.5)
      ..lineTo(48.2, 41)
      ..close();
    c.drawPath(body, _fill(0xFFFFFFFF));
    _rect(c, 7, 31, 41.2, 4.2, _fill(0xFF2F9E5B));
    _rect(c, 7, 35.2, 41.2, 1.8, _fill(0xFFFFC72C));
    final glass = _fill(0xFF7FC9F0);
    _rect(c, 10, 18.5, 8, 8, glass);
    _rect(c, 20, 18.5, 8, 8, glass);
    _rect(c, 30, 18.5, 6.5, 8, glass);
    c.drawPath(
      Path()
        ..moveTo(38.6, 18.5)
        ..lineTo(40.8, 18.5)
        ..cubicTo(41.6, 18.5, 42, 18.8, 42.5, 19.5)
        ..lineTo(45.7, 25.5)
        ..lineTo(38.6, 25.5)
        ..close(),
      glass,
    );
    _rect(c, 10, 18.5, 3, 8, _fill(0xFFFFFFFF, .35));
    _rect(c, 46, 30, 3.6, 3, _fill(0xFFFFF6C9), 1.2);
    _rect(c, 6, 30.6, 2.6, 2.6, _fill(0xFFE0452C), 1);
    // wheels turn
    final spin = animated ? _t / .7 * math.pi * 2 : 0.0;
    for (final cx in [16.0, 40.0]) {
      _dot(c, cx, 41.5, 4.8, _fill(0xFF14181A));
      _dot(c, cx, 41.5, 2, _fill(0xFFC9D1D4));
      c.save();
      c.translate(cx, 41.5);
      c.rotate(spin);
      final spoke = _stroke(0xFF14181A, .7);
      _line(c, 0, -1.9, 0, 1.9, spoke);
      _line(c, -1.9, 0, 1.9, 0, spoke);
      c.restore();
    }
  }

  // ── Fuel: a forecourt with a canopy and a pump ────────────────────────────

  void _fuel(Canvas c, double margin) {
    _rect(c, -margin, 0, 56 + margin * 2, 56, _fill(0xFF4A3900, .3));
    _rect(c, -margin, 46, 56 + margin * 2, 10, _fill(0xFF3A3426));
    _rect(c, -margin, 46, 56 + margin * 2, 1.6, _fill(0xFFFFFFFF, .28));
    // canopy
    _rect(c, 0, 6, 56, 7, _fill(0xFFFFFFFF));
    _rect(c, 0, 6, 56, 2.2, _fill(0xFFE0A100));
    _rect(c, 0, 11, 56, 2, _fill(0xFFFFE49A));
    _rect(c, 9, 13, 3.4, 33, _fill(0xFFD9D3C2));
    _rect(c, 45, 13, 3.4, 33, _fill(0xFFD9D3C2));
    // island and pump
    _rect(c, 15, 42, 26, 5, _fill(0xFF8C8878), 1.4);
    _rect(c, 15, 42, 26, 1.4, _fill(0xFFFFFFFF, .35));
    _rect(c, 19, 19, 16, 24, _fill(0xFFFFFFFF), 2.6);
    _rect(c, 19, 36, 16, 7, _fill(0xFFE0A100));
    _rect(c, 19, 19, 16, 3.4, _fill(0xFFE0A100), 2);
    _rect(c, 21.5, 24, 11, 7, _fill(0xFF2A2000), 1.2);
    // the display shows a dash: no price is known
    _rect(c, 25, 27, 4, 1, _fill(0xFFFFD166), .5);
    _rect(c, 23, 32.5, 8, 1.8, _fill(0xFFC9D1D4), .9);
    // hose, holster, nozzle
    c.drawPath(
      Path()
        ..moveTo(35, 24)
        ..lineTo(37, 24)
        ..cubicTo(40.4, 24, 41.6, 26, 41.6, 29)
        ..lineTo(41.6, 37)
        ..cubicTo(41.6, 39.6, 43.4, 40, 43.4, 40),
      _stroke(0xFF2A2000, 2.2),
    );
    c.drawPath(
      Path()
        ..moveTo(43.4, 40.2)
        ..lineTo(47.6, 40.2)
        ..lineTo(49, 36)
        ..lineTo(45.2, 36)
        ..close(),
      _fill(0xFF2A2000),
    );
    _line(c, 47.6, 36.2, 50.8, 34.6, _stroke(0xFF2A2000, 2));
    // the falling drop
    double dy = 0, alpha = 1;
    if (animated) {
      final p = (_t / 1.7) % 1.0;
      dy = p * 11;
      alpha = p < .15 ? p / .15 : (p < .8 ? 1 : (1 - p) / .2);
    }
    c.save();
    c.translate(0, dy);
    c.drawPath(
      Path()
        ..moveTo(50.6, 38.4)
        ..cubicTo(49.3, 40.4, 49.3, 41.4, 50.6, 41.6)
        ..cubicTo(51.9, 41.4, 51.9, 40.4, 50.6, 38.4)
        ..close(),
      _fill(0xFFFFFFFF, alpha.clamp(0.0, 1.0)),
    );
    c.restore();
    // where the drop lands, one small ring spreads and fades
    if (animated) {
      final p = (_t / 1.7) % 1.0;
      if (p > .72) {
        final k = (p - .72) / .28;
        c.drawOval(
          Rect.fromCenter(
            center: const Offset(50.6, 50.4),
            width: 2 + 7 * k,
            height: 1 + 2.2 * k,
          ),
          _stroke(0xFFFFFFFF, .6, .55 * (1 - k)),
        );
      }
    }
  }
}
