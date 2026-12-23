// =============================================================================
// AZAMAN — SEAT STAGE PAINTER
//
// Draws the vehicle for both views and every point between them, from one
// camera (see seat_stage_geometry.dart):
//
//   under-layer   ground shadow, wheels, the outline of the body, the glass,
//                 the cabin floor, the doors. Fades out as the real render
//                 fades in.
//   render        the turntable frame, once the camera is near its angle.
//   seats         cushion and backrest, drawn as boxes through the camera, so
//                 flat squircles from above and seats in the cabin from the
//                 side. Free, yours, taken, held and not-for-sale each have
//                 their own look; the driver and the mate are drawn, never sold.
//   labels        seat number and price on the plan; "your seat" pin in 3D.
//
// No glow: the one highlight is the colour of your seat, a crisp ring on the
// floor under it and a contact shadow.
// =============================================================================

import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import 'package:azaman/widgets/seat_selector/seat_layout_models.dart';

import 'seat3d_catalogue.dart';
import 'seat3d_geometry.dart';
import 'seat_stage_geometry.dart';

/// Colours of the stage. The app's colours for the body and the floor, fixed
/// light and grey tones for the seats so they read on both app modes, and the
/// app's accent for the seat that is yours.
@immutable
class Seat3dPalette {
  const Seat3dPalette({
    required this.accent,
    required this.onAccent,
    this.available = const Color(0xFFFFFFFF),
    this.vip = const Color(0xFFEFD99B),
    this.taken = const Color(0xFF8A93A3),
    this.held = const Color(0xFFE2A83C),
    this.driver = const Color(0xFF2B323E),
    this.label = const Color(0xFF263040),
    this.bodyFill = const Color(0xFFFFFFFF),
    this.bodyStroke = const Color(0xFFB9C1CF),
    this.floor = const Color(0xFFE3E8F0),
    this.glass = const Color(0xFF9CC4E8),
    this.door = const Color(0xFFCBD3E0),
    this.ink = const Color(0xFF5E6878),
  });

  final Color accent;
  final Color onAccent;
  final Color available;
  final Color vip;
  final Color taken;
  final Color held;
  final Color driver;
  final Color label;
  final Color bodyFill;
  final Color bodyStroke;
  final Color floor;
  final Color glass;
  final Color door;

  /// Text and marks on the body (front label, door label).
  final Color ink;

  @override
  bool operator ==(Object other) =>
      other is Seat3dPalette &&
      other.accent == accent &&
      other.onAccent == onAccent &&
      other.available == available &&
      other.vip == vip &&
      other.taken == taken &&
      other.held == held &&
      other.driver == driver &&
      other.label == label &&
      other.bodyFill == bodyFill &&
      other.bodyStroke == bodyStroke &&
      other.floor == floor &&
      other.glass == glass &&
      other.door == door &&
      other.ink == ink;

  @override
  int get hashCode => Object.hash(
    accent,
    onAccent,
    available,
    vip,
    taken,
    held,
    driver,
    label,
    bodyFill,
    bodyStroke,
    floor,
    glass,
    door,
    ink,
  );
}

/// How a seat is drawn.
enum Seat3dLook { available, vip, selected, taken, held, blocked, driver, crew }

Seat3dLook lookOf(Seat3dSeat s, Set<String> selected) {
  if (s.isDriver) return Seat3dLook.driver;
  if (s.isCrew) return Seat3dLook.crew;
  if (selected.contains(s.id)) return Seat3dLook.selected;
  switch (s.slot.status) {
    case SeatBookStatus.reserved:
      return Seat3dLook.held;
    case SeatBookStatus.blocked:
      return Seat3dLook.blocked;
    case SeatBookStatus.booked:
      return Seat3dLook.taken;
    case SeatBookStatus.available:
      return s.slot.tier == SeatTier.standard
          ? Seat3dLook.available
          : Seat3dLook.vip;
  }
}

Color _shade(Color c, double f) => Color.fromARGB(
  (c.a * 255).round(),
  (c.r * 255 * f).round().clamp(0, 255),
  (c.g * 255 * f).round().clamp(0, 255),
  (c.b * 255 * f).round().clamp(0, 255),
);

double _smooth(double a, double b, double x) {
  final t = ((x - a) / (b - a)).clamp(0.0, 1.0);
  return t * t * (3 - 2 * t);
}

class SeatStagePainter extends CustomPainter {
  SeatStagePainter({
    required this.body,
    required this.layout,
    required this.selected,
    required this.palette,
    required this.morph,
    required this.yawDeg,
    required this.frame,
    required this.priceFor,
    this.planHeight,
    this.planOffset = 0,
    this.curve = Curves.easeInOutCubic,
  }) : super(repaint: morph);

  final Seat3dBody body;
  final VehicleLayout layout;
  final Set<String> selected;
  final Seat3dPalette palette;

  /// 0 = the plan from above, 1 = the 3D view.
  final Animation<double> morph;

  /// Where the 3D view is turned to (degrees).
  final double yawDeg;
  final ui.Image? frame;
  final String Function(String seatId) priceFor;
  final Curve curve;
  final double? planHeight;
  final double planOffset;

  static final Map<String, TextPainter> _labels = {};

  double get _e => curve.transform(morph.value.clamp(0.0, 1.0));

  @override
  void paint(Canvas canvas, Size size) {
    final e = _e;
    final seats = placeSeats(layout, body);
    final plan = SeatStagePlan(
      body: body,
      seats: seats,
      size: size,
      planHeight: planHeight,
      planOffset: planOffset,
    );
    final cam = plan.cameraAt(e, yawDeg);

    final underAlpha = frame == null ? 1.0 : 1 - _smooth(0.5, 0.92, e);
    final frameAlpha = frame == null ? 0.0 : _smooth(0.35, 0.85, e);

    if (underAlpha > 0.01) {
      canvas.saveLayer(
        Offset.zero & size,
        Paint()..color = Color.fromRGBO(0, 0, 0, underAlpha),
      );
      _underlay(canvas, cam, plan, seats, e);
      canvas.restore();
    }
    final img = frame;
    if (img != null && frameAlpha > 0.01) {
      final w = body.worldAcrossWidth * cam.pxPerMetre;
      final h = w * body.frameHeight / body.frameWidth;
      canvas.drawImageRect(
        img,
        Rect.fromLTWH(0, 0, img.width.toDouble(), img.height.toDouble()),
        Rect.fromCenter(
          center: cam.centre + Offset(0, cam.shiftY),
          width: w,
          height: h,
        ),
        Paint()
          ..filterQuality = FilterQuality.medium
          ..color = Color.fromRGBO(255, 255, 255, frameAlpha),
      );
    }

    final order = [...seats]
      ..sort(
        (a, b) => cam
            .depth(b.x, b.y, body.floorZ)
            .compareTo(cam.depth(a.x, a.y, body.floorZ)),
      );
    for (final s in order) {
      if (lookOf(s, selected) == Seat3dLook.selected) {
        _floorRing(canvas, cam, plan, s, e);
      }
    }
    for (final s in order) {
      _seat(canvas, cam, plan, s, e);
    }
    if (img != null && frameAlpha > 0.01 && body.shell.isNotEmpty) {
      _shell(canvas, cam, frameAlpha);
    }
    for (final s in order) {
      if (lookOf(s, selected) == Seat3dLook.selected) {
        _pin(canvas, cam, s, e);
      }
    }
  }

  // ── under-layer ───────────────────────────────────────────────────────────

  // The exported faces share the turntable camera and the seat morph. Draw
  // only the near side so the far windows cannot cross the passenger labels.
  void _shell(Canvas canvas, SeatStageCamera cam, double alpha) {
    final paint = Paint()..strokeJoin = StrokeJoin.round;
    for (final f in body.shell) {
      final (x, y, z) = f.normal;
      if (!cam.faceVisible(x, y, z)) continue;
      final points = [for (final (a, b, c) in f.vertices) cam.project(a, b, c)];
      if (points.length < 3) continue;
      final path = Path()..addPolygon(points, true);
      final roof = z > .96;
      paint.style = PaintingStyle.fill;
      paint.color = f.glass
          ? Color.fromRGBO(24, 91, 108, .19 * alpha)
          : Color.fromRGBO(218, 235, 239, (roof ? 0.085 : .26) * alpha);
      canvas.drawPath(path, paint);
      paint.style = PaintingStyle.stroke;
      paint.strokeWidth = f.glass ? 0.9 : 1.2;
      paint.color = Color.fromRGBO(43, 77, 91, (f.glass ? 0.58 : .42) * alpha);
      canvas.drawPath(path, paint);
    }
  }

  /// A polygon with its corners rounded by [r] pixels.
  Path _rounded(List<Offset> pts, double r) {
    final n = pts.length;
    final p = Path();
    for (var i = 0; i < n; i++) {
      final prev = pts[(i - 1 + n) % n];
      final cur = pts[i];
      final next = pts[(i + 1) % n];
      final a = cur - prev;
      final b = next - cur;
      final ra = math.min(r, a.distance / 2);
      final rb = math.min(r, b.distance / 2);
      final start = cur - (a / a.distance) * ra;
      final end = cur + (b / b.distance) * rb;
      if (i == 0) {
        p.moveTo(start.dx, start.dy);
      } else {
        p.lineTo(start.dx, start.dy);
      }
      p.quadraticBezierTo(cur.dx, cur.dy, end.dx, end.dy);
    }
    return p..close();
  }

  List<Offset> _screenPoly(SeatStageCamera cam, List<Offset> pts, double z) => [
    for (final o in pts) cam.project(o.dx, o.dy, z),
  ];

  void _underlay(
    Canvas canvas,
    SeatStageCamera cam,
    SeatStagePlan plan,
    List<Seat3dSeat> seats,
    double e,
  ) {
    final outline = bodyOutline(body);
    final zTop = body.floorZ + 0.05;
    final pxCorner = ui.lerpDouble(26, 12, e)!;
    final bodyPts = _screenPoly(cam, outline, zTop);

    // Ground shadow.
    final shadow = _screenPoly(cam, outline, 0);
    canvas.drawPath(
      _rounded(shadow, pxCorner).shift(Offset(0, 5 * (1 - e) + 2)),
      Paint()
        ..color = Colors.black.withValues(alpha: 0.16)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 9),
    );

    // Wheels poke out of the body at the axles.
    final ax = axleXs(body);
    final hy = body.outerWidth / 2;
    final wheelPaint = Paint()..color = const Color(0xFF1B2029);
    for (final x in [ax.front, ax.rear]) {
      for (final side in [-1.0, 1.0]) {
        final y0 = side * (hy - 0.12);
        final y1 = side * (hy + 0.06);
        final pts = [
          Offset(x - 0.38, y0),
          Offset(x + 0.38, y0),
          Offset(x + 0.38, y1),
          Offset(x - 0.38, y1),
        ];
        canvas.drawPath(_rounded(_screenPoly(cam, pts, 0.32), 5), wheelPaint);
      }
    }

    // Body.
    final bodyPath = _rounded(bodyPts, pxCorner);
    canvas.drawPath(bodyPath, Paint()..color = palette.bodyFill);
    canvas.drawPath(
      bodyPath,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..strokeJoin = StrokeJoin.round
        ..color = palette.bodyStroke,
    );

    // Everything else sits inside the body.
    canvas.save();
    canvas.clipPath(bodyPath);

    final xFront = body.cabinXMax - body.frontPad;
    final xRear = body.cabinXMin + body.rearPad;
    final hx = body.outerLength / 2;
    final yIn = hy - 0.1;

    // Bonnet (darker, with a centre crease) and boot.
    final hood = _rounded(
      _screenPoly(cam, [
        Offset(hx + 0.2, -hy),
        Offset(hx + 0.2, hy),
        Offset(xFront + 0.5, hy),
        Offset(xFront + 0.5, -hy),
      ], zTop),
      1,
    );
    canvas.drawPath(hood, Paint()..color = _shade(palette.bodyFill, 0.94));
    final crease = cam.project(hx - 0.1, 0, zTop);
    final creaseEnd = cam.project(xFront + 0.55, 0, zTop);
    canvas.drawLine(
      crease,
      creaseEnd,
      Paint()
        ..strokeWidth = 1.2
        ..color = palette.bodyStroke.withValues(alpha: 0.7),
    );

    // Cabin floor.
    final floorPts = [
      Offset(xFront, yIn),
      Offset(xRear, yIn),
      Offset(xRear, -yIn),
      Offset(xFront, -yIn),
    ];
    canvas.drawPath(
      _rounded(_screenPoly(cam, floorPts, body.floorZ), 8),
      Paint()..color = palette.floor,
    );

    // Windscreen and rear window.
    final glass = Paint()..color = palette.glass.withValues(alpha: 0.62);
    final wsBack = yIn;
    final wsFront = yIn * 0.84;
    final screen = _rounded(
      _screenPoly(cam, [
        Offset(xFront, wsBack),
        Offset(xFront + 0.5, wsFront),
        Offset(xFront + 0.5, -wsFront),
        Offset(xFront, -wsBack),
      ], zTop),
      6,
    );
    canvas.drawPath(screen, glass);
    canvas.drawPath(
      screen,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2
        ..color = palette.bodyStroke,
    );
    // A glint across the glass.
    final g0 = cam.project(xFront + 0.12, wsBack * 0.7, zTop);
    final g1 = cam.project(xFront + 0.38, wsBack * 0.25, zTop);
    canvas.drawLine(
      g0,
      g1,
      Paint()
        ..strokeWidth = 2.4
        ..strokeCap = StrokeCap.round
        ..color = Colors.white.withValues(alpha: 0.55),
    );
    final rear = _rounded(
      _screenPoly(cam, [
        Offset(xRear, yIn * 0.9),
        Offset(xRear - 0.28, yIn * 0.8),
        Offset(xRear - 0.28, -yIn * 0.8),
        Offset(xRear, -yIn * 0.9),
      ], zTop),
      5,
    );
    canvas.drawPath(rear, glass);

    // Lights.
    for (final side in [-1.0, 1.0]) {
      final hl = cam.project(hx - 0.08, side * hy * 0.7, zTop);
      canvas.drawCircle(hl, 3.2, Paint()..color = const Color(0xFFF6C95A));
      final tl = cam.project(-hx + 0.08, side * hy * 0.78, zTop);
      canvas.drawCircle(tl, 3.2, Paint()..color = const Color(0xFFD9544F));
    }
    canvas.restore();

    // Doors, on the outline, over the clip.
    final span = xFront - xRear;
    for (final d in body.doors) {
      final xa = xFront - d.from * span;
      final xb = xFront - d.to * span;
      final side = d.right ? -1.0 : 1.0;
      final panel = [
        Offset(xa, side * (hy + 0.01)),
        Offset(xb, side * (hy + 0.01)),
        Offset(xb, side * (hy - 0.16)),
        Offset(xa, side * (hy - 0.16)),
      ];
      final pPath = _rounded(_screenPoly(cam, panel, zTop), 4);
      canvas.drawPath(pPath, Paint()..color = palette.door);
      canvas.drawPath(
        pPath,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.2
          ..color = palette.bodyStroke,
      );
      if (d.sliding) {
        final a = cam.project((xa + xb) / 2, side * (hy - 0.08), zTop);
        canvas.drawLine(
          a.translate(0, -5),
          a.translate(0, 5),
          Paint()
            ..strokeWidth = 1.4
            ..color = palette.ink.withValues(alpha: 0.7),
        );
      }
    }
    // One "Door" label on the kerb side, beside the widest door, on the plan.
    final labelAlpha = (1 - _smooth(0.0, 0.35, e));
    if (labelAlpha > 0.02) {
      final right = body.doors.where((d) => d.right).toList();
      if (right.isNotEmpty) {
        right.sort((a, b) => (b.to - b.from).compareTo(a.to - a.from));
        final d = right.first;
        final xm = xFront - (d.from + d.to) / 2 * span;
        final at = cam.project(xm, -(hy + 0.06), zTop);
        final tp = _text('Door', 11, palette.ink.withValues(alpha: labelAlpha));
        if (at.dx + 6 + tp.width < cam.size.width) {
          tp.paint(canvas, at + Offset(6, -tp.height / 2));
          final arrow = Path()
            ..moveTo(at.dx + 1, at.dy - 4)
            ..lineTo(at.dx + 5, at.dy)
            ..lineTo(at.dx + 1, at.dy + 4);
          canvas.drawPath(
            arrow,
            Paint()
              ..style = PaintingStyle.stroke
              ..strokeWidth = 1.4
              ..strokeCap = StrokeCap.round
              ..color = palette.ink.withValues(alpha: labelAlpha),
          );
        }
      }
      // The front, spelled out above the bonnet.
      final nose = cam.project(hx, 0, zTop);
      final tp = _text(
        'FRONT',
        11,
        palette.ink.withValues(alpha: labelAlpha),
        weight: FontWeight.w800,
        spacing: 1.4,
      );
      final top = nose.dy - tp.height - 9;
      if (top > -2) {
        tp.paint(canvas, Offset(nose.dx - tp.width / 2, top));
        final tri = Path()
          ..moveTo(nose.dx, nose.dy - 8)
          ..lineTo(nose.dx - 4, nose.dy - 3)
          ..lineTo(nose.dx + 4, nose.dy - 3)
          ..close();
        canvas.drawPath(
          tri,
          Paint()..color = palette.ink.withValues(alpha: labelAlpha),
        );
      }
    }
  }

  // ── seats ─────────────────────────────────────────────────────────────────

  Color _fillFor(Seat3dLook look) => switch (look) {
    Seat3dLook.available => palette.available,
    Seat3dLook.vip => palette.vip,
    Seat3dLook.selected => palette.accent,
    Seat3dLook.taken => palette.taken,
    Seat3dLook.held => palette.held.withValues(alpha: 0.55),
    Seat3dLook.blocked => _shade(palette.taken, 0.9),
    Seat3dLook.driver => palette.driver,
    Seat3dLook.crew => _shade(palette.taken, 0.7),
  };

  /// A rounded rectangle in the car frame, as points. [rx] and [ry] are the
  /// corner radii along and across (metres).
  List<Offset> _roundRect(
    double x0,
    double x1,
    double y0,
    double y1,
    double rx,
    double ry,
  ) {
    rx = math.min(rx, (x1 - x0) / 2);
    ry = math.min(ry, (y1 - y0) / 2);
    const seg = 5;
    final out = <Offset>[];
    void corner(double cx, double cy, double a0) {
      for (var i = 0; i <= seg; i++) {
        final a = (a0 + 90 * i / seg) * math.pi / 180;
        out.add(Offset(cx + rx * math.cos(a), cy + ry * math.sin(a)));
      }
    }

    corner(x1 - rx, y1 - ry, 0);
    corner(x0 + rx, y1 - ry, 90);
    corner(x0 + rx, y0 + ry, 180);
    corner(x1 - rx, y0 + ry, 270);
    return out;
  }

  void _seat(
    Canvas canvas,
    SeatStageCamera cam,
    SeatStagePlan plan,
    Seat3dSeat s,
    double e,
  ) {
    final look = lookOf(s, selected);
    final base = _fillFor(look);
    final sz = plan.seatSize(s, e);
    final thick = plan.backThickness(e);
    final z0 = body.floorZ + seat3dClearance;
    // Seat corners are squircles: 0.32 of the short side on the plan.
    final rPx = 0.3 * math.min(plan.pitchXPx, plan.pitchYPx).clamp(30, 60);
    final rx = ui.lerpDouble(rPx / plan.ppmTop, 0.07, e)!;
    final ry = ui.lerpDouble(rPx / (plan.ppmTop * plan.across), 0.07, e)!;

    final cushion = Seat3dBox(
      s.x - sz.x / 2,
      s.x + sz.x / 2,
      s.y - sz.y / 2,
      s.y + sz.y / 2,
      z0,
      z0 + seat3dCushionHeight,
    );
    final back = Seat3dBox(
      s.x - sz.x / 2,
      s.x - sz.x / 2 + thick,
      s.y - sz.y / 2,
      s.y + sz.y / 2,
      z0 + seat3dCushionHeight,
      z0 + seat3dCushionHeight + seat3dBackHeight,
    );

    // A soft contact shadow on the floor, strongest on the plan.
    final foot = _roundRect(
      cushion.x0,
      cushion.x1,
      cushion.y0,
      cushion.y1,
      rx,
      ry,
    );
    final shadowPath = Path()
      ..addPolygon([for (final o in foot) cam.project(o.dx, o.dy, z0)], true);
    canvas.drawPath(
      shadowPath.shift(Offset(0, ui.lerpDouble(2.5, 1, e)!)),
      Paint()
        ..color = Colors.black.withValues(
          alpha: look == Seat3dLook.selected ? 0.28 : 0.14,
        )
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 3),
    );

    final pair = [cushion, back]
      ..sort(
        (a, b) =>
            cam.depth(b.cx, b.cy, b.cz).compareTo(cam.depth(a.cx, a.cy, a.cz)),
      );
    for (final b in pair) {
      final isBack = identical(b, back);
      _box(
        canvas,
        cam,
        b,
        isBack ? _shade(base, 0.86) : base,
        rx: isBack ? math.min(rx, thick / 2) : rx,
        ry: ry,
        sides: e > 0.02,
      );
    }

    // The outline of the seat on the plan, so free seats read on the floor.
    final topAlpha = 1 - _smooth(0.0, 0.4, e);
    if (topAlpha > 0.02) {
      final top = [
        for (final o in _roundRect(
          cushion.x0,
          cushion.x1,
          cushion.y0,
          cushion.y1,
          rx,
          ry,
        ))
          cam.project(o.dx, o.dy, cushion.z1),
      ];
      final outline = Path()..addPolygon(top, true);
      final isOpen = look == Seat3dLook.available || look == Seat3dLook.vip;
      canvas.drawPath(
        outline,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = look == Seat3dLook.selected ? 2.4 : 1.1
          ..strokeJoin = StrokeJoin.round
          ..color = look == Seat3dLook.selected
              ? Colors.white.withValues(alpha: topAlpha)
              : (isOpen
                    ? palette.bodyStroke.withValues(alpha: topAlpha)
                    : Colors.transparent),
      );
      if (look == Seat3dLook.held) {
        // Held for another passenger: an amber outline.
        canvas.drawPath(
          outline,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2
            ..color = palette.held.withValues(alpha: topAlpha),
        );
      }
      // The arm pads and piped backrest belong to the flat map only.
      // Fade these at the same rate as its labels, before the camera turns.
      if (!s.isDriver && !s.isCrew) {
        final seat = outline.getBounds();
        final w = seat.width, h = seat.height;
        final edge = Color.lerp(
          base,
          look == Seat3dLook.selected ? palette.onAccent : palette.label,
          .33,
        )!.withValues(alpha: topAlpha);
        final pad = Paint()..color = edge;
        final seam = Paint()
          ..color = base.withValues(alpha: topAlpha * .85)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1
          ..strokeCap = StrokeCap.round;
        for (final x in [seat.left, seat.right]) {
          canvas.drawRRect(
            RRect.fromRectAndRadius(
              Rect.fromCenter(
                center: Offset(x, seat.top + h * .56),
                width: w * .105,
                height: h * .52,
              ),
              Radius.circular(w * .052),
            ),
            pad,
          );
        }
        final backrest = Rect.fromCenter(
          center: Offset(seat.center.dx, seat.bottom - h * .078),
          width: w * .86,
          height: h * .18,
        );
        canvas.drawRRect(
          RRect.fromRectAndRadius(backrest, Radius.circular(h * .085)),
          pad,
        );
        canvas.drawLine(
          backrest.centerLeft + Offset(w * .15, 0),
          backrest.centerRight - Offset(w * .15, 0),
          seam,
        );
      }
      _planMarks(canvas, cam, s, look, cushion, sz, topAlpha, plan);
    }

    if (look == Seat3dLook.driver) {
      _wheel(canvas, cam, s, e);
    }
    if (look == Seat3dLook.selected && e > 0.02) {
      final hull = <Offset>[];
      for (final b in [cushion, back]) {
        for (final x in [b.x0, b.x1]) {
          for (final y in [b.y0, b.y1]) {
            for (final z in [b.z0, b.z1]) {
              hull.add(cam.project(x, y, z));
            }
          }
        }
      }
      canvas.drawPath(
        Path()..addPolygon(convexHull(hull), true),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.6
          ..strokeJoin = StrokeJoin.round
          ..color = Colors.white.withValues(alpha: 0.9 * _smooth(0, 0.5, e)),
      );
    }
  }

  /// Number, price and state marks drawn flat on the plan.
  void _planMarks(
    Canvas canvas,
    SeatStageCamera cam,
    Seat3dSeat s,
    Seat3dLook look,
    Seat3dBox cushion,
    ({double x, double y}) sz,
    double alpha,
    SeatStagePlan plan,
  ) {
    final c = cam.project(
      cushion.cx + sz.x * 0.08,
      cushion.cy,
      cushion.z1 + 0.002,
    );
    final ink = palette.label.withValues(alpha: alpha);
    final white = Colors.white.withValues(alpha: alpha);
    switch (look) {
      case Seat3dLook.available:
      case Seat3dLook.vip:
        final id = s.slot.seatLabel ?? s.id ?? '';
        final price = compactPrice(priceFor(s.id!));
        final t1 = _text(id, 14, ink, weight: FontWeight.w800);
        final t2 = _text(
          price,
          11,
          palette.label.withValues(alpha: 0.7 * alpha),
          weight: FontWeight.w600,
        );
        // Keep the seat number readable on densely packed coach plans.
        final height = sz.x * plan.ppmTop;
        final width = sz.y * plan.ppmTop * plan.across;
        if (height < 42 || t2.width > width - 5 || price == '\u2014') {
          t1.paint(canvas, c - Offset(t1.width / 2, t1.height / 2));
          break;
        }
        final h = t1.height + t2.height - 2;
        t1.paint(canvas, c + Offset(-t1.width / 2, -h / 2));
        t2.paint(canvas, c + Offset(-t2.width / 2, -h / 2 + t1.height - 2));
      case Seat3dLook.selected:
        final id = s.slot.seatLabel ?? s.id ?? '';
        final tick = Path()
          ..moveTo(c.dx - 7, c.dy - 7)
          ..lineTo(c.dx - 2, c.dy - 2)
          ..lineTo(c.dx + 7, c.dy - 12);
        // A check above the number.
        canvas.drawPath(
          tick.shift(const Offset(0, 1)),
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2.6
            ..strokeCap = StrokeCap.round
            ..strokeJoin = StrokeJoin.round
            ..color = palette.onAccent.withValues(alpha: alpha),
        );
        final t = _text(
          id,
          13,
          palette.onAccent.withValues(alpha: alpha),
          weight: FontWeight.w800,
        );
        t.paint(canvas, c + Offset(-t.width / 2, 0));
      case Seat3dLook.taken:
      case Seat3dLook.blocked:
        final p = Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.2
          ..strokeCap = StrokeCap.round
          ..color = white.withValues(alpha: 0.85 * alpha);
        if (look == Seat3dLook.taken) {
          canvas.drawLine(c + const Offset(-6, -6), c + const Offset(6, 6), p);
          canvas.drawLine(c + const Offset(6, -6), c + const Offset(-6, 6), p);
        } else {
          canvas.drawLine(c + const Offset(-7, 0), c + const Offset(7, 0), p);
        }
      case Seat3dLook.held:
        // A small clock: the seat is held for someone paying right now.
        final p = Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.8
          ..strokeCap = StrokeCap.round
          ..color = _shade(palette.held, 0.55).withValues(alpha: alpha);
        canvas.drawCircle(c, 8, p);
        canvas.drawLine(c, c + const Offset(0, -5), p);
        canvas.drawLine(c, c + const Offset(4, 2), p);
      case Seat3dLook.driver:
        _text(
          'Driver',
          11,
          white,
          weight: FontWeight.w700,
        ).let((t) => t.paint(canvas, c + Offset(-t.width / 2, -t.height / 2)));
      case Seat3dLook.crew:
        _text(
          'Mate',
          11,
          white,
          weight: FontWeight.w700,
        ).let((t) => t.paint(canvas, c + Offset(-t.width / 2, -t.height / 2)));
    }
  }

  void _box(
    Canvas canvas,
    SeatStageCamera cam,
    Seat3dBox b,
    Color base, {
    required double rx,
    required double ry,
    required bool sides,
  }) {
    Offset p(double x, double y, double z) => cam.project(x, y, z);
    final paint = Paint()..style = PaintingStyle.fill;
    if (sides) {
      final faces = <(double, double, double, List<Offset>, double)>[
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
      for (final f in faces) {
        if (!cam.faceVisible(f.$1, f.$2, f.$3)) continue;
        paint.color = _shade(base, f.$5);
        canvas.drawPath(Path()..addPolygon(f.$4, true), paint);
      }
    }
    if (cam.faceVisible(0, 0, 1)) {
      paint.color = base;
      final top = [
        for (final o in _roundRect(b.x0, b.x1, b.y0, b.y1, rx, ry))
          cam.project(o.dx, o.dy, b.z1),
      ];
      canvas.drawPath(Path()..addPolygon(top, true), paint);
    }
  }

  void _floorRing(
    Canvas canvas,
    SeatStageCamera cam,
    SeatStagePlan plan,
    Seat3dSeat s,
    double e,
  ) {
    final a = _smooth(0.4, 1.0, e);
    if (a < 0.02) return;
    const grow = 0.14;
    final z = body.floorZ + 0.015;
    final ring = [
      for (final o in _roundRect(
        s.x - s.sizeX / 2 - grow,
        s.x + s.sizeX / 2 + grow,
        s.y - s.sizeY / 2 - grow,
        s.y + s.sizeY / 2 + grow,
        0.16,
        0.16,
      ))
        cam.project(o.dx, o.dy, z),
    ];
    final path = Path()..addPolygon(ring, true);
    canvas.drawPath(
      path,
      Paint()..color = palette.accent.withValues(alpha: 0.2 * a),
    );
    canvas.drawPath(
      path,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.2
        ..strokeJoin = StrokeJoin.round
        ..color = palette.accent.withValues(alpha: 0.9 * a),
    );
  }

  /// The "your seat" pin that floats over the chosen seat in 3D.
  void _pin(Canvas canvas, SeatStageCamera cam, Seat3dSeat s, double e) {
    final a = _smooth(0.78, 1.0, e);
    if (a < 0.02) return;
    final label = selected.length == 1
        ? 'Seat ${s.slot.seatLabel ?? s.id}'
        : '${s.slot.seatLabel ?? s.id}';
    final tp = _text(
      label,
      12,
      palette.onAccent.withValues(alpha: a),
      weight: FontWeight.w800,
    );
    final anchor = cam.project(
      s.x,
      s.y,
      body.floorZ + seat3dClearance + seat3dCushionHeight + seat3dBackHeight,
    );
    final lift = 10 + 6 * (1 - a);
    final rect = Rect.fromCenter(
      center: anchor + Offset(0, -lift - 15),
      width: tp.width + 22,
      height: 26,
    );
    final pill = RRect.fromRectAndRadius(rect, const Radius.circular(13));
    final tail = Path()
      ..moveTo(anchor.dx - 6, rect.bottom - 0.5)
      ..lineTo(anchor.dx, anchor.dy - lift + 4)
      ..lineTo(anchor.dx + 6, rect.bottom - 0.5)
      ..close();
    final fill = Paint()..color = palette.accent.withValues(alpha: a);
    canvas.drawShadow(
      Path()..addRRect(pill),
      Colors.black.withValues(alpha: 0.6 * a),
      3,
      false,
    );
    canvas.drawRRect(pill, fill);
    canvas.drawPath(tail, fill);
    tp.paint(canvas, rect.center - Offset(tp.width / 2, tp.height / 2));
  }

  void _wheel(Canvas canvas, SeatStageCamera cam, Seat3dSeat s, double e) {
    final a = _smooth(0.3, 0.8, e);
    final top = 1 - _smooth(0.0, 0.5, e);
    // On the plan: a steering wheel ring in front of the seat.
    if (top > 0.02) {
      final c = cam.project(s.x + s.sizeX / 2 + 0.34, s.y, body.floorZ + 0.5);
      canvas.drawCircle(
        c,
        10,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 3
          ..color = palette.driver.withValues(alpha: top),
      );
      canvas.drawLine(
        c.translate(-10, 0),
        c.translate(10, 0),
        Paint()
          ..strokeWidth = 2
          ..color = palette.driver.withValues(alpha: top),
      );
    }
    if (a < 0.02) return;
    final x = s.x + s.sizeX / 2 + 0.16;
    final z = body.floorZ + 0.42;
    final pts = <Offset>[
      for (var i = 0; i < 20; i++)
        cam.project(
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
        ..color = const Color(0xFF111418).withValues(alpha: a),
    );
  }

  TextPainter _text(
    String text,
    double size,
    Color color, {
    FontWeight weight = FontWeight.w600,
    double spacing = 0,
  }) {
    final key =
        '$text|${color.toARGB32()}|${size.toStringAsFixed(1)}|${weight.value}|$spacing';
    return _labels.putIfAbsent(key, () {
      if (_labels.length > 300) _labels.clear();
      return TextPainter(
        text: TextSpan(
          text: text,
          style: TextStyle(
            fontFamily: 'Inter',
            color: color,
            fontSize: size,
            fontWeight: weight,
            letterSpacing: spacing,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
    });
  }

  @override
  bool shouldRepaint(SeatStagePainter old) =>
      old.planHeight != planHeight ||
      old.planOffset != planOffset ||
      old.yawDeg != yawDeg ||
      old.frame != frame ||
      old.selected != selected ||
      old.layout != layout ||
      old.palette != palette ||
      old.body != body ||
      old.morph != morph;
}

extension _Let<T> on T {
  R let<R>(R Function(T) f) => f(this);
}
