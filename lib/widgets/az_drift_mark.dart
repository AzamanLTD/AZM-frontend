// =============================================================================
// AZAMAN — THE DRIFTING MARK (loading and reload)
//
// The real three-tier arch mark (crown, middle, foundation) with the tiers
// floating past one another in a slow, smooth loop: each tier rises and sinks
// on the same gentle wave, a third of a turn apart, so the gaps between them
// open and close like a breath instead of the mark spinning.
//
// Tiers (plan U.4): Full drifts with the full wave; Lite drifts with a
// smaller, slower wave; Still, which is also reduced motion, is the settled
// mark with nothing moving. The loop never stops being a valid mark: at every
// moment all three tiers are drawn, in the order of the real logo.
// =============================================================================
import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'package:azaman/visual/az_tier.dart';
import 'package:azaman/widgets/seal/az_seal_painter.dart';

class AzDriftMark extends StatefulWidget {
  const AzDriftMark({
    super.key,
    required this.size,
    required this.color,
    required this.tier,
  });

  final double size;
  final Color color;
  final AzTier tier;

  /// One full loop.
  static const Duration fullLoop = Duration(milliseconds: 2400);
  static const Duration liteLoop = Duration(milliseconds: 3200);

  @override
  State<AzDriftMark> createState() => _AzDriftMarkState();
}

class _AzDriftMarkState extends State<AzDriftMark>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this);

  @override
  void initState() {
    super.initState();
    _sync();
  }

  @override
  void didUpdateWidget(AzDriftMark old) {
    super.didUpdateWidget(old);
    if (old.tier != widget.tier) _sync();
  }

  void _sync() {
    switch (widget.tier) {
      case AzTier.still:
        _c
          ..stop()
          ..value = 0;
      case AzTier.lite:
        _c.duration = AzDriftMark.liteLoop;
        _c.repeat();
      case AzTier.full:
        _c.duration = AzDriftMark.fullLoop;
        _c.repeat();
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final amplitude = switch (widget.tier) {
      AzTier.full => 1.0,
      AzTier.lite => 0.6,
      AzTier.still => 0.0,
    };
    return SizedBox.square(
      dimension: widget.size,
      child: RepaintBoundary(
        child: CustomPaint(
          painter: DriftMarkPainter(
            color: widget.color,
            phase: _c,
            amplitude: amplitude,
          ),
        ),
      ),
    );
  }
}

/// Paints the three tiers at [phase] (0..1 around the loop).
class DriftMarkPainter extends CustomPainter {
  DriftMarkPainter({
    required this.color,
    required this.phase,
    required this.amplitude,
  }) : super(repaint: phase);

  final Color color;
  final Animation<double> phase;

  /// 0 holds the mark still; 1 is the full drift.
  final double amplitude;

  static final List<Path> _tiers = [
    azPathFromSvg(kAzMarkCrownPath),
    azPathFromSvg(kAzMarkMiddlePath),
    azPathFromSvg(kAzMarkFoundationPath),
  ];

  /// How far a tier travels, in mark units (the mark is about 556 tall).
  static const double travel = 46;

  /// The offset of tier [i] at loop position [t]: one wave, a third of a turn
  /// apart per tier, so the tiers pass one another smoothly.
  static double offsetOf(int i, double t, double amplitude) =>
      math.sin(2 * math.pi * (t - i / 3)) * travel * amplitude;

  @override
  void paint(Canvas canvas, Size size) {
    const b = kAzMarkBounds;
    // Leave room for the drift so the tiers never leave the box.
    final pad = travel * amplitude;
    final s = math.min(
      size.width / b.width,
      size.height / (b.height + 2 * pad),
    );
    canvas.save();
    canvas.translate(
      (size.width - b.width * s) / 2 - b.left * s,
      (size.height - b.height * s) / 2 - b.top * s,
    );
    canvas.scale(s);
    for (var i = 0; i < _tiers.length; i++) {
      canvas.save();
      canvas.translate(0, offsetOf(i, phase.value, amplitude));
      canvas.drawPath(_tiers[i], Paint()..color = color);
      canvas.restore();
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(DriftMarkPainter old) =>
      old.color != color || old.amplitude != amplitude;
}
