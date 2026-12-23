import 'package:flutter/material.dart';

/// The origin is a viewing position only. Only deliberate edits set a value.
class FitRuler extends StatefulWidget {
  const FitRuler({
    super.key,
    required this.mm,
    required this.origin,
    required this.low,
    required this.high,
    required this.inches,
    required this.onChanged,
    required this.ink,
  });
  final int? mm;
  final int origin, low, high;
  final bool inches;
  final ValueChanged<int> onChanged;
  final Color ink;
  @override
  State<FitRuler> createState() => _FitRulerState();
}

class _FitRulerState extends State<FitRuler> {
  double drag = 0;
  int get center => widget.mm ?? widget.origin;
  void move(double n) =>
      widget.onChanged(n.round().clamp(widget.low, widget.high));
  @override
  Widget build(BuildContext context) {
    final unit = widget.inches ? 25.4 : 10.0;
    final interval = widget.inches
        ? 1.0
        : widget.origin < 500
        ? 2.0
        : 4.0;
    return LayoutBuilder(
      builder: (context, box) {
        final gap = box.maxWidth / (box.maxWidth >= 260 ? 6 : 4);
        final perPixel = interval * unit / gap;
        String describe(int mm) =>
            '${(mm.clamp(widget.low, widget.high) / unit).toStringAsFixed(widget.inches ? 2 : 1)} ${widget.inches ? 'inches' : 'cm'}';
        return Semantics(
          increasedValue: describe(center + 1),
          decreasedValue: describe(center - 1),
          slider: true,
          label: 'Measurement ruler',
          value: widget.mm == null
              ? 'Not set'
              : '${(center / unit).toStringAsFixed(widget.inches ? 2 : 1)} ${widget.inches ? 'inches' : 'cm'}',
          onIncrease: () => move(center + 1.0),
          onDecrease: () => move(center - 1.0),
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onHorizontalDragStart: (_) => drag = center.toDouble(),
            onHorizontalDragUpdate: (d) {
              drag = (drag - d.delta.dx * perPixel).clamp(
                widget.low.toDouble(),
                widget.high.toDouble(),
              );
              move(drag);
            },
            onTapUp: (d) => move(
              center + (d.localPosition.dx - box.maxWidth / 2) * perPixel,
            ),
            child: CustomPaint(
              size: Size(box.maxWidth, 65),
              painter: _Ticks(
                center / unit,
                widget.low / unit,
                widget.high / unit,
                interval,
                gap,
                Theme.of(context).colorScheme.onSurface,
                widget.ink,
                widget.mm != null,
              ),
            ),
          ),
        );
      },
    );
  }
}

class _Ticks extends CustomPainter {
  const _Ticks(
    this.value,
    this.min,
    this.max,
    this.interval,
    this.gap,
    this.ink,
    this.accent,
    this.set,
  );
  final double value, min, max, interval, gap;
  final Color ink, accent;
  final bool set;
  @override
  void paint(Canvas canvas, Size size) {
    final line = Paint();
    final center = size.width / 2;
    final step = interval / 8;
    for (
      int k = (value / step).floor() - 32;
      k <= (value / step).ceil() + 32;
      k++
    ) {
      final v = k * step, x = center + (v - value) * gap / interval;
      if (x < 0 || x > size.width || v < min || v > max) continue;
      final major = k % 8 == 0;
      canvas.drawLine(
        Offset(
          x,
          major
              ? 13
              : k % 4 == 0
              ? 17
              : 20,
        ),
        Offset(x, 27),
        line
          ..color = ink.withValues(alpha: major ? .84 : .45)
          ..strokeWidth = major ? 1 : .7,
      );
      if (major) {
        final text = TextPainter(
          text: TextSpan(
            text: v.round().toString(),
            style: TextStyle(fontFamily: 'serif', color: ink, fontSize: 13),
          ),
          textDirection: TextDirection.ltr,
        )..layout();
        if (x >= text.width / 2 && x <= size.width - text.width / 2) {
          text.paint(canvas, Offset(x - text.width / 2, 34));
        }
        text.dispose();
      }
    }
    canvas.drawLine(
      Offset(center, 4),
      Offset(center, 32),
      line
        ..color = accent
        ..strokeWidth = 2,
    );
    canvas.drawCircle(
      Offset(center, 21),
      3,
      line..style = set ? PaintingStyle.fill : PaintingStyle.stroke,
    );
  }

  @override
  bool shouldRepaint(_Ticks old) =>
      value != old.value ||
      min != old.min ||
      max != old.max ||
      interval != old.interval ||
      ink != old.ink ||
      accent != old.accent ||
      set != old.set ||
      gap != old.gap;
}
