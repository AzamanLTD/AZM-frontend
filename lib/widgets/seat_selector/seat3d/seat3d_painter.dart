// =============================================================================
// AZAMAN — SEAT 3D PAINTER
//
// Draws the turntable frame, then every seat as two small boxes (cushion and
// backrest) projected with the frame's own camera, far seats first. Only the
// faces turned to the camera are drawn. A selected seat sits in a soft pool of
// the accent colour on the cabin floor and is outlined: that is the one
// deliberate highlight on this screen.
// =============================================================================

import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import 'package:azaman/widgets/seat_selector/seat_layout_models.dart';
import 'seat3d_catalogue.dart';
import 'seat3d_geometry.dart';

/// Colours of the seats. The cabin in the sprite is a fixed dark blue-grey, so
/// these are fixed light/grey tones that read on it in both app modes; only the
/// selection takes the app's accent.
@immutable
class Seat3dPalette {
  const Seat3dPalette({
    required this.accent,
    required this.onAccent,
    this.available = const Color(0xFFE7ECF3),
    this.vip = const Color(0xFFEAD7A4),
    this.taken = const Color(0xFF6A7280),
    this.driver = const Color(0xFF262C36),
    this.label = const Color(0xFF263040),
  });

  final Color accent;
  final Color onAccent;
  final Color available;
  final Color vip;
  final Color taken;
  final Color driver;
  final Color label;
}

/// How a seat is drawn.
enum Seat3dLook { available, vip, selected, taken, driver, crew }

Seat3dLook lookOf(Seat3dSeat s, Set<String> selected) {
  if (s.isDriver) return Seat3dLook.driver;
  if (s.isCrew) return Seat3dLook.crew;
  if (selected.contains(s.id)) return Seat3dLook.selected;
  if (!s.slot.isTappable) return Seat3dLook.taken;
  return s.slot.tier == SeatTier.standard
      ? Seat3dLook.available
      : Seat3dLook.vip;
}

Color _shade(Color c, double f) => Color.fromARGB(
  (c.a * 255).round(),
  (c.r * 255 * f).round().clamp(0, 255),
  (c.g * 255 * f).round().clamp(0, 255),
  (c.b * 255 * f).round().clamp(0, 255),
);

class Seat3dPainter extends CustomPainter {
  Seat3dPainter({
    required this.body,
    required this.layout,
    required this.selected,
    required this.palette,
    required this.yawDeg,
    required this.frame,
  });

  final Seat3dBody body;
  final VehicleLayout layout;
  final Set<String> selected;
  final Seat3dPalette palette;
  final double yawDeg;
  final ui.Image? frame;

  static final Map<String, TextPainter> _labels = {};

  @override
  void paint(Canvas canvas, Size size) {
    final proj = Seat3dProjector(body: body, yawDeg: yawDeg, size: size);
    final img = frame;
    if (img != null) {
      canvas.drawImageRect(
        img,
        Rect.fromLTWH(0, 0, img.width.toDouble(), img.height.toDouble()),
        proj.frameRect,
        Paint()..filterQuality = FilterQuality.medium,
      );
    }

    final seats = placeSeats(layout, body);
    final order = [...seats]
      ..sort(
        (a, b) => proj
            .depth(b.x, b.y, body.floorZ)
            .compareTo(proj.depth(a.x, a.y, body.floorZ)),
      );

    // Selection pools first, under every seat.
    for (final s in order) {
      if (lookOf(s, selected) != Seat3dLook.selected) continue;
      _pool(canvas, proj, s);
    }
    for (final s in order) {
      _seat(canvas, proj, s);
    }
  }

  void _pool(Canvas canvas, Seat3dProjector proj, Seat3dSeat s) {
    const grow = 0.16;
    final z = body.floorZ + 0.02;
    final path = Path()
      ..addPolygon([
        proj.project(s.x - s.sizeX / 2 - grow, s.y - s.sizeY / 2 - grow, z),
        proj.project(s.x + s.sizeX / 2 + grow, s.y - s.sizeY / 2 - grow, z),
        proj.project(s.x + s.sizeX / 2 + grow, s.y + s.sizeY / 2 + grow, z),
        proj.project(s.x - s.sizeX / 2 - grow, s.y + s.sizeY / 2 + grow, z),
      ], true);
    canvas.drawPath(
      path,
      Paint()
        ..color = palette.accent.withValues(alpha: 0.55)
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, 9 * proj.scale),
    );
  }

  void _seat(Canvas canvas, Seat3dProjector proj, Seat3dSeat s) {
    final look = lookOf(s, selected);
    final base = switch (look) {
      Seat3dLook.available => palette.available,
      Seat3dLook.vip => palette.vip,
      Seat3dLook.selected => palette.accent,
      Seat3dLook.taken => palette.taken,
      Seat3dLook.driver => palette.driver,
      Seat3dLook.crew => _shade(palette.taken, 0.7),
    };
    final boxes = seatBoxes(s, body);
    final pair = [boxes.cushion, boxes.back]
      ..sort(
        (a, b) => proj
            .depth(b.cx, b.cy, b.cz)
            .compareTo(proj.depth(a.cx, a.cy, a.cz)),
      );
    for (final b in pair) {
      _box(canvas, proj, b, base);
    }
    if (look == Seat3dLook.selected) {
      canvas.drawPath(
        seatHull(s, proj),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.6
          ..strokeJoin = StrokeJoin.round
          ..color = Colors.white.withValues(alpha: 0.9),
      );
    }
    if (look == Seat3dLook.driver) {
      _wheel(canvas, proj, s);
    }
    final text = s.isBookable ? s.slot.seatLabel : null;
    if (text != null && text.isNotEmpty) {
      final c = proj.project(
        s.x + s.sizeX * 0.1,
        s.y,
        boxes.cushion.z1 + 0.005,
      );
      final onTone = look == Seat3dLook.selected
          ? palette.onAccent
          : look == Seat3dLook.taken
          ? Colors.white70
          : palette.label;
      _text(canvas, text, c, onTone, 9.5 * math.max(proj.scale, 0.8));
    }
  }

  void _box(Canvas canvas, Seat3dProjector proj, Seat3dBox b, Color base) {
    Offset p(double x, double y, double z) => proj.project(x, y, z);
    final faces = <(double, double, double, List<Offset>, double)>[
      // (nx, ny, nz, corners, shade)
      (
        0,
        0,
        1,
        [
          p(b.x0, b.y0, b.z1),
          p(b.x1, b.y0, b.z1),
          p(b.x1, b.y1, b.z1),
          p(b.x0, b.y1, b.z1),
        ],
        1.0,
      ),
      (
        1,
        0,
        0,
        [
          p(b.x1, b.y0, b.z0),
          p(b.x1, b.y1, b.z0),
          p(b.x1, b.y1, b.z1),
          p(b.x1, b.y0, b.z1),
        ],
        0.82,
      ),
      (
        -1,
        0,
        0,
        [
          p(b.x0, b.y0, b.z0),
          p(b.x0, b.y1, b.z0),
          p(b.x0, b.y1, b.z1),
          p(b.x0, b.y0, b.z1),
        ],
        0.7,
      ),
      (
        0,
        1,
        0,
        [
          p(b.x0, b.y1, b.z0),
          p(b.x1, b.y1, b.z0),
          p(b.x1, b.y1, b.z1),
          p(b.x0, b.y1, b.z1),
        ],
        0.76,
      ),
      (
        0,
        -1,
        0,
        [
          p(b.x0, b.y0, b.z0),
          p(b.x1, b.y0, b.z0),
          p(b.x1, b.y0, b.z1),
          p(b.x0, b.y0, b.z1),
        ],
        0.88,
      ),
    ];
    final paint = Paint()..style = PaintingStyle.fill;
    for (final f in faces) {
      if (!proj.faceVisible(f.$1, f.$2, f.$3)) continue;
      paint.color = _shade(base, f.$5);
      canvas.drawPath(Path()..addPolygon(f.$4, true), paint);
    }
  }

  void _wheel(Canvas canvas, Seat3dProjector proj, Seat3dSeat s) {
    final x = s.x + s.sizeX / 2 + 0.16;
    final z = body.floorZ + 0.42;
    final pts = <Offset>[
      for (var i = 0; i < 20; i++)
        proj.project(
          x,
          s.y + math.cos(i * math.pi / 10) * 0.2,
          z + math.sin(i * math.pi / 10) * 0.2,
        ),
    ];
    canvas.drawPath(
      Path()..addPolygon(pts, true),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..color = const Color(0xFF111418),
    );
  }

  void _text(Canvas canvas, String text, Offset at, Color color, double size) {
    final key = '$text|${color.toARGB32()}|${size.toStringAsFixed(1)}';
    final tp = _labels.putIfAbsent(key, () {
      if (_labels.length > 200) _labels.clear();
      return TextPainter(
        text: TextSpan(
          text: text,
          style: TextStyle(
            color: color,
            fontSize: size,
            fontWeight: FontWeight.w800,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
    });
    tp.paint(canvas, at - Offset(tp.width / 2, tp.height / 2));
  }

  @override
  bool shouldRepaint(Seat3dPainter old) =>
      old.yawDeg != yawDeg ||
      old.frame != frame ||
      old.selected != selected ||
      old.layout != layout ||
      old.palette != palette ||
      old.body != body;
}
