// =============================================================================
// AZAMAN — BREAKABLE GLASS GEOMETRY (pure, seeded)
//
// The cracks and the shards of the breakable glass, as plain data. Nothing here
// touches the screen, so the same seed always gives the same glass and the
// tests can pin it down.
//
//   * cracks radiate from the exact touch point as random-walk polylines, with
//     branches on the longer ones. Stage 1 is a few hairlines; stage 2 keeps
//     them and adds longer, branching ones;
//   * shards are the triangles of a jittered grid. Each carries the delay, fall,
//     sideways drift and spin that send it away from the touch point.
// =============================================================================

import 'dart:math' as math;
import 'dart:ui';

/// One crack: a polyline with a stroke width, drawn in [stage] (1 or 2).
class GlassCrack {
  const GlassCrack({
    required this.points,
    required this.width,
    required this.stage,
    required this.delay,
  });

  final List<Offset> points;
  final double width;

  /// The tap that reveals this crack (1 or 2).
  final int stage;

  /// 0..1 of the draw-on, so branches start after their parent has passed.
  final double delay;

  Path toPath() {
    final p = Path()..moveTo(points.first.dx, points.first.dy);
    for (final o in points.skip(1)) {
      p.lineTo(o.dx, o.dy);
    }
    return p;
  }
}

/// All cracks for [stage] (1 or 2) from [origin]. Stage 2 includes the stage 1
/// cracks unchanged (same seed, same first draws).
List<GlassCrack> buildCracks({
  required Offset origin,
  required int stage,
  int seed = 7,
}) {
  assert(stage == 1 || stage == 2);
  final rnd = math.Random(seed);
  final out = <GlassCrack>[];

  double r(double a, double b) => a + rnd.nextDouble() * (b - a);

  void walk(
    Offset from,
    double angle,
    double length,
    double width,
    int depth,
    int forStage,
    double delay,
  ) {
    final steps = math.max(3, (length / 18).round());
    final pts = <Offset>[from];
    var p = from;
    var a = angle;
    for (var i = 0; i < steps; i++) {
      a += r(-0.35, 0.35);
      p = p + Offset(math.cos(a), math.sin(a)) * (length / steps);
      pts.add(p);
      if (depth > 0 && i > 0 && rnd.nextDouble() < 0.4) {
        final side = rnd.nextBool() ? 1.0 : -1.0;
        walk(
          p,
          a + r(0.4, 1.1) * side,
          length * r(0.35, 0.6),
          width * 0.7,
          depth - 1,
          forStage,
          math.min(0.8, delay + (i / steps) * 0.7),
        );
      }
    }
    out.add(
      GlassCrack(points: pts, width: width, stage: forStage, delay: delay),
    );
  }

  for (var i = 0; i < 5; i++) {
    walk(origin, i / 5 * math.pi * 2 + r(-0.3, 0.3), r(60, 110), 1.3, 0, 1, 0);
  }
  if (stage >= 2) {
    for (var i = 0; i < 4; i++) {
      walk(
        origin,
        i / 4 * math.pi * 2 + r(-0.4, 0.4),
        r(110, 200),
        1.6,
        1,
        2,
        0,
      );
    }
  }
  return out;
}

/// One falling piece of glass.
class GlassShard {
  const GlassShard({
    required this.a,
    required this.b,
    required this.c,
    required this.delay,
    required this.fall,
    required this.drift,
    required this.spin,
  });

  final Offset a;
  final Offset b;
  final Offset c;

  Offset get centroid =>
      Offset((a.dx + b.dx + c.dx) / 3, (a.dy + b.dy + c.dy) / 3);

  /// 0..1 of the whole fall: pieces near the touch point go first.
  final double delay;

  /// How far it falls, in logical pixels.
  final double fall;

  /// Sideways drift, away from the touch point.
  final double drift;

  /// Radians of spin by the end of the fall (0 in Lite).
  final double spin;

  Path toPath() => Path()
    ..moveTo(a.dx, a.dy)
    ..lineTo(b.dx, b.dy)
    ..lineTo(c.dx, c.dy)
    ..close();
}

/// Triangles of a jittered grid over [size], [columns] across. Pieces fall
/// away from [origin]. [spin] false (Lite) gives no rotation.
List<GlassShard> buildShards({
  required Size size,
  required Offset origin,
  required int columns,
  bool spin = true,
  int seed = 11,
}) {
  final rnd = math.Random(seed);
  final cols = math.max(2, columns);
  final rows = math.max(2, (cols * size.height / size.width).round());
  final cw = size.width / cols;
  final ch = size.height / rows;

  final pts = List.generate(rows + 1, (r) {
    return List.generate(cols + 1, (c) {
      final edge = r == 0 || c == 0 || r == rows || c == cols;
      final jx = edge ? 0.0 : (rnd.nextDouble() - 0.5) * 0.7 * cw;
      final jy = edge ? 0.0 : (rnd.nextDouble() - 0.5) * 0.7 * ch;
      // Edge points slide only along their edge, so the outline stays square.
      return Offset(
        (c == 0 || c == cols) ? c * cw : c * cw + jx,
        (r == 0 || r == rows) ? r * ch : r * ch + jy,
      );
    });
  });

  final far = math.sqrt(size.width * size.width + size.height * size.height);
  final out = <GlassShard>[];
  void add(Offset a, Offset b, Offset c) {
    final cx = (a.dx + b.dx + c.dx) / 3;
    final cy = (a.dy + b.dy + c.dy) / 3;
    final dist = (Offset(cx, cy) - origin).distance;
    final away = cx - origin.dx;
    out.add(
      GlassShard(
        a: a,
        b: b,
        c: c,
        delay: (dist / far) * 0.45,
        fall: size.height * (0.45 + rnd.nextDouble() * 0.5),
        drift: away * 0.12,
        spin: spin ? (rnd.nextDouble() - 0.5) * 1.4 : 0,
      ),
    );
  }

  for (var r = 0; r < rows; r++) {
    for (var c = 0; c < cols; c++) {
      final p00 = pts[r][c];
      final p10 = pts[r][c + 1];
      final p01 = pts[r + 1][c];
      final p11 = pts[r + 1][c + 1];
      add(p00, p10, p11);
      add(p00, p11, p01);
    }
  }
  return out;
}
