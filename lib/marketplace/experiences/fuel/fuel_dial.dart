// =============================================================================
// FUEL: the amount dial.
//
// A 270 degree dial you drag around (or tap, or step with the buttons beside
// it). The cedi amount is the big number; the litres it buys at the chosen
// grade sits under it. Moving the knob snaps to whole cedis in steps of
// [step]. The dial is also a slider for screen readers (increase and decrease
// actions). The arc takes the colour of the chosen grade.
//
// The litres line is an estimate and says so; it shows "— L" when the price is
// unknown. The dial never shows an amount it did not set.
// =============================================================================

import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'package:azaman/utils/az_money.dart';

const double _startAngle = math.pi * .75; // 135 degrees, bottom left
const double _sweep = math.pi * 1.5; // 270 degrees

class FuelAmountDial extends StatelessWidget {
  const FuelAmountDial({
    super.key,
    required this.value,
    required this.min,
    required this.max,
    required this.step,
    required this.color,
    required this.litresText,
    required this.onChanged,
  });

  final double value;
  final double min;
  final double max;
  final double step;
  final Color color;
  final String litresText;
  final ValueChanged<double> onChanged;

  double _snap(double v) {
    final snapped = (v / step).round() * step;
    return snapped.clamp(min, max).toDouble();
  }

  void _set(double v) {
    final next = _snap(v);
    if (next != value) {
      HapticFeedback.selectionClick();
      onChanged(next);
    }
  }

  void _fromPoint(Offset p, Size size) {
    final c = size.center(Offset.zero);
    var a = math.atan2(p.dy - c.dy, p.dx - c.dx) - _startAngle;
    while (a < 0) {
      a += math.pi * 2;
    }
    while (a >= math.pi * 2) {
      a -= math.pi * 2;
    }
    double f;
    if (a <= _sweep) {
      f = a / _sweep;
    } else {
      // The gap at the bottom: stick to the nearer end so the knob never jumps
      // across the dial.
      f = (a - _sweep) < (math.pi * 2 - _sweep) / 2 ? 1 : 0;
    }
    _set(min + (max - min) * f);
  }

  @override
  Widget build(BuildContext context) {
    final f = ((value - min) / (max - min)).clamp(0.0, 1.0);
    return LayoutBuilder(
      builder: (context, box) {
        final side = math.min(box.maxWidth, 262.0);
        final size = Size.square(side);
        return Center(
          child: Semantics(
            slider: true,
            label: 'Amount in cedis',
            value: AzMoney.ghs(value),
            increasedValue: AzMoney.ghs(math.min(value + step, max)),
            decreasedValue: AzMoney.ghs(math.max(value - step, min)),
            onIncrease: () => _set(value + step),
            onDecrease: () => _set(value - step),
            child: GestureDetector(
              key: const ValueKey('fuel-dial'),
              onPanStart: (d) => _fromPoint(d.localPosition, size),
              onPanUpdate: (d) => _fromPoint(d.localPosition, size),
              onTapDown: (d) => _fromPoint(d.localPosition, size),
              child: SizedBox.fromSize(
                size: size,
                child: CustomPaint(
                  painter: _DialPainter(fraction: f, color: color),
                  child: Center(
                    child: ExcludeSemantics(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            AzMoney.ghsSymbol,
                            style: TextStyle(
                              color: Colors.white.withValues(alpha: .7),
                              fontSize: 15,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          Text(
                            AzMoney.amount(value, decimals: 0),
                            key: const ValueKey('fuel-dial-amount'),
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 58,
                              fontWeight: FontWeight.w700,
                              letterSpacing: -2,
                              height: 1.0,
                              fontFeatures: [FontFeature.tabularFigures()],
                            ),
                          ),
                          const SizedBox(height: 6),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 5,
                            ),
                            decoration: ShapeDecoration(
                              color: Colors.white.withValues(alpha: .12),
                              shape: const StadiumBorder(),
                            ),
                            child: Text(
                              '≈ $litresText',
                              key: const ValueKey('fuel-dial-litres'),
                              style: TextStyle(
                                color: color,
                                fontSize: 15,
                                fontWeight: FontWeight.w700,
                                fontFeatures: const [
                                  FontFeature.tabularFigures(),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

class _DialPainter extends CustomPainter {
  const _DialPainter({required this.fraction, required this.color});
  final double fraction;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    const stroke = 20.0;
    final radius = size.width / 2 - stroke / 2 - 10;
    final rect = Rect.fromCircle(center: c, radius: radius);
    // Tick marks outside the track.
    final tick = Paint()
      ..strokeCap = StrokeCap.round
      ..strokeWidth = 1.6;
    const n = 45;
    for (var i = 0; i <= n; i++) {
      final a = _startAngle + _sweep * i / n;
      final major = i % 5 == 0;
      final r0 = radius + stroke / 2 + 4;
      final r1 = r0 + (major ? 6 : 3);
      tick.color = Colors.white.withValues(alpha: i / n <= fraction ? .65 : .2);
      canvas.drawLine(
        c + Offset(math.cos(a), math.sin(a)) * r0,
        c + Offset(math.cos(a), math.sin(a)) * r1,
        tick,
      );
    }
    // Track.
    canvas.drawArc(
      rect,
      _startAngle,
      _sweep,
      false,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = stroke
        ..strokeCap = StrokeCap.round
        ..color = Colors.black.withValues(alpha: .28),
    );
    // Value.
    if (fraction > 0) {
      canvas.drawArc(
        rect,
        _startAngle,
        _sweep * fraction,
        false,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = stroke
          ..strokeCap = StrokeCap.round
          ..color = color,
      );
    }
    // Knob.
    final a = _startAngle + _sweep * fraction;
    final k = c + Offset(math.cos(a), math.sin(a)) * radius;
    canvas.drawCircle(
      k + const Offset(0, 2),
      stroke * .78,
      Paint()..color = Colors.black.withValues(alpha: .28),
    );
    canvas.drawCircle(k, stroke * .78, Paint()..color = Colors.white);
    canvas.drawCircle(k, stroke * .26, Paint()..color = color);
  }

  @override
  bool shouldRepaint(_DialPainter old) =>
      old.fraction != fraction || old.color != color;
}
