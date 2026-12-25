// =============================================================================
// AZAMAN — WORDS THAT STAY WHOLE WHEN TEXT IS LARGE
//
// At 200% a title set for one line ends in "Loyal…", and a figure breaks in
// the middle: "GH₵ 1,94 / 0.00". This keeps the largest size at which the
// words are whole. It gives up size before it gives up words, and it never
// goes below the size the design uses for ordinary text, so large text is
// never smaller than normal text.
//
//  * At ordinary text size it is a plain [Text]: nothing changes.
//  * One line first, while that keeps at least 1.3 times the design size.
//  * Then up to [largeLines] lines, with no word broken across lines.
//
// It measures its width, so it cannot stand inside an IntrinsicWidth or
// IntrinsicHeight.
// =============================================================================

import 'dart:math' as math;

import 'package:flutter/widgets.dart';

/// Above this scale the text has grown enough to need fitting.
const double _kOrdinaryScale = 1.05;

/// One line is worth keeping while the text is still at least this large.
const double _kOneLineFloor = 1.3;

class AzFitText extends StatelessWidget {
  const AzFitText(
    this.text, {
    super.key,
    this.style,
    this.textAlign,
    this.maxLines = 1,
    this.largeLines = 2,
    this.semanticsLabel,
  });

  final String text;
  final TextStyle? style;
  final TextAlign? textAlign;

  /// Lines at ordinary text size.
  final int maxLines;

  /// Lines at large text size. Use 1 for a figure.
  final int largeLines;

  final String? semanticsLabel;

  @override
  Widget build(BuildContext context) {
    final resolved = DefaultTextStyle.of(context).style.merge(style);
    final size = resolved.fontSize ?? 14;
    final scale = MediaQuery.textScalerOf(context).scale(size) / size;
    Widget words({TextScaler? scaler, required int lines}) => Text(
      text,
      style: style,
      textAlign: textAlign,
      textScaler: scaler,
      maxLines: lines,
      overflow: TextOverflow.ellipsis,
      semanticsLabel: semanticsLabel,
    );
    if (scale <= _kOrdinaryScale) return words(lines: maxLines);
    return LayoutBuilder(
      builder: (context, box) {
        final lines = math.max(maxLines, largeLines);
        final fitted = fittedTextScale(
          text: text,
          style: resolved,
          maxWidth: box.maxWidth,
          scale: scale,
          lines: lines,
          textDirection: Directionality.of(context),
        );
        return words(scaler: TextScaler.linear(fitted), lines: lines);
      },
    );
  }
}

/// The largest scale, at most [scale] and at least 1, at which [text] keeps
/// its words whole within [lines] lines of [maxWidth].
double fittedTextScale({
  required String text,
  required TextStyle style,
  required double maxWidth,
  required double scale,
  int lines = 1,
  TextDirection textDirection = TextDirection.ltr,
}) {
  if (!maxWidth.isFinite || maxWidth <= 0 || text.isEmpty) return scale;
  final painter = TextPainter(
    text: TextSpan(text: text, style: style),
    textDirection: textDirection,
  );
  bool fits(double at, int count) {
    painter
      ..textScaler = TextScaler.linear(at)
      ..maxLines = count
      ..layout(maxWidth: maxWidth);
    if (painter.didExceedMaxLines) return false;
    // A word wider than the line is broken in the middle.
    return painter.minIntrinsicWidth <= maxWidth;
  }

  double? largest(double floor, int count) {
    for (var at = scale; at > floor; at -= 0.05) {
      if (fits(at, count)) return at;
    }
    return fits(floor, count) ? floor : null;
  }

  final found =
      largest(math.min(scale, _kOneLineFloor), 1) ??
      (lines > 1 ? largest(1, lines) : null) ??
      largest(1, 1) ??
      1.0;
  painter.dispose();
  return found;
}
