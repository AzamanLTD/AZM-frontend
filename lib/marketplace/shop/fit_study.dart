import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'fit_mesh.dart';

/// Depth raster for the second fitting study. The tape and drafting lines
/// shade only the nearest visible surface, even when an arm crosses the waist.
void drawFitStudy(
  Canvas canvas,
  Size size,
  FitMesh mesh,
  Offset Function(Vertex3) project,
  double Function(Vertex3) depth,
  double scale,
  String point,
  ColorScheme colors,
  double density,
) {
  final w = (size.width * density).ceil(), h = (size.height * density).ceil();
  if (w < 2 || h < 2) return;
  final z = Float32List(w * h)..fillRange(0, w * h, -1000);
  final tone = Uint8List(w * h);
  final (target, ring) = switch (point) {
    'Bust or chest' => ('Trunk', 10),
    'Waist' => ('Trunk', 18),
    'Hips' => ('Trunk', 26),
    'Upper arm' => ('Left arm', 10),
    'Thigh' => ('Left leg', 6),
    _ => ('', -1),
  };
  final zoom = scale * density;
  Float32List? hipLight;
  for (final entry in mesh.entries) {
    final rows = entry.value, n = rows.first.length;
    final tape = point == 'Hips' && entry.key.endsWith('leg')
        ? rows.first.first.$2
        : entry.key == target
        ? rows[ring].first.$2
        : -1000.0;
    final small = n <= 10;
    final limb =
        entry.key.endsWith('foot') ||
        entry.key.endsWith('leg') ||
        entry.key.contains('toe');
    final marks = switch (entry.key) {
      'Head' => [9.5],
      'Trunk' => [64.0],
      'Left leg' || 'Right leg' => [rows[22].first.$2],
      'Left arm' || 'Right arm' => [rows[20].first.$2],
      _ => const <double>[],
    };
    final pts = [
      for (final r in rows)
        for (final v in r) (project(v) * density, depth(v), v.$2),
    ];
    // Estimate the normal from neighbouring rings. Interpolating this
    // light across each face avoids a faceted shoulder when zoomed in.
    final light = Float32List(pts.length);
    for (int i = 0; i < pts.length; i++) {
      final left = pts[i % n == 0 ? i + n - 1 : i - 1],
          right = pts[i % n == n - 1 ? i - n + 1 : i + 1];
      final up = pts[i < n ? i : i - n],
          down = pts[i + n >= pts.length ? i : i + n];
      final a = right.$1 - left.$1, b = down.$1 - up.$1;
      final ad = right.$2 - left.$2, bd = down.$2 - up.$2;
      final det = a.dx * b.dy - a.dy * b.dx;
      final dx = (ad * b.dy - bd * a.dy) * zoom,
          dy = (a.dx * bd - b.dx * ad) * zoom;
      final length = math.sqrt(dx * dx + dy * dy + det * det);
      light[i] = length == 0
          ? .45
          : (.49 - det.sign * (.48 * dx + .54 * dy + .4 * det) / length).clamp(
              0.0,
              1.0,
            );
    }
    // The first leg ring shares the hip outline. Match its lighting too.
    if (entry.key == 'Trunk') {
      hipLight = light.sublist(light.length - n);
    } else if (entry.key.endsWith('leg') && hipLight != null) {
      final sign = entry.key.startsWith('Left') ? 1 : -1;
      for (int col = 0; col <= 16; col++) {
        light[(sign * (col - 3)) % 20] = hipLight[(sign * col) % 32];
      }
    }
    void triangle(int i, int j, int k, int col, int step) {
      final (a, da, ha) = pts[i];
      final (b, db, hb) = pts[j];
      final (c, dc, hc) = pts[k];
      final x = b.dx - a.dx,
          y = b.dy - a.dy,
          u = c.dx - a.dx,
          v = c.dy - a.dy,
          det = x * v - y * u;
      if (det.abs() < .00001) return;
      final left = math.max(0, math.min(a.dx, math.min(b.dx, c.dx)).floor()),
          right = math.min(w - 1, math.max(a.dx, math.max(b.dx, c.dx)).ceil());
      final top = math.max(0, math.min(a.dy, math.min(b.dy, c.dy)).floor()),
          bottom = math.min(h - 1, math.max(a.dy, math.max(b.dy, c.dy)).ceil());
      if (top > bottom || left > right) return;
      for (int yy = top; yy <= bottom; yy++) {
        for (int xx = left; xx <= right; xx++) {
          final p = ((xx - a.dx) * v - (yy - a.dy) * u) / det,
              q = (x * (yy - a.dy) - y * (xx - a.dx)) / det;
          if (p < -.0001 || q < -.0001 || p + q > 1.0001) continue;
          final d = da + p * (db - da) + q * (dc - da), offset = yy * w + xx;
          if (d <= z[offset]) continue;
          z[offset] = d;
          final height = ha + p * (hb - ha) + q * (hc - ha);
          if ((height - tape).abs() < .72) {
            tone[offset] = 31;
            continue;
          }
          final axis = (col + step * p) * 8 / n;
          var ruled =
              !small &&
              !limb &&
              (entry.key != 'Trunk' || height < 31 || axis < .04) &&
              (axis - axis.round()).abs() < .019;
          for (final level in marks) {
            if ((height - level).abs() < .15) ruled = true;
          }
          final shade =
              light[i] + p * (light[j] - light[i]) + q * (light[k] - light[i]);
          final hatch = shade > .28 && (xx + yy * .66) % 6 < .9;
          tone[offset] =
              1 + (shade * 11).round() + (ruled ? 8 : 0) + (hatch ? 4 : 0);
        }
      }
    }

    for (int i = 0; i < pts.length - n; i++) {
      final col = i % n, j = col == n - 1 ? i - n + 1 : i + 1;
      triangle(i, j, i + n, col, 1);
      triangle(j + n, i + n, j, col + 1, -1);
    }
  }
  // Batch adjacent pixels of equal tone into a single horizontal stroke.
  final runs = List.generate(32, (_) => <double>[]);
  for (int y = 0; y < h; y++) {
    int start = 0, prev = 0;
    for (int x = 0; x <= w; x++) {
      final i = y * w + x;
      var value = x < w ? tone[i] : 0;
      if (value != 0 && x > 0 && x < w - 1 && y > 0 && y < h - 1) {
        final edge =
            z[i] -
            math.min(
              math.min(z[i - 1], z[i + 1]),
              math.min(z[i - w], z[i + w]),
            );
        if (edge > 6) value = 30;
      }
      if (value == prev) continue;
      if (prev > 0) {
        runs[prev]
          ..add(start.toDouble())
          ..add(y + .5)
          ..add(x.toDouble())
          ..add(y + .5);
      }
      start = x;
      prev = value;
    }
  }
  final recorder = ui.PictureRecorder();
  final layer = Canvas(recorder);
  final paint = Paint()
    ..isAntiAlias = false
    ..strokeWidth = 1;
  final dark = colors.brightness == Brightness.dark;
  for (int i = 1; i < runs.length; i++) {
    if (runs[i].isEmpty) continue;
    paint.color = i == 31
        ? const Color(0xffdc620e)
        : i == 30
        ? colors.onSurface
        : Color.lerp(
            dark ? const Color(0xffe2dbd3) : const Color(0xfffaf8f3),
            dark ? const Color(0xff18161a) : const Color(0xff322e36),
            (i - 1) / 34,
          )!;
    layer.drawRawPoints(
      ui.PointMode.lines,
      Float32List.fromList(runs[i]),
      paint,
    );
  }
  final picture = recorder.endRecording();
  final image = picture.toImageSync(w, h);
  canvas.drawImageRect(
    image,
    Rect.fromLTWH(0, 0, w.toDouble(), h.toDouble()),
    Offset.zero & size,
    Paint()..filterQuality = FilterQuality.medium,
  );
  image.dispose();
  picture.dispose();
  // Draw the study's seam lines in surface coordinates, hiding strokes behind
  // the near side when the user turns the form.
  void seam(String part, List<(double, double)> knots, double opacity) {
    final rows = mesh[part]!, n = rows.first.length;
    final path = Path();
    var connected = false;
    for (int k = 1; k < knots.length; k++) {
      final a = knots[k - 1], b = knots[k];
      final before = knots[math.max(0, k - 2)],
          after = knots[math.min(knots.length - 1, k + 1)];
      double curve(double p, double q, double r, double s, double t) =>
          q +
          .5 *
              t *
              (r -
                  p +
                  t * (2 * p - 5 * q + 4 * r - s + t * (3 * (q - r) + s - p)));
      for (int j = 0; j <= 20; j++) {
        final t = j / 20,
            row = curve(
              before.$1,
              a.$1,
              b.$1,
              after.$1,
              t,
            ).clamp(0.0, rows.length - 1.0);
        final angle = curve(before.$2, a.$2, b.$2, after.$2, t) * n / 360;
        final i = angle.floor(), r = row.floor();
        Vertex3 mix(Vertex3 a, Vertex3 b, double f) => (
          a.$1 + (b.$1 - a.$1) * f,
          a.$2 + (b.$2 - a.$2) * f,
          a.$3 + (b.$3 - a.$3) * f,
        );
        Vertex3 sample(Ring ring) =>
            mix(ring[i % n], ring[(i + 1) % n], angle - i);
        final v = mix(
          sample(rows[r]),
          sample(rows[math.min(r + 1, rows.length - 1)]),
          row - r,
        );
        final p = project(v),
            x = (p.dx * density).floor(),
            y = (p.dy * density).floor();
        if (x < 0 ||
            x >= w ||
            y < 0 ||
            y >= h ||
            depth(v) < z[y * w + x] - .8 ||
            tone[y * w + x] == 31) {
          connected = false;
          continue;
        }
        if (connected) {
          path.lineTo(p.dx, p.dy);
        } else {
          path.moveTo(p.dx, p.dy);
        }
        connected = true;
      }
    }
    canvas.drawPath(
      path,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = .85
        ..color = const Color(0xff312e38).withValues(alpha: opacity),
    );
  }

  if (mesh.containsKey('Trunk')) {
    for (final s in [-1.0, 1.0]) {
      final side = s > 0 ? 'Left' : 'Right';
      // Back yoke, side seam and seat darts follow the surface during rotation.
      seam('Trunk', [
        (0, 180 * s),
        (2, 154 * s),
        (4, 130 * s),
        (6, 110 * s),
      ], .48);
      seam('Trunk', [
        (5, 141 * s),
        (10, 145 * s),
        (15, 157 * s),
        (18, 158 * s),
        (23, 150 * s),
        (26, 146.25 * s),
      ], .37);
      seam('$side leg', [
        (0, 180 * s),
        (4, 179 * s),
        (7, 171 * s),
        (12, 166 * s),
        (16, 171 * s),
        (22, 180 * s),
      ], .31);
      seam('$side leg', [
        (3, 130 * s),
        (5, 145 * s),
        (6, 179 * s),
        (5, 214 * s),
        (4, 224 * s),
      ], .26);
      seam('Trunk', [
        (3, 180 * s),
        (12, 180 * s),
        (18, 180 * s),
        (26, 180 * s),
      ], .18);
      seam('Neck', [(1, 63 * s), (3, 44 * s), (5, 9 * s)], .44);
      seam('Trunk', [(5, 0), (4, 32 * s), (4.3, 62 * s), (6, 78 * s)], .54);
      seam('Trunk', [
        (6, 48 * s),
        (8, 60 * s),
        (10, 54 * s),
        (11.7, 38 * s),
        (12, 22 * s),
        (11.5, 7 * s),
        (10, 3 * s),
      ], .38);
      seam('Trunk', [
        (6, 34 * s),
        (10, 28 * s),
        (14, 25 * s),
        (18, 19 * s),
        (22, 24 * s),
        (26, 30 * s),
      ], .28);

      // A continuous tailoring line from the waist to the outside of the knee.
      seam('Trunk', [
        (18, 70 * s),
        (20, 51 * s),
        (23, 32 * s),
        (26, 22.5 * s),
      ], .37);
      seam('$side leg', [
        (0, -18 * s),
        (3, -19 * s),
        (6, -18 * s),
        (9, -15 * s),
        (12, 2 * s),
      ], .37);
      seam('$side arm', [
        (3, -37 * s),
        (5, -48 * s),
        (6, -21 * s),
        (7, 2 * s),
        (6, 42 * s),
        (5, 76 * s),
      ], .47);
      seam('$side arm', [
        (7, 6 * s),
        (10, 24 * s),
        (11, 12 * s),
        (13, -24 * s),
        (14, -41 * s),
      ], .36);
      seam('$side arm', [
        (14, 52 * s),
        (16, 20 * s),
        (18, 4 * s),
        (20, -16 * s),
      ], .4);
      seam('$side leg', [
        (0, -6 * s),
        (4, -1 * s),
        (7, 5 * s),
        (11, -12 * s),
        (13, -30 * s),
      ], .36);
      seam('$side leg', [
        (13, -34 * s),
        (12, 9 * s),
        (13, 34 * s),
        (15, 21 * s),
        (15.6, -8 * s),
        (15, -31 * s),
        (13.6, -29 * s),
      ], .23);
      seam('$side leg', [(15, 5 * s), (17, 18 * s), (19, 7 * s), (22, 0)], .38);
    }
  }
}
