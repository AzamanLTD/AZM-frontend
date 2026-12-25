// =============================================================================
// AZ PAPER
//
// A sheet of paper for things people know as paper: an invoice now, receipts
// next. It has a faint grain, the soft folds of a letter, and edges that say
// something: a cut edge, a dotted line to tear along, or the ragged edge left
// when the slip is gone.
//
// Paper stays paper at night. It is dimmed, not turned black, so its colours
// come from [AzPaperTone] and never from the app theme.
//
// Everything is drawn once and kept in its own layer. With "reduce effects" on,
// or high contrast, the grain, folds and shadow are left out and the words are
// the same.
// =============================================================================

import 'dart:math' as math;

import 'package:flutter/material.dart';

/// The colours of the sheet and of the print on it.
@immutable
class AzPaperTone {
  const AzPaperTone._({
    required this.sheet,
    required this.ink,
    required this.soft,
    required this.rule,
    required this.paid,
    required this.cancelled,
  });

  static const AzPaperTone day = AzPaperTone._(
    sheet: Color(0xFFFBF8F1),
    ink: Color(0xFF1D1F22),
    soft: Color(0xFF66645E),
    rule: Color(0xFFD9D3C6),
    paid: Color(0xFF1C7A4C),
    cancelled: Color(0xFFA5352B),
  );

  static const AzPaperTone night = AzPaperTone._(
    sheet: Color(0xFFD8D2C5),
    ink: Color(0xFF17191B),
    soft: Color(0xFF4B4842),
    rule: Color(0xFFB9B2A2),
    paid: Color(0xFF0F5733),
    cancelled: Color(0xFF842219),
  );

  static AzPaperTone of({required bool dark}) => dark ? night : day;

  final Color sheet;
  final Color ink;

  /// Labels and small print. Readable on [sheet], not decoration.
  final Color soft;
  final Color rule;

  /// Stamp inks.
  final Color paid;
  final Color cancelled;

  /// [colour] as print on this sheet: darkened until words in it can be read.
  Color print(Color colour) {
    var hsl = HSLColor.fromColor(colour.withValues(alpha: 1));
    while (hsl.lightness > 0.04 && _contrast(hsl.toColor(), sheet) < 4.5) {
      hsl = hsl.withLightness(math.max(0, hsl.lightness - 0.03));
    }
    return hsl.toColor();
  }

  static double _contrast(Color a, Color b) {
    final x = a.computeLuminance() + 0.05;
    final y = b.computeLuminance() + 0.05;
    return x > y ? x / y : y / x;
  }
}

/// How one end of a sheet is finished.
enum AzPaperEdge {
  /// Cut straight, with barely rounded corners.
  cut,

  /// The dotted line where a slip tears off, a half-round notch at each side.
  tearLine,

  /// The ragged edge left after a slip was torn off.
  torn,
}

class AzPaper extends StatelessWidget {
  const AzPaper({
    super.key,
    required this.tone,
    required this.child,
    this.top = AzPaperEdge.cut,
    this.bottom = AzPaperEdge.cut,
    this.folds = const [],
    this.plain = false,
    this.padding = const EdgeInsets.all(20),
  }) : assert(top != AzPaperEdge.torn, 'only the lower edge is torn');

  final AzPaperTone tone;
  final AzPaperEdge top;
  final AzPaperEdge bottom;

  /// Where the letter was folded, as shares of its height.
  final List<double> folds;

  /// No grain, folds or shadow.
  final bool plain;
  final EdgeInsets padding;
  final Widget child;

  @override
  Widget build(BuildContext context) => CustomPaint(
    painter: AzPaperPainter(
      tone: tone,
      top: top,
      bottom: bottom,
      folds: folds,
      plain: plain || MediaQuery.highContrastOf(context),
    ),
    isComplex: true,
    child: Padding(
      padding: bottom == AzPaperEdge.torn
          ? padding + const EdgeInsets.only(bottom: 12)
          : padding,
      child: child,
    ),
  );
}

class AzPaperPainter extends CustomPainter {
  const AzPaperPainter({
    required this.tone,
    required this.top,
    required this.bottom,
    required this.folds,
    required this.plain,
  });

  final AzPaperTone tone;
  final AzPaperEdge top;
  final AzPaperEdge bottom;
  final List<double> folds;
  final bool plain;

  static const double _corner = 5;
  static const double _notch = 8;

  /// The outline of the sheet.
  Path outline(Size size) {
    final w = size.width, h = size.height;
    final path = Path();
    if (top == AzPaperEdge.tearLine) {
      path
        ..moveTo(0, _notch)
        ..arcToPoint(
          const Offset(_notch, 0),
          radius: const Radius.circular(_notch),
          clockwise: false,
        )
        ..lineTo(w - _notch, 0)
        ..arcToPoint(
          Offset(w, _notch),
          radius: const Radius.circular(_notch),
          clockwise: false,
        );
    } else {
      path
        ..moveTo(0, _corner)
        ..arcToPoint(
          const Offset(_corner, 0),
          radius: const Radius.circular(_corner),
        )
        ..lineTo(w - _corner, 0)
        ..arcToPoint(
          Offset(w, _corner),
          radius: const Radius.circular(_corner),
        );
    }
    switch (bottom) {
      case AzPaperEdge.tearLine:
        path
          ..lineTo(w, h)
          ..lineTo(0, h);
      case AzPaperEdge.cut:
        path
          ..lineTo(w, h - _corner)
          ..arcToPoint(
            Offset(w - _corner, h),
            radius: const Radius.circular(_corner),
          )
          ..lineTo(_corner, h)
          ..arcToPoint(
            Offset(0, h - _corner),
            radius: const Radius.circular(_corner),
          );
      case AzPaperEdge.torn:
        // The same tear every time, so the page never flickers.
        final rng = math.Random(11);
        final teeth = math.max(8, (w / 8).round());
        for (var i = teeth; i >= 0; i--) {
          final deep = i.isOdd
              ? 0.5 + rng.nextDouble() * 3
              : 4.5 + rng.nextDouble() * 4.5;
          path.lineTo(w * i / teeth, h - deep);
        }
    }
    return path..close();
  }

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final sheet = outline(size);
    if (!plain) {
      canvas
        ..drawPath(
          sheet.shift(const Offset(0, 9)),
          Paint()
            ..color = const Color(0x24141916)
            ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 11),
        )
        ..drawPath(
          sheet.shift(const Offset(0, 1)),
          Paint()
            ..color = const Color(0x2E141916)
            ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 1),
        );
    }
    canvas.drawPath(sheet, Paint()..color = tone.sheet);
    if (!plain) {
      canvas
        ..save()
        ..clipPath(sheet);
      _grain(canvas, size);
      for (final at in folds) {
        _fold(canvas, size, size.height * at);
      }
      canvas.restore();
    }
    if (top == AzPaperEdge.tearLine) {
      final dot = Paint()..color = Color.lerp(tone.rule, tone.soft, 0.45)!;
      for (var x = 14.0; x <= size.width - 14; x += 5) {
        canvas.drawCircle(Offset(x, 1), 1, dot);
      }
    }
  }

  /// Short fibres, a few for every square of paper, the same on every paint.
  void _grain(Canvas canvas, Size size) {
    final rng = math.Random(5);
    final count = (size.width * size.height / 620).round();
    final light = Path(), dark = Path();
    for (var i = 0; i < count; i++) {
      final x = rng.nextDouble() * size.width;
      final y = rng.nextDouble() * size.height;
      final turn = rng.nextDouble() * math.pi;
      final long = 2 + rng.nextDouble() * 6;
      (i.isEven ? dark : light)
        ..moveTo(x, y)
        ..relativeLineTo(math.cos(turn) * long, math.sin(turn) * long * 0.6);
    }
    final pen = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.7
      ..strokeCap = StrokeCap.round;
    canvas
      ..drawPath(dark, pen..color = const Color(0x1A6E5C3C))
      ..drawPath(light, pen..color = const Color(0x4DFFFFFF));
  }

  void _fold(Canvas canvas, Size size, double y) {
    void side(double from, double to, Color near) => canvas.drawRect(
      Rect.fromLTRB(0, math.min(from, to), size.width, math.max(from, to)),
      Paint()
        ..shader =
            LinearGradient(
              begin: from < to ? Alignment.topCenter : Alignment.bottomCenter,
              end: from < to ? Alignment.bottomCenter : Alignment.topCenter,
              colors: [near, near.withValues(alpha: 0)],
            ).createShader(
              Rect.fromLTRB(
                0,
                math.min(from, to),
                size.width,
                math.max(from, to),
              ),
            ),
    );
    side(y, y - 13, const Color(0x14463C28));
    side(
      y,
      y + 11,
      tone == AzPaperTone.night
          ? const Color(0x40FFFFFF)
          : const Color(0xB3FFFFFF),
    );
  }

  @override
  bool shouldRepaint(AzPaperPainter old) =>
      old.tone != tone ||
      old.top != top ||
      old.bottom != bottom ||
      old.plain != plain ||
      old.folds.length != folds.length;
}
