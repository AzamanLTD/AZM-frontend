import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_drawing/path_drawing.dart';

import 'package:azaman/models/kitchen_state.dart';
import 'package:azaman/theme/az_motion.dart';
import 'package:azaman/visual/az_tier.dart';

enum KitchenScene { slip, bell, pan, lid, served }

/// Illustrate the least advanced outstanding course. A ticket sent to the
/// kitchen rings the bell. Only an explicit PREPARING event starts the pan.
KitchenScene? kitchenSceneFor(List<KitchenState?> states) {
  if (states.contains(KitchenState.awaitingConfirmation) ||
      states.contains(KitchenState.held)) {
    return KitchenScene.slip;
  }
  if (states.contains(KitchenState.sent)) return KitchenScene.bell;
  if (states.contains(KitchenState.preparing)) return KitchenScene.pan;
  if (states.contains(KitchenState.ready)) return KitchenScene.lid;
  if (states.isNotEmpty && states.every((s) => s == KitchenState.served)) {
    return KitchenScene.served;
  }
  return null;
}

class KitchenArt extends StatelessWidget {
  const KitchenArt({super.key, required this.scene});
  final KitchenScene scene;

  @override
  Widget build(BuildContext context) {
    if (!AzMotion.of(context).travel ||
        context
                .getElementForInheritedWidgetOfExactType<
                  UncontrolledProviderScope
                >() ==
            null) {
      return KitchenArtFrame(scene: scene, tier: AzTier.still);
    }
    return AzTierBuilder(
      builder: (_, tier) => KitchenArtFrame(scene: scene, tier: tier),
    );
  }
}

/// Play once in Lite, twice in Full. A bill can stay open throughout the
/// meal, so the still frame carries the same meaning without a running ticker.
class KitchenArtFrame extends StatelessWidget {
  const KitchenArtFrame({super.key, required this.scene, required this.tier});
  final KitchenScene scene;
  final AzTier tier;

  @override
  Widget build(BuildContext context) {
    final cycles = tier == AzTier.full && scene != KitchenScene.served ? 2 : 1;
    final ms = switch (scene) {
      KitchenScene.slip => 1800,
      KitchenScene.bell => 2100,
      KitchenScene.pan => 1650,
      KitchenScene.lid => 2600,
      KitchenScene.served => 520,
    };
    Widget frame(double t) => CustomPaint(
      size: const Size(156, 90),
      painter: _KitchenPainter(scene, t),
    );
    return RepaintBoundary(
      key: ValueKey('kitchen-art-${scene.name}'),
      child: tier == AzTier.still || !AzMotion.of(context).travel
          ? frame(1)
          : TweenAnimationBuilder<double>(
              key: ValueKey(tier),
              tween: Tween(begin: 0.0, end: cycles.toDouble()),
              duration: Duration(milliseconds: cycles * ms),
              builder: (_, value, _) => frame(value >= cycles ? 1 : value % 1),
            ),
    );
  }
}

class _KitchenPainter extends CustomPainter {
  const _KitchenPainter(this.scene, this.t);
  final KitchenScene scene;
  final double t;

  // The path set is fixed and contains no server or user input.
  static final _paths = <String, Path>{};

  double _between(double a, double b) =>
      Curves.easeInOut.transform(((t - a) / (b - a)).clamp(0.0, 1.0));

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / 232, size.height / 134);
    final paint = Paint()
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    void path(String d, int rgb, [double width = 0]) {
      paint
        ..color = Color(rgb)
        ..style = width == 0 ? PaintingStyle.fill : PaintingStyle.stroke
        ..strokeWidth = width;
      canvas.drawPath(_paths.putIfAbsent(d, () => parseSvgPathData(d)), paint);
    }

    void pivot(double x, double y, double angle) {
      canvas.translate(x, y);
      canvas.rotate(angle * math.pi / 180);
      canvas.translate(-x, -y);
    }

    void tray() {
      path('M47 102h140q-5 13-22 13H69q-17 0-22-13', 0xff222959);
      path('M54 103Q117 96 180 103', 0xffe3ad4f, 4);
    }

    canvas.drawOval(
      const Rect.fromLTWH(36, 111, 158, 12),
      paint..color = const Color(0x18442416),
    );
    switch (scene) {
      case KitchenScene.slip:
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            const Rect.fromLTWH(64, 27, 104, 31),
            const Radius.circular(12),
          ),
          paint..color = const Color(0xff232949),
        );
        path('M78 42h76', 0xff0d1536, 10);
        canvas.translate(0, 42);
        canvas.scale(
          1,
          .05 +
              .4 * _between(0, .18) +
              .15 * _between(.18, .38) +
              .4 * _between(.38, .6),
        );
        canvas.translate(0, -42);
        const paper = 'M80 42H152V108l-12-5-12 5-12-5-12 5-12-5-12 5Z';
        path(paper, 0xfffffef7);
        path(paper, 0xffdfcaac, 1.5);
        path('M94 58h43m-43 11h28m-28 11h39', 0xff414664, 4);
      case KitchenScene.bell:
        pivot(
          116,
          100,
          -8 * _between(0, .08) +
              14 * _between(.08, .16) -
              10 * _between(.16, .24) +
              4 * _between(.24, .32),
        );
        path('M64 99A52 51 0 0 1 168 99Z', 0xffefae49);
        path('M78 84Q85 62 105 60', 0xfffff2bd, 8);
        path('M116 46V35m-9 0h18', 0xff243056, 8);
        path('M55 99H177', 0xff263054, 10);
        canvas.translate(0, -6 * math.sin(t * math.pi));
        path(
          'M71 48l-12-12M60 65l-16-4M158 48l12-12M170 65l16-4',
          0xffdc913b,
          4,
        );
      case KitchenScene.pan:
        canvas.save();
        canvas.translate(0, 5 * math.sin(t * math.pi * 4));
        path(
          'M75 114q-6-12 5-21l8 15 10-16 12 16 10-16 8 16 9-15q7 11 1 21Z',
          0xfff4a13b,
        );
        canvas.restore();
        final a = _between(0, .15) - _between(.15, .29);
        final b = _between(.15, .29) - _between(.29, .50);
        final c = _between(.29, .50) - _between(.50, .8);
        canvas.save();
        canvas.translate(9 * a - 8 * b + c, 6 * a - 3 * b + 4 * c);
        pivot(157, 70, -4 * a + 11 * b - 3 * c);
        path('M39 71H161Q151 99 125 99H78Q50 99 39 71Z', 0xff202948);
        path('M43 73H158L213 52', 0xff47332b, 9);
        path('M42 71H158', 0xff666982, 5);
        path('M178 62l35-13', 0xffcc8842, 10);
        canvas.restore();
        final launch = _between(.17, .29) - _between(.29, .43);
        final peak = _between(.29, .43) - _between(.43, .61);
        final land = _between(.43, .61) - _between(.61, .72);
        canvas.translate(
          -17 * launch - 3 * peak + 7 * land,
          -29 * launch - 48 * peak - 18 * land,
        );
        pivot(100, 66, -29 * launch + 5 * peak + 14 * land);
        path('M64 66l10-8 9 9-10 5Z', 0xffda5735);
        path('M91 58Q112 47 114 63Q103 72 91 58', 0xff6ba353);
        path('M123 66h8', 0xfff3ad36, 9);
        path('M87 68h.1', 0xffeab449, 10);
        path('M54 64l7 4m73-10l7-5', 0xff55834c, 5);
      case KitchenScene.lid:
        tray();
        final lift = _between(0, .45) - _between(.65, 1);
        canvas.save();
        canvas.translate(0, -7 * lift);
        pivot(160, 92, 6 * lift);
        path('M57 96A59 53 0 0 1 175 96', 0xffefaf42);
        path('M72 83Q78 62 105 56', 0xffffedb9, 7);
        path('M116 36h.1', 0xffcb8639, 16);
        canvas.restore();
        canvas.translate(0, -8 * lift);
        path('M88 55q-8-8 1-18t0-16M143 55q-6-8 1-17t0-16', 0xffb78b53, 3.5);
      case KitchenScene.served:
        tray();
        path('M65 99Q83 45 159 99', 0xffe89943);
        path('M80 86l13-6m19 8l8-6m15 9l7-4', 0xffc45030, 6);
        path('M98 76q-12-11-21-6 9 14 21 6', 0xff5a964b);
        canvas.translate(146, 53);
        canvas.scale(.65 + .35 * Curves.easeOutBack.transform(t));
        canvas.drawCircle(
          Offset.zero,
          24,
          paint..color = const Color(0xff27664f),
        );
        path('M-12 -1l9 9 16-17', 0xffffffff, 5);
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_KitchenPainter oldDelegate) =>
      oldDelegate.scene != scene || oldDelegate.t != t;
}
