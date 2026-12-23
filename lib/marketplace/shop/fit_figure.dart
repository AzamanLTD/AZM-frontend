import 'fit_study.dart';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'fit_mesh.dart';

class FitFigure extends StatefulWidget {
  const FitFigure({
    super.key,
    required this.point,
    this.readout,
    required this.values,
    required this.shape,
    required this.onShape,
    required this.profile,
    required this.onProfile,
  });
  final String point;
  final String? readout;
  final Map<String, int> values;
  final int shape;
  final ValueChanged<int> onShape;
  final double profile;
  final ValueChanged<double> onProfile;
  @override
  State<FitFigure> createState() => _FitFigureState();
}

class _FitFigureState extends State<FitFigure> {
  double yaw = .43;
  bool profileOpen = false;
  bool full = true, turning = false;
  late FitMesh mesh;
  @override
  void initState() {
    super.initState();
    _rebuild();
  }

  @override
  void didUpdateWidget(FitFigure old) {
    super.didUpdateWidget(old);
    if (old.profile != widget.profile ||
        old.shape != widget.shape ||
        old.point != widget.point ||
        !mapEquals(old.values, widget.values)) {
      _rebuild();
    }
  }

  void _rebuild() {
    mesh = fitMesh(
      widget.values,
      widget.shape,
      seatProfile: widget.profile,
      feet: widget.point.toLowerCase().contains('foot'),
    );
  }

  @override
  Widget build(BuildContext context) {
    final feet = widget.point.toLowerCase().contains('foot');
    final colors = Theme.of(context).colorScheme;
    final outside = widget.values.entries
        .where(
          (e) =>
              e.key.toLowerCase().contains('foot') == feet &&
              !fitsDrawing(e.key, e.value),
        )
        .map((e) => e.key)
        .toList();

    return Column(
      children: [
        if (!feet)
          Row(
            children: [
              Expanded(
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton(
                    onPressed: () => setState(() {
                      profileOpen = !profileOpen;
                      yaw = profileOpen ? math.pi / 2 : .43;
                    }),
                    child: Text(profileOpen ? 'Close profile' : 'Side profile'),
                  ),
                ),
              ),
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
            onHorizontalDragStart: feet
                ? null
                : (_) => setState(() => turning = true),
            onHorizontalDragEnd: feet
                ? null
                : (_) => setState(() => turning = false),
            onHorizontalDragCancel: feet
                ? null
                : () => setState(() => turning = false),
            onHorizontalDragUpdate: feet
                ? null
                : (d) => setState(() => yaw += d.delta.dx * .018),
            child: RepaintBoundary(
              child: CustomPaint(
                key: const Key('fit-figure'),
                size: Size(
                  480,
                  feet
                      ? 205
                      : full
                      ? 392
                      : 322,
                ),
                painter: _Sketch(
                  mesh,
                  widget.point,
                  feet ? 0 : yaw,
                  full,
                  feet,
                  colors,
                  outside.contains(widget.point) ? null : widget.readout,
                  turning
                      ? 1.0
                      : MediaQuery.devicePixelRatioOf(context).clamp(1.5, 2.0),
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
                onPressed: () => setState(() {
                  yaw = 0;
                  profileOpen = false;
                }),
                child: const Text('Front'),
              ),
              TextButton(
                onPressed: () => setState(() {
                  yaw = math.pi / 2;
                  profileOpen = true;
                }),
                child: const Text('Side'),
              ),
              TextButton(
                onPressed: () => setState(() {
                  yaw = math.pi;
                  profileOpen = false;
                }),
                child: const Text('Back'),
              ),
              TextButton(
                onPressed: () => setState(() => full = true),
                child: const Text('Full body'),
              ),
              TextButton(
                onPressed: () => setState(() => full = false),
                child: const Text('Detail'),
              ),
            ],
          ),
        if (!feet && profileOpen) ...[
          Row(
            children: [
              const Expanded(
                child: Text(
                  'Seat profile',
                  style: TextStyle(fontWeight: FontWeight.w600),
                ),
              ),
              TextButton(
                onPressed: () => widget.onProfile(0),
                child: const Text('Reset profile'),
              ),
            ],
          ),
          Row(
            children: [
              const Text('Flatter'),
              Expanded(
                child: Slider(
                  key: const Key('seat-profile'),
                  min: -1,
                  max: 1,
                  divisions: 40,
                  value: widget.profile,
                  activeColor: colors.brightness == Brightness.dark
                      ? const Color(0xffffa354)
                      : const Color(0xffad420a),
                  semanticFormatterCallback: (v) => v == 0
                      ? 'Standard'
                      : v < 0
                      ? 'Flatter, ${(-v * 20).round()} of 20'
                      : 'Fuller, ${(v * 20).round()} of 20',
                  onChanged: widget.onProfile,
                ),
              ),
              const Text('Fuller'),
            ],
          ),
          const Text(
            'Adjust the side view only. Your measurements and store matches stay the same.',
          ),
        ],
        Text(
          outside.isNotEmpty
              ? '${outside.join(", ")} outside the drawing range. The original values are kept for size matching.'
              : feet
              ? 'Each foot uses its own length. Only entered values are used for size matching.'
              : 'Unset areas adapt to your measurements. Only values you enter are used for size matching.',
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
    this.readout,
    this.density,
  );
  final FitMesh mesh;
  final String point;
  final double yaw;
  final bool full, feet;
  final ColorScheme colors;
  final double density;
  final String? readout;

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
      size.height / 2 +
          (feet
                  ? footCenter - p.$3
                  : p.$2 - center + .09 * (p.$3 * c - p.$1 * s)) *
              scale,
    );
    double depth(Vertex3 p) => feet ? -p.$2 : p.$3 * c - p.$1 * s;
    final line = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;
    canvas.save();
    canvas.clipRect(Offset.zero & size);
    if (full && !feet && size.width >= 260) {
      final x = size.width * .075;
      for (int i = 0; i <= 40; i++) {
        final y = size.height * (.05 + .9 * i / 40);
        canvas.drawLine(
          Offset(x, y),
          Offset(x + (i % 5 == 0 ? 10 : 4), y),
          line
            ..color = ink.withValues(alpha: i % 5 == 0 ? .4 : .15)
            ..strokeWidth = .75,
        );
      }
    }
    if (full && !feet) {
      // Horizon references are attached to the same heights in all views.
      for (final y in [
        30.0,
        64.0,
        82.0,
        mesh['Left leg']![14].first.$2,
        bottom,
      ]) {
        final level = project((0, y, 0)).dy;
        canvas.drawLine(
          Offset(size.width * .12, level),
          Offset(size.width * .88, level),
          line
            ..color = ink.withValues(alpha: .1)
            ..strokeWidth = .65,
        );
      }
    }
    void stroke(List<Offset> pts, Color color, double weight) {
      if (pts.length < 2) return;
      canvas.drawPath(
        Path()..addPolygon(pts, false),
        line
          ..color = color
          ..strokeWidth = weight,
      );
    }

    drawFitStudy(
      canvas,
      size,
      mesh,
      project,
      depth,
      scale,
      point,
      colors,
      density,
    );
    Offset middle(Ring r) => (project(r.first) + project(r[r.length ~/ 2])) / 2;
    const accent = Color(0xffdc620e);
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
    }
    if (readout != null && full && !feet && size.width >= 258) {
      final anchor = switch (point) {
        'Upper arm' => arm![10],
        'Arm length' => arm![14],
        'Shoulder breadth' => arm![2],
        'Thigh' => mesh['Left leg']![6],
        'Inside leg' => mesh['Left leg']![14],
        'Hips' => mesh['Trunk']![26],
        'Waist' => mesh['Trunk']![18],
        _ => mesh['Trunk']![10],
      };
      final start = anchor.map(project).reduce((a, b) => a.dx > b.dx ? a : b);
      final text = TextPainter(
        text: TextSpan(
          text: readout,
          style: TextStyle(
            color: colors.brightness == Brightness.dark
                ? const Color(0xffffae70)
                : const Color(0xffa94100),
            fontFamily: 'serif',
            fontSize: 15,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      final end = Offset(size.width - text.width - 2, start.dy - 26);
      if (end.dx > start.dx + 12) {
        stroke(
          [start, Offset(end.dx - 12, end.dy), end - const Offset(3, 0)],
          accent,
          1,
        );
        canvas.drawCircle(start, 2.4, Paint()..color = accent);
        text.paint(canvas, end - Offset(0, text.height / 2));
      }
      text.dispose();
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_Sketch old) =>
      mesh != old.mesh ||
      point != old.point ||
      yaw != old.yaw ||
      full != old.full ||
      readout != old.readout ||
      density != old.density ||
      colors != old.colors;
}
