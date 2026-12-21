import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'fit_mesh.dart';

class FitFigure extends StatefulWidget {
  const FitFigure({
    super.key,
    required this.point,
    required this.values,
    required this.shape,
    required this.onShape,
  });
  final String point;
  final Map<String, int> values;
  final int shape;
  final ValueChanged<int> onShape;
  @override
  State<FitFigure> createState() => _FitFigureState();
}

class _FitFigureState extends State<FitFigure> {
  double yaw = 0;
  bool full = false;
  late FitMesh mesh;
  @override
  void initState() {
    super.initState();
    _rebuild();
  }

  @override
  void didUpdateWidget(FitFigure old) {
    super.didUpdateWidget(old);
    if (old.shape != widget.shape ||
        old.point != widget.point ||
        !mapEquals(old.values, widget.values)) {
      _rebuild();
    }
  }

  void _rebuild() {
    mesh = fitMesh(
      widget.values,
      widget.shape,
      feet: widget.point.toLowerCase().contains('foot'),
    );
  }

  @override
  Widget build(BuildContext context) {
    final feet = widget.point.toLowerCase().contains('foot');
    final colors = Theme.of(context).colorScheme;

    return Column(
      children: [
        if (!feet)
          Row(
            children: [
              const Expanded(child: Text('Model shape')),
              DropdownButton<int>(
                value: widget.shape,
                underline: const SizedBox.shrink(),
                items: [
                  for (final (i, label) in fitShapes.indexed)
                    DropdownMenuItem(value: i, child: Text(label)),
                ],
                onChanged: (v) {
                  if (v != null) widget.onShape(v);
                },
              ),
            ],
          ),
        Semantics(
          label: 'Measurement guide for ${widget.point}',
          child: GestureDetector(
            key: const Key('fit-turn'),
            behavior: HitTestBehavior.opaque,
            onHorizontalDragUpdate: feet
                ? null
                : (d) => setState(() => yaw += d.delta.dx * .018),
            child: RepaintBoundary(
              child: CustomPaint(
                key: const Key('fit-figure'),
                size: Size(double.infinity, feet ? 205 : 252),
                painter: _Sketch(
                  mesh,
                  widget.point,
                  feet ? 0 : yaw,
                  full,
                  feet,
                  colors,
                ),
              ),
            ),
          ),
        ),
        if (!feet)
          Wrap(
            alignment: WrapAlignment.center,
            children: [
              TextButton(
                onPressed: () => setState(() => yaw = 0),
                child: const Text('Front'),
              ),
              TextButton(
                onPressed: () => setState(() => yaw = math.pi / 2),
                child: const Text('Side'),
              ),
              TextButton(
                onPressed: () => setState(() => full = !full),
                child: Text(full ? 'Zoom in' : 'Full body'),
              ),
            ],
          ),
        Text(
          'Illustration only. Missing measurements use example proportions.',
          style: Theme.of(context).textTheme.bodySmall,
        ),
        const SizedBox(height: 10),
      ],
    );
  }
}

class _Sketch extends CustomPainter {
  const _Sketch(
    this.mesh,
    this.point,
    this.yaw,
    this.full,
    this.feet,
    this.colors,
  );
  final FitMesh mesh;
  final String point;
  final double yaw;
  final bool full, feet;
  final ColorScheme colors;

  @override
  void paint(Canvas canvas, Size size) {
    final ink = colors.onSurface, paper = colors.surface;
    final c = math.cos(yaw), s = math.sin(yaw);
    final arm = mesh['Left arm'];
    final bottom = feet ? 0.0 : mesh['Left leg']!.last.first.$2;
    final footCenter = feet
        ? math.max(
                    mesh['Left toe 0']!.last.first.$3,
                    mesh['Right toe 0']!.last.first.$3,
                  ) /
                  2 -
              2
        : 0.0;
    final center = feet
        ? 0.0
        : full
        ? bottom / 2
        : switch (point) {
            'Thigh' => 96.0,
            'Inside leg' => (bottom + 87) / 2,
            'Hips' => 79.0,
            'Waist' => 62.0,
            'Shoulder breadth' => 33.0,
            'Arm length' => (30 + arm![20].first.$2) / 2,
            'Upper arm' => arm![10].first.$2,
            _ => 39.0,
          };
    final span = feet
        ? footCenter * 2 + 15
        : full
        ? bottom + 10
        : point == 'Inside leg'
        ? bottom - 70
        : point == 'Arm length'
        ? arm![20].first.$2 - 6
        : 85.0;
    final width = mesh.values
        .expand((p) => p)
        .expand((r) => r)
        .fold<double>(0, (v, p) => math.max(v, p.$1.abs()));
    final scale = math.min(size.height / span, size.width / (width * 2 + 10));
    Offset project(Vertex3 p) => Offset(
      size.width / 2 + (feet ? -p.$1 : p.$1 * c + p.$3 * s) * scale,
      size.height / 2 + (feet ? footCenter - p.$3 : p.$2 - center) * scale,
    );
    double depth(Vertex3 p) => feet ? -p.$2 : p.$3 * c - p.$1 * s;
    final line = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;
    canvas.save();
    canvas.clipRect(Offset.zero & size);
    for (double x = size.width / 2; x < size.width; x += scale * 10) {
      for (final dx in {x, size.width - x}) {
        canvas.drawLine(
          Offset(dx, 0),
          Offset(dx, size.height),
          line
            ..color = ink.withValues(alpha: .055)
            ..strokeWidth = .7,
        );
      }
    }
    final parts = mesh.entries.toList();
    double order(MapEntry<String, List<Ring>> p) {
      if (!feet && p.key.endsWith('foot')) return -40;
      if (p.key == 'Neck') return -100;
      if (p.key == 'Head') return 100;
      if (p.key == 'Trunk') return 2;
      if (p.key.endsWith('leg')) return -5 - p.value.first.first.$1 * s;
      final r = p.value[p.value.length ~/ 2];
      return depth(r.first) * .5 + depth(r[r.length ~/ 2]) * .5;
    }

    parts.sort((a, b) => order(a).compareTo(order(b)));
    void stroke(List<Offset> pts, Color color, double weight) {
      if (pts.length < 2) return;
      canvas.drawPath(
        Path()..addPolygon(pts, false),
        line
          ..color = color
          ..strokeWidth = weight,
      );
    }

    for (final part in parts) {
      final rings = part.value;
      final projected = [for (final ring in rings) ring.map(project).toList()];
      final left = <Offset>[], right = <Offset>[];
      for (final r in projected) {
        left.add(r.reduce((a, b) => a.dx < b.dx ? a : b));
        right.add(r.reduce((a, b) => a.dx > b.dx ? a : b));
      }
      final surface = [...left, ...right.reversed];
      if (!feet && (part.key.endsWith('foot') || part.key.contains('toe'))) {
        surface.clear();
        // The foot mesh runs heel to toe. Use its upper and lower edges in elevation.
        surface.addAll(
          projected.map((r) => r.reduce((a, b) => a.dy < b.dy ? a : b)),
        );
        surface.addAll(
          projected.reversed.map(
            (r) => r.reduce((a, b) => a.dy > b.dy ? a : b),
          ),
        );
      }
      final path = Path()..addPolygon(surface, true);
      final box = path.getBounds();
      if (box.isEmpty || !box.overlaps(Offset.zero & size)) continue;
      final shading = LinearGradient(
        colors: [
          for (final t in [.14, .025, .0, .08, .22]) Color.lerp(paper, ink, t)!,
        ],
      );
      canvas.drawPath(path, Paint()..shader = shading.createShader(box));
      canvas.drawPath(
        path,
        line
          ..color = ink.withValues(alpha: .64)
          ..strokeWidth = .95,
      );
      if (feet || part.key.endsWith('foot') || rings.first.length < 15) {
        continue;
      }
      canvas.save();
      canvas.clipPath(path);
      final n = rings.first.length;
      final front = (-yaw * n / (2 * math.pi)).round();
      for (final k in [0, n ~/ 8, -(n ~/ 8)]) {
        final index = (front + k) % n;
        stroke(
          [for (final r in projected) r[index]],
          ink.withValues(alpha: k == 0 ? .29 : .13),
          .65,
        );
      }
      for (int i = 2; i < rings.length; i += 4) {
        stroke(
          [
            for (int j = -n ~/ 4; j <= n ~/ 4; j++)
              projected[i][(j + front) % n],
          ],
          ink.withValues(alpha: .18),
          .65,
        );
      }
      if (part.key == 'Trunk' && c > 0) {
        // Connect surface landmarks along the clavicle, ribs and pelvis.
        for (final side in [-1, 1]) {
          for (final knots in const [
            [(3, 0), (3, 2), (2, 4), (2, 6)],
            [(6, 1), (9, 1), (12, 2), (13, 4), (12, 6), (9, 7)],
            [(14, 5), (15, 4), (17, 3), (20, 3), (23, 4)],
            [(21, 6), (23, 5), (26, 3), (29, 2), (31, 0)],
          ]) {
            final pts = <Offset>[];
            for (final (row, col) in knots) {
              if (math.cos(yaw + side * col * 2 * math.pi / n) > 0) {
                pts.add(projected[row][(side * col) % n]);
              }
            }
            if (pts.length < 2) continue;
            final trace = Path()..moveTo(pts.first.dx, pts.first.dy);
            for (int i = 1; i < pts.length; i++) {
              final a = pts[i],
                  b = i + 1 < pts.length ? (a + pts[i + 1]) / 2 : a;
              trace.quadraticBezierTo(a.dx, a.dy, b.dx, b.dy);
            }
            canvas.drawPath(
              trace,
              line
                ..color = ink.withValues(alpha: .35 * c)
                ..strokeWidth = .9,
            );
          }
        }
      }
      canvas.restore();
    }
    Offset middle(Ring r) => (project(r.first) + project(r[r.length ~/ 2])) / 2;
    final accent = colors.primary;
    void tape(List<Offset> pts) {
      stroke(pts, paper, 5);
      stroke(pts, accent, 3);
      for (final p in [pts.first, pts.last]) {
        canvas.drawCircle(p, 4, Paint()..color = paper);
        canvas.drawCircle(p, 3, Paint()..color = accent);
      }
    }

    if (feet) {
      for (final side in ['Left', 'Right']) {
        if (point != 'Foot width' && !point.startsWith(side)) continue;
        final r = mesh['$side foot']![10];
        final toe = mesh['$side toe 0']!.last;
        final heel = middle(mesh['$side foot']!.first);
        tape(
          point == 'Foot width'
              ? [project(r[5]), project(r[15])]
              : [heel, Offset(heel.dx, middle(toe).dy)],
        );
      }
    } else if (point == 'Shoulder breadth') {
      tape([middle(mesh['Right arm']![2]), middle(arm![2])]);
    } else if (point == 'Arm length') {
      tape([
        for (final i in [2, 14, 20]) middle(arm![i]),
      ]);
    } else if (point == 'Inside leg') {
      final r = mesh['Left leg']!;
      tape([project((0, 90, 0)), project((0, r[24].first.$2, 0))]);
    } else {
      final r = switch (point) {
        'Thigh' => mesh['Left leg']![6],
        'Upper arm' => arm![10],
        'Waist' => mesh['Trunk']![18],
        'Hips' => mesh['Trunk']![26],
        _ => mesh['Trunk']![10],
      };
      final n = r.length, front = (-yaw * n / (2 * math.pi)).round();
      tape([
        for (int i = -n ~/ 4; i <= n ~/ 4; i++)
          project(r[(front + i) % n]) +
              Offset(0, 3 * math.cos(i * 2 * math.pi / n)),
      ]);
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_Sketch old) =>
      mesh != old.mesh ||
      point != old.point ||
      yaw != old.yaw ||
      full != old.full ||
      colors != old.colors;
}
