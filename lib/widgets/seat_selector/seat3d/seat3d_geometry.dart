// =============================================================================
// AZAMAN — SEAT 3D GEOMETRY  (pure, no Flutter widgets)
//
// Puts the seats of a [VehicleLayout] into the cabin of a rendered body and
// projects them onto a frame of its turntable. The camera that rendered the
// frames is orthographic, so a point of the car lands on a frame exactly:
//
//   car frame: +x forward, +y left, +z up, origin on the ground under the body
//   yaw:       counter-clockwise seen from above; frame 0 faces screen right
//   screen:    right = world X;  up = world Y * sin(el) + (z - centre) * cos(el)
//
// The seat layout is the trip's own seat data (rows, columns, walkway, cab), so
// whatever the operator drew is what shows; booked seats keep their place.
// =============================================================================

import 'dart:math' as math;
import 'dart:ui';

import 'package:azaman/widgets/seat_selector/seat_layout_models.dart';
import 'seat3d_catalogue.dart';

/// One seat placed in the cabin (car frame, metres).
class Seat3dSeat {
  const Seat3dSeat({
    required this.slot,
    required this.x,
    required this.y,
    required this.sizeX,
    required this.sizeY,
  });

  final GridSlot slot;

  /// Centre of the seat footprint.
  final double x;
  final double y;

  /// Footprint along (x) and across (y) the vehicle.
  final double sizeX;
  final double sizeY;

  String? get id => slot.seatId;
  bool get isBookable => slot.isSeat;
  bool get isDriver => slot.type == SlotType.driver;
  bool get isCrew => slot.type == SlotType.crew;
}

/// Places every seat, the driver and the mate of the first deck. Seats keep
/// the grid's order; empty and walkway cells keep their width.
List<Seat3dSeat> placeSeats(VehicleLayout layout, Seat3dBody body) {
  if (layout.decks.isEmpty) return const [];
  final grid = layout.decks.first.grid;
  final rows = grid.length;
  final cols = layout.decks.first.colCount;
  if (rows == 0 || cols == 0) return const [];

  // The adapter puts the driver (and the mate) in a row of their own ahead of
  // the seat rows. In a car or a people carrier the front passenger sits
  // beside the driver, not a row behind: when row 1 has no seat in the cab
  // row's columns, the cab shares row 1's place.
  var sharedCab = false;
  if (rows > 1) {
    final cab = grid.first;
    final crewCols = {
      for (final s in cab)
        if (s.isCrew) s.col,
    };
    sharedCab =
        crewCols.isNotEmpty &&
        grid[1].every((s) => !crewCols.contains(s.col) || !s.isSeat);
  }
  final slots = sharedCab ? rows - 1 : rows;
  int place(int r) => sharedCab && r > 0 ? r - 1 : r;

  final xFront = body.cabinXMax - body.frontPad;
  final xRear = body.cabinXMin + body.rearPad;
  final yLeft = body.cabinYMax - body.sidePad;
  final yRight = body.cabinYMin + body.sidePad;
  final dx = (xFront - xRear) / slots;
  final dy = (yLeft - yRight) / cols;
  final sx = math.min(dx * 0.84, 0.66);
  final sy = math.min(dy * 0.84, 0.6);

  final out = <Seat3dSeat>[];
  for (var r = 0; r < rows; r++) {
    for (final slot in grid[r]) {
      final seatLike = slot.isSeat || slot.isCrew;
      if (!seatLike) continue;
      out.add(
        Seat3dSeat(
          slot: slot,
          x: xFront - (place(r) + 0.5) * dx,
          y: yLeft - (slot.col + 0.5) * dy,
          sizeX: sx,
          sizeY: sy,
        ),
      );
    }
  }
  return out;
}

/// A box in the car frame.
class Seat3dBox {
  const Seat3dBox(this.x0, this.x1, this.y0, this.y1, this.z0, this.z1);
  final double x0, x1, y0, y1, z0, z1;

  double get cx => (x0 + x1) / 2;
  double get cy => (y0 + y1) / 2;
  double get cz => (z0 + z1) / 2;
}

/// The cushion and the backrest of a seat (the backrest is at the rear edge).
const double seat3dCushionHeight = 0.16;
const double seat3dBackHeight = 0.44;
const double seat3dBackThickness = 0.11;
const double seat3dClearance = 0.04;

({Seat3dBox cushion, Seat3dBox back}) seatBoxes(Seat3dSeat s, Seat3dBody body) {
  final z0 = body.floorZ + seat3dClearance;
  final cushion = Seat3dBox(
    s.x - s.sizeX / 2,
    s.x + s.sizeX / 2,
    s.y - s.sizeY / 2,
    s.y + s.sizeY / 2,
    z0,
    z0 + seat3dCushionHeight,
  );
  final back = Seat3dBox(
    s.x - s.sizeX / 2,
    s.x - s.sizeX / 2 + seat3dBackThickness,
    s.y - s.sizeY / 2,
    s.y + s.sizeY / 2,
    z0 + seat3dCushionHeight,
    z0 + seat3dCushionHeight + seat3dBackHeight,
  );
  return (cushion: cushion, back: back);
}

/// Projects car-frame points onto a frame, scaled into a widget box.
class Seat3dProjector {
  Seat3dProjector({
    required this.body,
    required this.yawDeg,
    required this.size,
  }) {
    final el = body.elevationDeg * math.pi / 180;
    _sinEl = math.sin(el);
    _cosEl = math.cos(el);
    final yaw = yawDeg * math.pi / 180;
    _c = math.cos(yaw);
    _s = math.sin(yaw);
    // The frame is fitted inside the box, centred (BoxFit.contain).
    final fit = math.min(
      size.width / body.frameWidth,
      size.height / body.frameHeight,
    );
    scale = fit;
    _origin = Offset(
      (size.width - body.frameWidth * fit) / 2,
      (size.height - body.frameHeight * fit) / 2,
    );
    _pxPerMetre = body.frameWidth / body.worldAcrossWidth * fit;
  }

  final Seat3dBody body;
  final double yawDeg;
  final Size size;

  /// Frame pixels to widget pixels.
  late final double scale;
  late final double _sinEl, _cosEl, _c, _s, _pxPerMetre;
  late final Offset _origin;

  /// The frame's rectangle inside the box.
  Rect get frameRect => Rect.fromLTWH(
    _origin.dx,
    _origin.dy,
    body.frameWidth * scale,
    body.frameHeight * scale,
  );

  Offset project(double x, double y, double z) {
    final xw = x * _c - y * _s;
    final yw = x * _s + y * _c;
    final up = yw * _sinEl + (z - body.centreHeight) * _cosEl;
    return Offset(
      _origin.dx + body.frameWidth * scale / 2 + xw * _pxPerMetre,
      _origin.dy + body.frameHeight * scale / 2 - up * _pxPerMetre,
    );
  }

  /// Distance from the camera along its view direction: bigger is farther.
  double depth(double x, double y, double z) {
    final yw = x * _s + y * _c;
    return yw * _cosEl - (z - body.centreHeight) * _sinEl;
  }

  /// Whether a face with the car-frame normal ([nx], [ny], [nz]) faces the
  /// camera.
  bool faceVisible(double nx, double ny, double nz) {
    final wx = nx * _c - ny * _s;
    final wy = nx * _s + ny * _c;
    // Direction from the scene to the camera: (0, -cos el, sin el).
    return wx * 0 + wy * -_cosEl + nz * _sinEl > 1e-9;
  }
}

/// The yaw (degrees) a body opens at: a three-quarter view from the front
/// right, so the passenger side and the front seats read at once.
const double seat3dOpeningYawDeg = 320;

/// Which seat a tap at [p] means, or null.
///
/// A seat is hit when the point is inside its projected silhouette (the
/// nearest to the camera wins). Seats are small on a phone, so a tap that
/// misses every silhouette picks the nearest seat centre within [slop] logical
/// pixels. Driver and mate are never returned.
String? hitTestSeat({
  required Offset p,
  required List<Seat3dSeat> seats,
  required Seat3dProjector projector,
  double slop = 24,
}) {
  String? best;
  var bestDepth = double.infinity;
  for (final s in seats) {
    if (!s.isBookable) continue;
    final hull = seatHull(s, projector);
    if (hull.contains(p)) {
      final d = projector.depth(s.x, s.y, projector.body.floorZ + 0.3);
      if (d < bestDepth) {
        bestDepth = d;
        best = s.id;
      }
    }
  }
  if (best != null) return best;
  var nearest = slop;
  for (final s in seats) {
    if (!s.isBookable) continue;
    final c = projector.project(s.x, s.y, projector.body.floorZ + 0.3);
    final d = (c - p).distance;
    if (d < nearest) {
      nearest = d;
      best = s.id;
    }
  }
  return best;
}

/// The convex outline of a seat (cushion and backrest corners) on screen.
Path seatHull(Seat3dSeat s, Seat3dProjector projector) {
  final b = seatBoxes(s, projector.body);
  final pts = <Offset>[];
  for (final box in [b.cushion, b.back]) {
    for (final x in [box.x0, box.x1]) {
      for (final y in [box.y0, box.y1]) {
        for (final z in [box.z0, box.z1]) {
          pts.add(projector.project(x, y, z));
        }
      }
    }
  }
  final hull = convexHull(pts);
  return Path()..addPolygon(hull, true);
}

/// Andrew's monotone chain.
List<Offset> convexHull(List<Offset> input) {
  final pts = [
    ...input,
  ]..sort((a, b) => a.dx != b.dx ? a.dx.compareTo(b.dx) : a.dy.compareTo(b.dy));
  if (pts.length < 3) return pts;
  double cross(Offset o, Offset a, Offset b) =>
      (a.dx - o.dx) * (b.dy - o.dy) - (a.dy - o.dy) * (b.dx - o.dx);
  final lower = <Offset>[];
  for (final p in pts) {
    while (lower.length >= 2 &&
        cross(lower[lower.length - 2], lower.last, p) <= 0) {
      lower.removeLast();
    }
    lower.add(p);
  }
  final upper = <Offset>[];
  for (final p in pts.reversed) {
    while (upper.length >= 2 &&
        cross(upper[upper.length - 2], upper.last, p) <= 0) {
      upper.removeLast();
    }
    upper.add(p);
  }
  lower.removeLast();
  upper.removeLast();
  return [...lower, ...upper];
}

/// Frame index (0..frames-1) for a yaw, honouring a stride (Lite shows every
/// second frame).
int frameForYaw(double yawDeg, Seat3dBody body, {int stride = 1}) {
  final step = body.degreesPerFrame * stride;
  final i = (yawDeg / step).round() * stride;
  return ((i % body.frames) + body.frames) % body.frames;
}
