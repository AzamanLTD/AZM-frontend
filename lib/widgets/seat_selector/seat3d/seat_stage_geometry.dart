// =============================================================================
// AZAMAN — SEAT STAGE GEOMETRY  (pure, no Flutter widgets)
//
// One vehicle, two ways of looking at it, and the move between them.
//
//   top view  the plan of the vehicle seen from straight above, nose up. It is
//             a schematic, like an airline seat map: the body is drawn wider
//             than it is so every seat is a comfortable target, and the seats
//             are drawn as large as their cells.
//   3D view   the real camera of the rendered turntable (elevation, yaw and
//             scale of the frames), with the body at its true proportions.
//
// Both are the same car-frame points (+x forward, +y left, +z up) put through
// one camera, so the move between them is one number: the camera's elevation,
// yaw, scale and the extra width of the schematic are all blended by it, and
// the seats, wheels and outline simply follow. Nothing is redrawn as a
// different picture.
// =============================================================================

import 'dart:math' as math;
import 'dart:ui';

import 'seat3d_catalogue.dart';
import 'seat3d_geometry.dart';

/// The 3D view is drawn this much larger than the render's own fit, because
/// the frames carry empty margin and the vehicle should fill the stage.
const double seatStage3dZoom = 1.28;

/// The yaw (degrees) that puts the nose at the top of the screen.
const double seatStageTopYawDeg = 90;

/// A camera over the car frame.
class SeatStageCamera {
  SeatStageCamera({
    required this.size,
    required this.elevationDeg,
    required this.yawDeg,
    required this.pxPerMetre,
    this.across = 1,
    this.centreHeight = 0,
    this.shiftY = 0,
  }) {
    final el = elevationDeg * math.pi / 180;
    _sinEl = math.sin(el);
    _cosEl = math.cos(el);
    final yaw = yawDeg * math.pi / 180;
    _c = math.cos(yaw);
    _s = math.sin(yaw);
  }

  final Size size;
  final double elevationDeg;
  final double yawDeg;
  final double pxPerMetre;

  /// How much wider than true the vehicle is drawn (the schematic's stretch).
  final double across;
  final double centreHeight;

  /// A vertical nudge of the whole picture, pixels.
  final double shiftY;

  late final double _sinEl, _cosEl, _c, _s;

  Offset get centre => Offset(size.width / 2, size.height / 2);

  Offset project(double x, double y, double z) {
    final ys = y * across;
    final xw = x * _c - ys * _s;
    final yw = x * _s + ys * _c;
    final up = yw * _sinEl + (z - centreHeight) * _cosEl;
    return Offset(
      size.width / 2 + xw * pxPerMetre,
      size.height / 2 - up * pxPerMetre + shiftY,
    );
  }

  /// Bigger is farther from the camera.
  double depth(double x, double y, double z) {
    final yw = x * _s + y * across * _c;
    return yw * _cosEl - (z - centreHeight) * _sinEl;
  }

  /// Whether a face with the car-frame normal faces the camera.
  bool faceVisible(double nx, double ny, double nz) {
    final wy = nx * _s + ny * _c;
    return wy * -_cosEl + nz * _sinEl > 1e-6;
  }
}

/// How one vehicle is laid out on a stage of a given size, in both views.
class SeatStagePlan {
  factory SeatStagePlan({
    required Seat3dBody body,
    required List<Seat3dSeat> seats,
    required Size size,
    double minPitchPx = 48,
    double? planHeight,
    double planOffset = 0,
  }) {
    // A narrow phone gives its side margin to the seats of a wide coach.
    final padH = size.width < 344 ? 8.0 : 16.0;
    const padTop = 30.0;
    const padBottom = 14.0;
    final len = body.outerLength;
    final wid = body.outerWidth;
    // Only the flat deck extends beyond the viewport. During the tilt its
    // scrolled centre converges to the centre of the visible 3D stage.
    final height = planHeight ?? size.height;
    final availH = math.max(height - padTop - padBottom, 40.0);
    final availW = math.max(size.width - 2 * padH, 40.0);
    final ppmTop = math.min(availH / len, availW / wid);

    final pitchX = _pitch(
      seats.map((s) => s.x),
      fallback: (body.cabinXMax - body.cabinXMin) / 4,
    );
    final pitchY = _pitch(
      seats.map((s) => s.y),
      fallback: (body.cabinYMax - body.cabinYMin) / 3,
    );
    final maxAcross = availW / (wid * ppmTop);
    final wantAcross = minPitchPx / (pitchY * ppmTop);
    final across = math.max(1.0, math.min(wantAcross, maxAcross));

    final fit = math.min(
      size.width / body.frameWidth,
      size.height / body.frameHeight,
    );
    var ppm3d = body.frameWidth / body.worldAcrossWidth * fit * seatStage3dZoom;
    // Bound the full turn once, so a tall roof cannot clip or cause the
    // camera to zoom in and out as the passenger rotates the vehicle.
    if (body.shell.isNotEmpty) {
      final el = body.elevationDeg * math.pi / 180;
      final sinEl = math.sin(el), cosEl = math.cos(el);
      for (final face in body.shell) {
        for (final (x, y, z) in face.vertices) {
          final radius = math.sqrt(x * x + y * y);
          final up = radius * sinEl + (z - body.centreHeight).abs() * cosEl;
          ppm3d = math.min(
            ppm3d,
            math.min(
              availW / (2 * radius),
              math.max(40.0, size.height - 20) / (2 * up),
            ),
          );
        }
      }
    }
    return SeatStagePlan._(
      body: body,
      size: size,
      ppmTop: ppmTop,
      across: across,
      ppm3d: ppm3d,
      pitchXPx: pitchX * ppmTop,
      pitchYPx: pitchY * ppmTop * across,
      // The nose sits near the top: shift the plan down by half the spare
      // top padding difference so the FRONT label has room.
      topShift: (padTop - padBottom + height - size.height) / 2 - planOffset,
    );
  }

  SeatStagePlan._({
    required this.body,
    required this.size,
    required this.ppmTop,
    required this.across,
    required this.ppm3d,
    required this.pitchXPx,
    required this.pitchYPx,
    required this.topShift,
  });

  final Seat3dBody body;
  final Size size;
  final double ppmTop;
  final double across;
  final double ppm3d;
  final double pitchXPx;
  final double pitchYPx;
  final double topShift;

  static double deckHeight(
    Seat3dBody body,
    List<Seat3dSeat> seats,
    Size viewport,
  ) {
    final rows = seats.where((s) => s.isBookable).map((s) => s.x);
    final pitch = _pitch(rows, fallback: body.outerLength / 4);
    // Reserve enough space to show the cushion, fare and armrests.
    return math.max(
      viewport.height,
      (body.outerLength * 60 / pitch).ceilToDouble() + 44,
    );
  }

  static double _pitch(Iterable<double> values, {required double fallback}) {
    final v = values.map((e) => (e * 1000).round() / 1000).toSet().toList()
      ..sort();
    var best = double.infinity;
    for (var i = 1; i < v.length; i++) {
      final d = v[i] - v[i - 1];
      if (d > 0.05 && d < best) best = d;
    }
    return best.isFinite ? best : fallback;
  }

  /// The camera for a point of the move: [e] is 0 at the top view and 1 in 3D;
  /// [yaw3] is where the 3D view is turned to.
  SeatStageCamera cameraAt(double e, double yaw3) {
    final el = lerpDouble(90, body.elevationDeg, e)!;
    final yaw = lerpDouble(seatStageTopYawDeg, yaw3, e)!;
    return SeatStageCamera(
      size: size,
      elevationDeg: el,
      yawDeg: yaw,
      pxPerMetre: lerpDouble(ppmTop, ppm3d, e)!,
      across: lerpDouble(across, 1, e)!,
      centreHeight: lerpDouble(0, body.centreHeight, e)!,
      shiftY: lerpDouble(topShift, 0, e)!,
    );
  }

  /// Seat footprint along and across the vehicle (metres) at [e].
  ({double x, double y}) seatSize(Seat3dSeat s, double e) {
    final topX = math.max(
      (pitchXPx - 8).clamp(30.0, 64.0) / ppmTop,
      s.sizeX * 0.5,
    );
    final topY = math.max(
      (pitchYPx - 6).clamp(30.0, 58.0) / (ppmTop * across),
      s.sizeY * 0.5,
    );
    return (x: lerpDouble(topX, s.sizeX, e)!, y: lerpDouble(topY, s.sizeY, e)!);
  }

  /// The backrest's thickness (metres) at [e].
  double backThickness(double e) =>
      lerpDouble(9 / ppmTop, seat3dBackThickness, e)!;

  /// The tap area of a seat in the top view: its cell, never under 48 dp.
  Rect cellFor(Seat3dSeat s) {
    final c = cameraAt(0, 0).project(s.x, s.y, 0);
    final w = math.max(pitchYPx, 48.0);
    final h = math.max(pitchXPx, 48.0);
    return Rect.fromCenter(center: c, width: w, height: h);
  }
}

/// The outline of the vehicle seen from above, in the car frame, clockwise
/// from the front left. The nose and the tail narrow by the body's data.
List<Offset> bodyOutline(Seat3dBody b) {
  final hx = b.outerLength / 2;
  final hy = b.outerWidth / 2;
  final nose = math.min(b.noseLen, hx);
  final tail = math.min(b.tailLen, hx);
  return [
    Offset(hx, hy * b.noseNarrow),
    Offset(hx - nose, hy),
    Offset(-hx + tail, hy),
    Offset(-hx, hy * b.tailNarrow),
    Offset(-hx, -hy * b.tailNarrow),
    Offset(-hx + tail, -hy),
    Offset(hx - nose, -hy),
    Offset(hx, -hy * b.noseNarrow),
  ];
}

/// Where the front axle and the rear axle sit (x, metres).
({double front, double rear}) axleXs(Seat3dBody b) =>
    (front: b.outerLength * 0.31, rear: -b.outerLength * 0.29);

/// The seat price as a short label for a small seat ("120", "120.50", "—").
String compactPrice(String label) {
  final m = RegExp(r'(\d[\d,]*)(\.\d+)?').firstMatch(label);
  if (m == null) return '—';
  final whole = m.group(1)!;
  final frac = m.group(2);
  if (frac == null || RegExp(r'^\.0+$').hasMatch(frac)) return whole;
  return '$whole$frac';
}
