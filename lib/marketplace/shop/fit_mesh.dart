// Native version of the fitting study in AZM-assets/blender/fit/form.js.
// Coordinates are centimetres. Positive Y points down, positive Z faces us.
import 'dart:math' as math;

typedef Vertex3 = (double, double, double);
typedef Ring = List<Vertex3>;
typedef FitMesh = Map<String, List<Ring>>;
const fitShapes = ['Balanced', 'Broad', 'Curved', 'Full'];

/// Example positions for the ruler and the figure, in millimetres. They
/// never enter the saved profile or the merchant size comparison.
int fitExample(String point, int shape) {
  final (chest, waist, hips, shoulder) = const [
    (940, 760, 1000, 380),
    (1080, 870, 990, 460),
    (990, 730, 1120, 380),
    (1200, 1070, 1280, 430),
  ][shape];
  return switch (point) {
    'Bust or chest' => chest,
    'Waist' => waist,
    'Hips' => hips,
    'Shoulder breadth' => shoulder,
    'Arm length' => 560,
    'Upper arm' => 320,
    'Inside leg' => 780,
    'Thigh' => const [584, 600, 652, 750][shape],
    'Foot width' => 96,
    'Left foot' || 'Right foot' => 250,
    _ => throw ArgumentError.value(point, 'point'),
  };
}

/// Model-only relative changes. An entered dimension is a fixed boundary.
/// Unset dimensions balance proximity to the chosen form with continuity
/// between adjacent regions. These weights tune the illustration, they are
/// not population statistics or a substitute for a customer's measurements.
Map<String, int> fitIllustration(Map<String, int> measured, int shape) {
  const links = <String, Map<String, double>>{
    'Bust or chest': {'Shoulder breadth': .55, 'Waist': 1.1, 'Upper arm': .5},
    'Shoulder breadth': {
      'Bust or chest': .55,
      'Upper arm': .25,
      'Arm length': .3,
    },
    'Upper arm': {'Bust or chest': .5, 'Shoulder breadth': .25},
    'Arm length': {'Shoulder breadth': .3, 'Inside leg': .55},
    'Waist': {'Bust or chest': 1.1, 'Hips': 1.2},
    'Hips': {'Waist': 1.2, 'Thigh': 1.8},
    'Thigh': {'Hips': 1.8},
    'Inside leg': {'Arm length': .55},
  };
  final delta = <String, double>{
    for (final key in links.keys)
      key: measured.containsKey(key)
          ? math.log((measured[key]! / fitExample(key, shape)).clamp(.55, 1.65))
          : 0,
  };
  // Relax log ratios instead of centimetres so propagation is independent
  // of unit and the result does not depend on the order of edits.
  for (int pass = 0; pass < 20; pass++) {
    double error = 0;
    for (final region in links.entries) {
      if (measured.containsKey(region.key)) continue;
      double sum = 0, weight = 1;
      for (final link in region.value.entries) {
        sum += link.value * delta[link.key]!;
        weight += link.value;
      }
      final next = sum / weight;
      error = math.max(error, (delta[region.key]! - next).abs());
      delta[region.key] = next;
    }
    if (error < 1e-7) break;
  }
  return {
    for (final key in links.keys)
      key: (fitExample(key, shape) * math.exp(delta[key]!)).round(),
    ...measured,
  };
}

/// Rendering limits only. The private record keeps the original input.
const fitDrawingLimits = <String, (int, int)>{
  'Bust or chest': (450, 2000),
  'Waist': (400, 2000),
  'Hips': (480, 2000),
  'Inside leg': (540, 1200),
  'Arm length': (300, 950),
  'Shoulder breadth': (240, 680),
  'Thigh': (200, 1050),
  'Upper arm': (140, 650),
  'Left foot': (80, 400),
  'Right foot': (80, 400),
  'Foot width': (30, 180),
};
bool fitsDrawing(String point, int mm) {
  final range = fitDrawingLimits[point];
  return range != null && mm >= range.$1 && mm <= range.$2;
}

FitMesh fitMesh(
  Map<String, int> mm,
  int shape, {
  bool feet = false,
  double seatProfile = 0,
}) {
  final result = <String, List<Ring>>{};
  final illustration = fitIllustration(mm, shape);
  double point(String label) {
    final (low, high) = fitDrawingLimits[label]!;
    return (illustration[label] ?? fitExample(label, shape)).clamp(low, high) /
        10;
  }

  final chest = point('Bust or chest'),
      waist = point('Waist'),
      hips = point('Hips'),
      inseam = point('Inside leg'),
      arm = point('Arm length'),
      shoulder = point('Shoulder breadth'),
      thigh = point('Thigh'),
      upperArm = point('Upper arm'),
      left = point('Left foot'),
      right = point('Right foot'),
      width = point('Foot width');
  final (depth, bust, mass) = const [
    (1.0, .6, 1.0),
    (1.05, .08, 1.12),
    (.96, 1.35, 1.01),
    (1.12, 1.05, 1.24),
  ][shape];
  double radius(double c, double r) {
    final h = math.pow((1 - r) / (1 + r), 2);
    return c / (math.pi * (1 + r) * (1 + 3 * h / (10 + math.sqrt(4 - 3 * h))));
  }

  final C = radius(chest, .74 * depth),
      W = radius(waist, .78 * depth),
      H = radius(hips, .72 * depth),
      S = shoulder / 2 - 1.2,
      L = 90.0 + inseam,
      leg = math.max(4.5, H * .20 + thigh * .080),
      A = math.min(
        shoulder / 2 + arm * .48 - .5,
        math.max(S + 2.0, math.max(W + 4.2, H * .63 + S * .37 + 3.2)),
      );
  final elbow =
      30 +
      math.sqrt(
        math.max(
          1,
          math.pow(arm * .56, 2) - math.pow(A + .5 - shoulder / 2, 2),
        ),
      );
  // Swing the forearm toward the front in profile, preserving the two
  // shoulder-to-elbow and elbow-to-wrist segment lengths.
  final reach = arm * .44 * .36;
  // Only the hand needs to clear the hip. Moving the elbow by the same
  // amount gives the arm an unnatural outward angle on a fuller form.
  final wristDx = (H + 4.2 - (A + .5)).clamp(-2.0, arm * .24);
  final wrist =
      elbow +
      math.sqrt(math.pow(arm * .44, 2) - reach * reach - wristDx * wristDx);
  final lowerScale = math
      .pow(thigh / (fitExample('Thigh', shape) / 10), .44)
      .toDouble();
  final upperScale = math.pow(upperArm / 32, .52).toDouble();
  final neckScale = math.pow(shoulder / 38, .38).toDouble();
  void part(
    String name,
    List<List<double>> rows, {
    bool foot = false,
    bool torso = false,
  }) {
    if (feet && !foot) return;
    final isArm = name.endsWith(' arm'), isLeg = name.endsWith(' leg');
    final hand =
        name.contains('finger') ||
        name.endsWith('thumb') ||
        name.endsWith('palm');
    final n = torso
        ? 32
        : hand || name.contains('toe')
        ? 10
        : 20;
    final rings = <Ring>[];
    final levels = <double>[];
    final steps = n == 10 ? 1 : 2;
    for (int i = 0; i <= (rows.length - 1) * steps; i++) {
      final index = i ~/ steps;
      double coord(int j) {
        final b = rows[index][j];
        if (i % steps == 0) return b;
        final a = rows[math.max(0, index - 1)][j],
            c = rows[index + 1][j],
            d = rows[math.min(rows.length - 1, index + 2)][j];
        return (9 * (b + c) - a - d) / 16;
      }

      final y = coord(0),
          x = coord(1),
          z = coord(2),
          rx = coord(3),
          rz = coord(4);
      levels.add(y);
      final h = !(isArm || hand) || y <= 30
          ? y
          : y <= 61
          ? 30 + (y - 30) * (elbow - 30) / 31
          : y <= 82
          ? elbow + (y - 61) * (wrist - elbow) / 21
          : y + wrist - 82;
      rings.add(
        List.generate(n, (k) {
          final u = math.sin(2 * math.pi * k / n),
              v = math.cos(2 * math.pi * k / n);
          var px = x + rx * u, pz = z + rz * v;
          if (foot) {
            if (feet) return (px, pz, y);
            final angle = x.sign * .18;
            final ankle = x.sign * (H * .30 + 2.1);
            return (
              ankle + (px - ankle) * math.cos(angle) + y * math.sin(angle),
              pz,
              y * math.cos(angle) - (px - ankle) * math.sin(angle),
            );
          }
          if (name == 'Neck') {
            px *= neckScale;
            pz *= neckScale;
          }
          double bump(double a, double b, double c, double d) => math.exp(
            -math.pow(y - a, 2) / b -
                math.pow((isLeg ? x.sign * u : u.abs()) - c, 2) / d,
          );
          if (torso) {
            if (v > 0) {
              pz +=
                  (1 + bust * 2.15) * bump(45, 38, .48, .104) * v +
                  .8 * bump(39, 34, .46, .21) * v -
                  .52 * bump(39, 40, 0, .006) +
                  .66 * bump(57, 34, .55, .073) +
                  .44 * bump(72, 36, .14, .22) -
                  .34 * bump(62, 200, 0, .003) -
                  .42 * bump(67, 1, .01, .005);
            } else {
              pz -=
                  1.2 * bump(37, 85, .6, .085) +
                  1.15 * bump(81, 41, .43, .092) +
                  .55 * math.exp(-u * u / .016) * -v;
            }
          } else if (isLeg) {
            final knee = 90 + inseam * .48;
            pz +=
                math.max(0, v) *
                (1.25 * bump(knee, 8, 0, .36) +
                    1.1 * bump(knee - 7, 24, -.48, .13) +
                    .9 * bump(101, 120, .27, .21));
            px +=
                x.sign *
                (.64 * bump(knee + 12, 45, -.68, .33) +
                    .55 * bump(knee, 14, .84, .21));
          } else if (isArm) {
            pz +=
                v *
                (.79 * math.exp(-math.pow(y - 48, 2) / 32) +
                    .52 * math.exp(-math.pow(y - 66, 2) / 28));
            px +=
                x.sign *
                .65 *
                math.exp(-math.pow(y - 36, 2) / 22) *
                ((y - 30) / 5).clamp(0, 1);
          } else if (hand) {
            final angle = x.sign * .64;
            px = x + rx * u * math.cos(angle) - (pz - 2) * math.sin(angle);
            pz = 2 + rx * u * math.sin(angle) + (pz - 2) * math.cos(angle);
          }
          if (isArm || hand) {
            final t = ((y - 61) / 21).clamp(0.0, 1.0);
            px += x.sign * (wristDx - 2.5) * t;
            pz += (reach - 3) * t;
          }
          return (px, h, pz);
        }),
      );
    }
    // Correct the circumference at each tape line without scaling adjacent joints.
    for (final (level, target, span) in <(double, double, double)>[
      if (torso) ...[(46, chest, 9), (64, waist, 9), (82, hips, 9)],
      if (isArm) (48, upperArm, 14),
      if (isLeg) (93, thigh, 19),
    ]) {
      final ring = rings[levels.indexOf(level)];
      double length = 0;
      for (int i = 0; i < n; i++) {
        final a = ring[i], b = ring[(i + 1) % n];
        length += math.sqrt(
          math.pow(a.$1 - b.$1, 2) + math.pow(a.$3 - b.$3, 2),
        );
      }
      for (int i = 0; i < rings.length; i++) {
        final delta = (levels[i] - level).abs();
        if (delta >= span) continue;
        final f =
            (target / length - 1) *
            (.5 + .5 * math.cos(math.pi * delta / span));
        final line = rings[i];
        final cx = torso ? 0.0 : line.fold<double>(0, (s, v) => s + v.$1) / n,
            cz = torso ? 0.0 : line.fold<double>(0, (s, v) => s + v.$3) / n;
        rings[i] = [
          for (final (x, y, z) in line) (x + (x - cx) * f, y, z + (z - cz) * f),
        ];
      }
    }

    // Ease each intermediate section towards its neighbours. Work in
    // physical height (ring spacings vary), and never relax the tape
    // lines, shoulder, elbow, wrist, knee, or ankle.
    final fixed = torso
        ? const {10, 18, 26}
        : isArm
        ? const {2, 10, 14, 20}
        : const {6, 14, 24};
    if (torso || isArm || isLeg) {
      for (int pass = 0; pass < 3; pass++) {
        final old = List<Ring>.of(rings);
        for (int r = isLeg ? 7 : 1; r < old.length - 1; r++) {
          if (fixed.contains(r)) continue;
          final a = old[r - 1], b = old[r], c = old[r + 1];
          final span = c.first.$2 - a.first.$2;
          if (span <= 0) continue;
          final t = (b.first.$2 - a.first.$2) / span;
          double smooth(double x, double y, double z) =>
              y + .4 * (x + t * (z - x) - y);
          rings[r] = [
            for (int k = 0; k < n; k++)
              (
                smooth(a[k].$1, b[k].$1, c[k].$1),
                b[k].$2,
                smooth(a[k].$3, b[k].$3, c[k].$3),
              ),
          ];
        }
      }
    }
    result[name] = rings;
  }

  part("Head", [
    [0, 0, -1, 0.1, 0.1],
    [1, 0, -1, 4, 5],
    [4, 0, -0.7, 7, 8],
    [9, 0, 0, 8, 9.5],
    [13, 0, 0.6, 7.5, 9],
    [17, 0, 1.7, 6.3, 7.8],
    [19.4, 0, 2.8, 5.8, 6.3],
    [21.7, 0, 5.6, 3.1, 3.4],
    [22.4, 0, 6, 0.15, 0.15],
  ]);
  part("Neck", [
    [14, 0, -1, 5, 5],
    [22, 0, -0.5, 5.1, 5.7],
    [26, 0, -1, 5.6, 6.4],
    [32, 0, -1, 10, 8],
  ]);
  part("Trunk", [
    [24, 0, -1, 5, 5],
    [26.5, 0, -1, S * 0.48, 6.8],
    [29.9, 0, -1, S * 0.92, 8.8],
    [33, 0, -1, S + 1.2, 10.4],
    [40, 0, 0, C * 0.96, C * 0.67 * depth],
    [46, 0, 0, C, C * 0.74 * depth],
    [50, 0, -0.3, C * 0.95, C * 0.68 * depth],
    [55, 0, -0.2, C * 0.67 + W * 0.29, C * 0.49 + W * 0.19],
    [60, 0, 0, C * 0.23 + W * 0.76, C * 0.16 + W * 0.61],
    [64, 0, 0, W, W * 0.78 * depth],
    [68, 0, 0.2, W * 0.82 + H * 0.19, W * 0.65 + H * 0.15],
    [74, 0, -0.35, W * 0.21 + H * 0.75, W * 0.18 + H * 0.54 * depth],
    [78, 0, -0.7, H * 0.97, H * 0.7 * depth],
    [82, 0, -1, H, H * 0.72 * depth],
    [86, 0, -0.8, H * 0.94, H * 0.59 * depth],
    [89, 0, 0, H * 0.47, 6.8],
    [92, 0, 0, 2, 2],
  ], torso: true);
  for (final s in [-1.0, 1.0]) {
    final side = s > 0 ? "Left" : "Right",
        b = mass * (0.55 + (0.15 * C) / 17 + .3 * upperScale);
    void limb(String name, List<List<double>> rows, {bool foot = false}) {
      part(
        "$side $name",
        rows.map((r) => [r[0], s * r[1], ...r.skip(2)]).toList(),
        foot: foot,
      );
    }

    final a = S + 1.3;
    limb("arm", [
      [29.2, a - 2.4, -1, 1.3, 1.2],
      [30, a - 0.1, -1, 2.25 * b, 3.3 * b],
      [34.5, a - .15, -1, 4.95 * b, 6.1 * b],
      [38, a + (A - a) * 0.23, -0.4, 5.12 * b, 6 * b],
      [43, a + (A - a) * 0.39, 0, 4.85 * b, 5 * b],
      [48, a + (A - a) * 0.59, 0, 4.75 * b, 5.2 * b],
      [
        58,
        A - .03 * (A - a),
        -1,
        3.6 * b * math.sqrt(upperScale),
        4.1 * b * math.sqrt(upperScale),
      ],
      [61, A + 0.5, -1, 3.45 * b, 3.8 * b],
      [
        66,
        A + 1,
        0,
        3.85 * b * math.sqrt(upperScale),
        4.25 * b * math.sqrt(upperScale),
      ],
      [73, A + 2, 1, 3.2 * b, 3.6 * b],
      [82, A + 3, 2, 2.35 * b, 2.6 * b],
      [85, A + 3, 2, 2.2 * b, 2.6 * b],
    ]);
    limb("palm", [
      [82, A + 3, 2, 1.9, 2.4],
      [87, A + 3, 2, 2, 3.9],
      [91, A + 2.6, 2, 1.8, 3.6],
      [93, A + 2.5, 2, 1.5, 3],
    ]);
    for (var f = 0; f < 4; f++) {
      final z = 4.7 - f * 1.75, end = 99.0 + [0, 1, 0, -2][f];
      limb("finger $f", [
        [91, A + 2.7, z, 1, 0.96],
        [95, A + 2.3, z, 0.84, 0.82],
        [end, A + 1.7 + f * .19, z - 0.5, 0.64, 0.65],
        [end + 0.6, A + 1.6 + f * .19, z - 0.5, 0.12, 0.12],
      ]);
    }
    limb("thumb", [
      [86, A + 2, 4, 1.3, 1.3],
      [90, A + .92, 5.4, 1.1, 1.1],
      [94, A + .12, 5.9, 0.7, 0.8],
      [94.5, A + .12, 5.9, 0.1, 0.1],
    ]);
    final K = 90 + inseam * 0.48, F = H * 0.30 + 1.4, T = H * .49;
    limb("leg", [
      [76, T, -1, leg * 0.55, 7],
      [81, T, -1, leg * 0.99, 9.6],
      [86, T + .35, 0, leg * 1.11, 10.5 * mass],
      [93, T + .32, 0.35, leg * 1.065, 10.1 * mass],
      [101, T - 0.45, 0.85, leg * 0.98, 9.7 * mass],
      [K - 12, F - 0.9, 1.4, leg * 0.74, 7.5],
      [K - 4, F, 1, 5.2 * lowerScale, 5.8 * lowerScale],
      [K, F, 1.3, 4.9 * lowerScale, 5.5 * lowerScale],
      [K + 5, F, 0, 4.6 * lowerScale, 5.3 * lowerScale],
      [K + 14, F + 0.6, -1.5, 5.4 * mass * lowerScale, 6.7 * mass * lowerScale],
      [L - 14, F + 0.7, -1, 3.9, 4.6],
      [L - 5, F + 0.7, 0, 2.7, 3.5],
      [L, F + 0.7, 0, 3, 3.7],
      [L + 4, F + 0.7, 0, 2.7, 3.3],
    ]);
    final l = s > 0 ? left : right, w = width * 0.5, x = F + 0.7;
    limb(
      "foot",
      <List<double>>[
        [0, x, L + 3, 0.1, 0.1],
        [0.04, x, L + 2, w * 0.49, 3.2],
        [0.15, x, L + 1, w * 0.69, 5],
        [0.32, x + 0.42, L + 1, w * 0.67, 4.9],
        [0.49, x + 0.62, L + 2, w * 0.69, 3.8],
        [0.7, x, L + 3, w, 3],
        [0.79, x - 0.22, L + 3.6, w * 0.91, 2.4],
        [0.85, x - 0.8, L + 4, w * 0.69, 1.7],
        [0.88, x - 1.7, L + 4, 0.1, 0.1],
      ].map((r) => [r.first * l - 4, ...r.skip(1)]).toList(),
      foot: true,
    );
    for (var i = 0; i < 5; i++) {
      final tx = x + w * [-0.71, -0.24, 0.14, 0.46, 0.72][i],
          tip = <double>[1, 0.99, 0.958, 0.916, 0.87][i],
          tw = w * [0.256, 0.19, 0.17, 0.145, 0.125][i];
      limb(
        "toe $i",
        <List<double>>[
          [0.73, tx, L + 4, 0.8 * tw, 1.2],
          [tip - 0.068, tx, L + 4, tw, 1.48 - i * 0.13],
          [tip - 0.025, tx, L + 4, 0.86 * tw, 1.29 - i * 0.12],
          [tip - 0.007, tx, L + 4, 0.52 * tw, 0.74 - i * 0.07],
          [tip, tx, L + 4, 0.12, 0.12],
        ].map((r) => [r.first * l - 4, ...r.skip(1)]).toList(),
        foot: true,
      );
    }
  }
  if (!feet) {
    _shapeSeat(result, seatProfile.clamp(-1.0, 1.0));
    _joinHips(result);
  }
  return result;
}

// The waist and legs must join along the same edge. Each thigh starts
// with half the hip ring (16 edges) and four centreline edges. The latter
// stay joined until the inside-leg landmark, then open into the inseam.
// Rows 6 and below keep their original measured circumference.
void _joinHips(FitMesh mesh) {
  final body = mesh['Trunk']!, hip = body[26];
  body.removeRange(27, body.length);
  for (final sign in [-1, 1]) {
    final leg = mesh[sign > 0 ? 'Left leg' : 'Right leg']!;
    // Avoid overlapping inner thighs when a thigh is wide for the given hip.
    for (int r = 6; r < leg.length; r++) {
      final inner = leg[r].map((v) => sign * v.$1).reduce(math.min);
      final shift = math.max(0.0, .12 - inner);
      if (shift > 0) {
        leg[r] = [for (final p in leg[r]) (p.$1 + sign * shift, p.$2, p.$3)];
      }
    }
    final drop =
        (leg[6].map((v) => v.$3).reduce(math.min) -
                hip.map((v) => v.$3).reduce(math.min))
            .clamp(0.0, 14.0);
    // Carry the seat into the back of the thigh by translating whole
    // sections, fading to zero before the knee. Translation preserves girth.
    for (int r = 6; r < 12; r++) {
      final t = ((leg[r].first.$2 - 93) / 20).clamp(0.0, 1.0);
      final shift = drop * .34 * (1 - t) * (1 - t);
      leg[r] = [for (final p in leg[r]) (p.$1, p.$2, p.$3 - shift)];
    }
    final top = leg[6];
    for (int r = 0; r < 6; r++) {
      final dy = const [0.0, 1.8, 3.6, 5.4, 7.0, 8.0][r];
      final t = dy / 11, ease = t * t * (3 - 2 * t);
      final ring = List<Vertex3>.filled(20, (0, 0, 0));
      for (int col = 0; col <= 16; col++) {
        final i = (sign * (col - 3)) % 20;
        final a = hip[(sign * col) % 32], b = top[i];
        final distance = math.min(col, 16 - col);
        final atSeam = distance == 0;
        final side = math.sin(math.pi * col / 16);
        // The outer silhouette rolls over the hip before tapering. On the
        // inside, the centre seam descends more steeply towards the saddle.
        final x = atSeam
            ? 0.0
            : a.$1 +
                  (b.$1 - a.$1) * ease +
                  sign * .38 * side * math.sin(math.pi * t);
        final lower = ease;
        final blend = atSeam ? math.pow(dy / 8, 3.0).toDouble() : lower;
        final end = atSeam ? (col == 0 ? 2.6 : -4.4) : b.$3;
        final backWeight = math.max(0.0, -math.cos(math.pi * col / 16));
        final roundness =
            backWeight *
            backWeight *
            math.pow(math.sin(math.pi * t), 2) *
            (.48 + drop * .12);
        ring[i] = (x, 82 + dy, a.$3 + (end - a.$3) * blend - roundness);
      }
      final back = ring[(sign * 13) % 20], front = ring[(sign * 17) % 20];
      for (int j = 1; j <= 3; j++) {
        ring[(sign * (13 + j)) % 20] = (
          0,
          82 + dy,
          back.$3 + (front.$3 - back.$3) * j / 4,
        );
      }

      if (r > 0) {
        // Keep the rear silhouette continuous as its outermost point
        // moves off the centre seam and onto the two upper legs.
        final start = hip.map((p) => p.$3).reduce(math.min);
        final end = top.map((p) => p.$3).reduce(math.min);
        final desired = start + (end - start) * ease;
        final rear = ring.map((p) => p.$3).reduce(math.min);
        for (int j = 0; j < ring.length; j++) {
          final (x, y, z) = ring[j];
          if (z < 0) ring[j] = (x, y, z + (desired - rear) * z / rear);
        }
      }
      // Share identical vertices on both sides, including after rounding.
      if (sign > 0) {
        final other = mesh['Right leg']![r];
        for (int j = 13; j <= 17; j++) {
          ring[j] = other[(-j) % 20];
        }
      }
      leg[r] = ring;
    }
  }
}

// Redistribute the depth of the seat without changing the tape length.
// The hip ring is the common boundary of the upper and lower surfaces.
// Moving the rear contour also changes its width, so solve for width at
// each level rather than silently increasing the measured circumference.
void _shapeSeat(FitMesh mesh, double profile) {
  final rows = mesh['Trunk']!;
  for (int row = 19; row <= 26; row++) {
    final before = rows[row], y = before.first.$2;
    final t = ((y - 64) / 18).clamp(0.0, 1.0);
    final impact = math.pow(math.sin(math.pi * t / 2), 1.42).toDouble();

    final amount = rows[26].first.$3.abs() * profile * impact;
    final next = <Vertex3>[];
    for (int j = 0; j < before.length; j++) {
      final p = before[j], z = math.cos(j * 2 * math.pi / before.length);
      final rear = math.max(0.0, -z);
      final offset =
          amount * (.15 + .15 * rear * rear - .12 * math.max(0.0, z));
      // Ease from the hollow of the back into a rounded seat, retaining
      // the centre seam and avoiding a ridge at the top of each thigh.
      final above = rows[18][j], base = rows[26][j];
      final smooth = above.$3 + (base.$3 - above.$3) * impact;
      final depth = p.$3 + (smooth - p.$3) * rear;
      next.add((p.$1, p.$2, depth - offset));
    }
    double perimeter(Ring ring, double scale) {
      double total = 0;
      for (int i = 0; i < ring.length; i++) {
        final a = ring[i], b = ring[(i + 1) % ring.length];
        final dx = (a.$1 - b.$1) * scale, dz = a.$3 - b.$3;
        total += math.sqrt(dx * dx + dz * dz);
      }
      return total;
    }

    final target = perimeter(before, 1);
    double lo = 0, hi = 2;
    for (int i = 0; i < 22; i++) {
      final mid = (lo + hi) * .5;
      if (perimeter(next, mid) < target) {
        lo = mid;
      } else {
        hi = mid;
      }
    }
    rows[row] = [for (final p in next) (p.$1 * (lo + hi) * .5, p.$2, p.$3)];
  }
}
