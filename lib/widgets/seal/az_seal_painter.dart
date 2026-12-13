import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import 'package:azaman/widgets/seal/az_seal.dart';

/// The three tiers of the Azaman mark, copied from
/// assets/brand/azaman_mark.svg (crown, middle, foundation). Absolute
/// M / C / Z commands only, in the SVG's own coordinates.
const String kAzMarkCrownPath =
    'M512 214C520.8 214 527.6 218 534.2 225.8C561.8 258.6 601.8 304.2 622.2 '
    '339.6C631.6 355.6 619.6 364.2 606.2 357.8C573 342.6 540.8 330 512 330'
    'C483.2 330 451 342.6 417.8 357.8C404.4 364.2 392.4 355.6 401.8 339.6'
    'C422.2 304.2 462.2 258.6 489.8 225.8C496.4 218 503.2 214 512 214Z';
const String kAzMarkMiddlePath =
    'M512 371.6C564 371.6 637.6 428.6 683.8 484.2C691.4 493.4 691.4 505 '
    '683.2 513C674.8 521 666.2 520.4 654.8 515C600.4 491.4 556 478.4 512 '
    '478.4C468 478.4 423.6 491.4 369.2 515C357.8 520.4 349.2 521 340.8 513'
    'C332.6 505 332.6 493.4 340.2 484.2C386.4 428.6 460 371.6 512 371.6Z';
const String kAzMarkFoundationPath =
    'M512 530C596.2 530 685.8 568.2 747 626.6C755.4 634.6 759 645 764.8 '
    '659.6C773 680.2 784 707 792 730C799.6 751.8 780.2 770.2 759 759.6'
    'C667.6 704.2 590.8 670.8 512 670.8C433.2 670.8 356.4 704.2 265 759.6'
    'C243.8 770.2 224.4 751.8 232 730C240 707 251 680.2 259.2 659.6'
    'C265 645 268.6 634.6 277 626.6C338.2 568.2 427.8 530 512 530Z';

/// The mark's true bounding box in the SVG's coordinates.
const Rect kAzMarkBounds = Rect.fromLTWH(224.4, 214, 575.2, 556.2);

/// Turns the absolute M / C / Z path data above into a [Path]. Anything
/// else throws, so a pasted path with other commands cannot silently draw
/// a wrong mark.
Path azPathFromSvg(String d) {
  final path = Path();
  final tokens = RegExp(r'[MCZ]|-?\d*\.?\d+').allMatches(d).toList();
  var i = 0;
  double next() => double.parse(tokens[i++].group(0)!);
  while (i < tokens.length) {
    final cmd = tokens[i++].group(0)!;
    switch (cmd) {
      case 'M':
        path.moveTo(next(), next());
      case 'C':
        // A C command may repeat its coordinate triples.
        while (i < tokens.length &&
            !RegExp('[A-Z]').hasMatch(tokens[i].group(0)!)) {
          path.cubicTo(next(), next(), next(), next(), next(), next());
        }
      case 'Z':
        path.close();
      default:
        throw FormatException('Unsupported path command $cmd');
    }
  }
  return path;
}

/// Pure-Flutter drawing of the Seal: the three-tier mark in white on a
/// disc of the accent colour. Used when the Rive file is not playing.
class AzSealPainter extends CustomPainter {
  AzSealPainter({
    required this.state,
    required this.accent,
    this.hasAmount = false,
  });

  final AzSealState state;
  final Color accent;

  /// With an amount line under the mark, the mark rides a little higher
  /// and smaller to make room for it.
  final bool hasAmount;

  static final Path _crown = azPathFromSvg(kAzMarkCrownPath);
  static final Path _middle = azPathFromSvg(kAzMarkMiddlePath);
  static final Path _foundation = azPathFromSvg(kAzMarkFoundationPath);

  /// The mark sits in this fraction of the disc.
  static const double markFraction = 0.5;

  @override
  void paint(Canvas canvas, Size size) {
    final side = math.min(size.width, size.height);
    final centre = Offset(size.width / 2, size.height / 2);
    final failed = state == AzSealState.failed;
    final disc = failed ? const Color(0xFF8A8F98) : accent;
    final radius = side / 2;

    canvas.drawCircle(centre, radius * 0.94, Paint()..color = disc);

    if (state == AzSealState.waiting) {
      // A thin ring on the edge: the seal is waiting for the PIN.
      canvas.drawCircle(
        centre,
        radius * 0.98,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = math.max(1, side * 0.02)
          ..color = accent.withValues(alpha: 0.55),
      );
    }

    final markSide = side * (hasAmount ? 0.42 : markFraction);
    final lift = hasAmount ? side * 0.08 : 0.0;
    final scale = markSide / kAzMarkBounds.width;
    canvas.save();
    canvas.translate(
      centre.dx - kAzMarkBounds.width * scale / 2,
      centre.dy - kAzMarkBounds.height * scale / 2 - lift,
    );
    canvas.scale(scale);
    canvas.translate(-kAzMarkBounds.left, -kAzMarkBounds.top);
    for (final (path, alpha) in [
      (_crown, 1.0),
      (_middle, 0.96),
      (_foundation, 0.90),
    ]) {
      canvas.drawPath(
        path,
        Paint()..color = const Color(0xFFFFFFFF).withValues(alpha: alpha),
      );
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(AzSealPainter old) =>
      old.state != state || old.accent != accent || old.hasAmount != hasAmount;
}
