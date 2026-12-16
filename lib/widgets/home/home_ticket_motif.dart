// =============================================================================
// AZAMAN — REMINDER TICKET MOTIFS
//
// A quiet line-work motif on the upper part of each reminder ticket, one per
// kind of reminder, so the deck reads as a set of distinct tickets instead of
// plain slabs. Original, geometric and calm:
//
//   SUSU         concentric arcs, a circle of people closing
//   BILLS        ledger rules, shortening as they fall
//   REQUEST      two long, curved swoops, a hand reaching across
//   ORDER        a soft grid of dots that thins outward
//   RIDE         a winding dashed road
//   STAY         a row of arched windows
//   MARKETPLACE  an awning of scallops
//   anything else  gentle waves
//
// Rules: drawn only on the upper tone of the ticket and thinned to nothing by
// 60% of its height; lines at a whisper (at most [kTicketMotifMaxAlpha]) so the
// ticket text keeps its contrast (lines are the opposite of the text ink); no glow; nothing animates, so it is the same
// in Full, Lite and Still and under reduced motion; one CustomPainter inside a
// RepaintBoundary, a few dozen strokes, no shaders and no blur.
// =============================================================================

import 'dart:math' as math;

import 'package:flutter/material.dart';

enum TicketMotif { rings, ledger, swoops, dots, road, arches, scallops, waves }

/// The strongest the motif ever gets, as line opacity.
const double kTicketMotifMaxAlpha = 0.20;

/// The line colour: the OPPOSITE of the text ink (white lines on the light
/// tickets, black on the dark ones), so a line can only raise the contrast the
/// text already has against its ground, never lower it.
Color ticketMotifLine(bool isDark) =>
    isDark ? const Color(0xFF000000) : const Color(0xFFFFFFFF);

/// The motif for a reminder, by its eyebrow word.
TicketMotif ticketMotifFor(String eyebrow) {
  switch (eyebrow.toUpperCase()) {
    case 'SUSU':
      return TicketMotif.rings;
    case 'BILLS':
      return TicketMotif.ledger;
    case 'REQUEST':
      return TicketMotif.swoops;
    case 'ORDER':
      return TicketMotif.dots;
    case 'RIDE':
      return TicketMotif.road;
    case 'STAY':
      return TicketMotif.arches;
    case 'MARKETPLACE':
      return TicketMotif.scallops;
    default:
      return TicketMotif.waves;
  }
}

/// The motif layer: paints behind the ticket's content. It fills a tight box
/// (place it in a `Stack(fit: StackFit.expand)`).
class HomeTicketMotifLayer extends StatelessWidget {
  const HomeTicketMotifLayer({
    super.key,
    required this.motif,
    required this.ink,
  });

  final TicketMotif motif;
  final Color ink;

  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: RepaintBoundary(
      child: CustomPaint(painter: HomeTicketMotifPainter(motif, ink)),
    ),
  );
}

class HomeTicketMotifPainter extends CustomPainter {
  const HomeTicketMotifPainter(this.motif, this.ink);

  final TicketMotif motif;
  final Color ink;

  /// Opacity at depth [y]: full strength at the top edge, nothing from 60% of
  /// the height down.
  double _alphaAt(double y, double h) {
    final t = (y / (h * 0.6)).clamp(0.0, 1.0);
    final eased = 1 - t * t * (3 - 2 * t);
    return kTicketMotifMaxAlpha * eased;
  }

  Paint _stroke(double alpha, [double width = 1.4]) => Paint()
    ..style = PaintingStyle.stroke
    ..strokeCap = StrokeCap.round
    ..strokeWidth = width
    ..color = ink.withValues(alpha: alpha);

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    canvas.save();
    canvas.clipRect(Offset.zero & size);
    switch (motif) {
      case TicketMotif.rings:
        _rings(canvas, size);
      case TicketMotif.ledger:
        _ledger(canvas, size);
      case TicketMotif.swoops:
        _swoops(canvas, size);
      case TicketMotif.dots:
        _dots(canvas, size);
      case TicketMotif.road:
        _road(canvas, size);
      case TicketMotif.arches:
        _arches(canvas, size);
      case TicketMotif.scallops:
        _scallops(canvas, size);
      case TicketMotif.waves:
        _waves(canvas, size);
    }
    canvas.restore();
  }

  void _rings(Canvas canvas, Size s) {
    final c = Offset(s.width * 0.88, -s.height * 0.1);
    for (var r = 26.0; r <= 150; r += 17) {
      final y = c.dy + r * 0.85;
      canvas.drawCircle(c, r, _stroke(_alphaAt(y, s.height)));
    }
  }

  void _ledger(Canvas canvas, Size s) {
    var y = 9.0;
    var len = s.width * 0.46;
    var i = 0;
    while (y < s.height * 0.6) {
      final a = _alphaAt(y, s.height);
      canvas.drawLine(
        Offset(s.width - 18 - len, y),
        Offset(s.width - 18, y),
        _stroke(a),
      );
      canvas.drawCircle(
        Offset(s.width - 18 - len - 8, y),
        1.4,
        Paint()..color = ink.withValues(alpha: a),
      );
      y += 11;
      len *= i.isEven ? 0.82 : 0.9;
      i++;
    }
  }

  void _swoops(Canvas canvas, Size s) {
    for (var k = 0; k < 2; k++) {
      final y0 = 10.0 + k * 14;
      final path = Path()
        ..moveTo(s.width * 0.34, y0 + 26)
        ..cubicTo(
          s.width * 0.52,
          y0 - 6,
          s.width * 0.7,
          y0 + 40,
          s.width + 10,
          y0 + 4,
        );
      canvas.drawPath(path, _stroke(_alphaAt(y0 + 10, s.height), 1.6));
    }
  }

  void _dots(Canvas canvas, Size s) {
    const step = 11.0;
    final origin = Offset(s.width - 16, 10);
    for (var row = 0; row < 6; row++) {
      for (var col = 0; col < 14; col++) {
        final p = origin + Offset(-col * step, row * step);
        // Thin outward: a dot fades with its distance from the corner.
        final d = (p - origin).distance;
        final fade = (1 - d / 130).clamp(0.0, 1.0);
        final a = _alphaAt(p.dy, s.height) * fade;
        if (a <= 0.004) continue;
        canvas.drawCircle(p, 1.6, Paint()..color = ink.withValues(alpha: a));
      }
    }
  }

  void _road(Canvas canvas, Size s) {
    final path = Path()..moveTo(-10, s.height * 0.34);
    for (var x = 0.0; x < s.width + 40; x += 60) {
      path.cubicTo(
        x + 15,
        s.height * 0.05,
        x + 40,
        s.height * 0.5,
        x + 60,
        s.height * 0.22,
      );
    }
    for (final metric in path.computeMetrics()) {
      var d = 0.0;
      while (d < metric.length) {
        final seg = metric.extractPath(d, math.min(d + 9, metric.length));
        final mid = metric.getTangentForOffset(d + 4)?.position ?? Offset.zero;
        canvas.drawPath(seg, _stroke(_alphaAt(mid.dy, s.height), 1.8));
        d += 17;
      }
    }
  }

  void _arches(Canvas canvas, Size s) {
    const w = 15.0;
    const h = 22.0;
    var x = s.width - 22.0;
    for (var i = 0; i < 7; i++) {
      final top = 8.0 + (i.isOdd ? 6 : 0);
      final a = _alphaAt(top + h / 2, s.height) * (1 - i * 0.1);
      final p = Path()
        ..moveTo(x - w, top + h)
        ..lineTo(x - w, top + w / 2)
        ..arcToPoint(
          Offset(x, top + w / 2),
          radius: const Radius.circular(w / 2),
          clockwise: true,
        )
        ..lineTo(x, top + h);
      canvas.drawPath(p, _stroke(a));
      x -= w + 9;
    }
  }

  void _scallops(Canvas canvas, Size s) {
    const r = 13.0;
    for (var row = 0; row < 2; row++) {
      final y = 4.0 + row * 12;
      final a = _alphaAt(y + r, s.height) * (1 - row * 0.35);
      var x = (row.isOdd ? r : 0.0) + s.width * 0.3;
      while (x < s.width + r) {
        canvas.drawArc(
          Rect.fromCircle(center: Offset(x, y), radius: r),
          0,
          math.pi,
          false,
          _stroke(a),
        );
        x += r * 2;
      }
    }
  }

  void _waves(Canvas canvas, Size s) {
    for (var k = 0; k < 4; k++) {
      final y0 = 8.0 + k * 11;
      final path = Path()..moveTo(s.width * 0.4, y0);
      for (var x = s.width * 0.4; x < s.width + 20; x += 36) {
        path.relativeCubicTo(9, -7, 18, 7, 36, 0);
      }
      canvas.drawPath(path, _stroke(_alphaAt(y0, s.height)));
    }
  }

  @override
  bool shouldRepaint(HomeTicketMotifPainter old) =>
      old.motif != motif || old.ink != ink;
}
