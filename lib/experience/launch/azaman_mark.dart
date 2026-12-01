// =============================================================================
// AZAMAN — THE MARK, DRAWN IN CODE
//
// The master mark (viewBox 521 x 508) as three tiers: crown, middle and
// foundation. Every value below is the master file's own: each tier's
// vertical gradient, the 3.2-unit bevel stroke masked to the inside, the white
// rim light (offset 1,2, blur 1), the cool inner shadow (offset -1.5,-3.5,
// blur 2.5) and the drop shadow (offset 0,5, blur 2.5). Three materials share
// that geometry: silver (dark backgrounds), graphite (light backgrounds) and
// the Ghana mark (red crown, gold middle, green foundation).
//
// Drawing it in code instead of shipping a video keeps it sharp at every
// screen density, costs no decoder start-up, and lets the launch animate the
// real artwork rather than a recording of it.
// =============================================================================

import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show immutable;
import 'package:flutter/painting.dart';

/// One tier's vertical gradient, top to bottom over the tier's own height.
@immutable
class MarkGradient {
  const MarkGradient(this.colors, this.stops);

  final List<Color> colors;
  final List<double> stops;
}

/// A finish for the mark: the three tier fills plus the master file's
/// lighting. The lighting defaults are the master file's values.
@immutable
class MarkMaterial {
  const MarkMaterial({
    required this.crown,
    required this.middle,
    required this.foundation,
    this.bevel = const MarkGradient(
      <Color>[Color(0xF2FFFFFF), Color(0xA6D4D9DE), Color(0xE63D4045)],
      <double>[0, 0.42, 1],
    ),
    this.rimLight = const Color(0xD9FFFFFF),
    this.innerShadow = const Color(0xA61F2126),
    this.dropShadow = const Color(0x52000000),
  });

  final MarkGradient crown;
  final MarkGradient middle;
  final MarkGradient foundation;
  final MarkGradient bevel;
  final Color rimLight;
  final Color innerShadow;
  final Color dropShadow;

  List<MarkGradient> get tiers => <MarkGradient>[crown, middle, foundation];

  /// The master silver mark ("Azm Silver Logo"). Shown on dark backgrounds.
  static const MarkMaterial silver = MarkMaterial(
    crown: MarkGradient(
      <Color>[Color(0xFFFCFDFF), Color(0xFFE8EBED), Color(0xFFDADCDF)],
      <double>[0, 0.601593, 1],
    ),
    middle: MarkGradient(
      <Color>[Color(0xFFD7D9DC), Color(0xFFC2C4C7), Color(0xFFADAFB2)],
      <double>[0, 0.568516, 1],
    ),
    foundation: MarkGradient(
      <Color>[Color(0xFFA9ACAE), Color(0xFF8F9194), Color(0xFF636669)],
      <double>[0, 0.339743, 1],
    ),
  );

  /// The dark mark, for light backgrounds: the gunmetal of the earlier dark
  /// logo (#7C878D, #48525A, #2F363B) on the master's tier structure and
  /// lighting, so both themes are the same object in two metals.
  static const MarkMaterial graphite = MarkMaterial(
    crown: MarkGradient(
      <Color>[Color(0xFF7C878D), Color(0xFF545E65), Color(0xFF3F484F)],
      <double>[0, 0.6, 1],
    ),
    middle: MarkGradient(
      <Color>[Color(0xFF59636A), Color(0xFF424B52), Color(0xFF30383E)],
      <double>[0, 0.57, 1],
    ),
    foundation: MarkGradient(
      <Color>[Color(0xFF424A51), Color(0xFF2C3338), Color(0xFF15191C)],
      <double>[0, 0.34, 1],
    ),
    bevel: MarkGradient(
      <Color>[Color(0xC7FFFFFF), Color(0x80C5CCD2), Color(0xE60B0D10)],
      <double>[0, 0.42, 1],
    ),
    rimLight: Color(0xB3FFFFFF),
    innerShadow: Color(0xA60B0D10),
    dropShadow: Color(0x47000000),
  );

  /// The Ghana mark ("Azaman · Metallic Red Yellow Green"): red crown, gold
  /// middle, green foundation, with the master's silver lighting.
  static const MarkMaterial ghana = MarkMaterial(
    crown: MarkGradient(
      <Color>[Color(0xFFFF999B), Color(0xFFED4249), Color(0xFFA9162A)],
      <double>[0, 0.42, 1],
    ),
    middle: MarkGradient(
      <Color>[Color(0xFFFFF3A0), Color(0xFFF3CB3B), Color(0xFFB27B10)],
      <double>[0, 0.42, 1],
    ),
    foundation: MarkGradient(
      <Color>[Color(0xFFA5D9B9), Color(0xFF4AAB75), Color(0xFF17643F)],
      <double>[0, 0.42, 1],
    ),
  );
}

/// The master geometry, in the master file's units.
abstract final class AzamanMarkGeometry {
  /// The tight ink box (curve extremes, not control points). Layout aligns
  /// to the ink, never to the SVG canvas, so the mark sits on a baseline and
  /// centres exactly.
  static const Rect ink = Rect.fromLTRB(5.0, 0.0, 515.55, 497.245);

  /// Height over width of the ink box.
  static double get aspect => ink.height / ink.width;

  /// Each tier's gradient span (y from, y to), from the master file.
  static const List<(double, double)> tierSpans = <(double, double)>[
    (0, 132.248),
    (142.825, 276.441),
    (286.375, 497.246),
  ];

  /// The colour each tier carries in the Ghana mark, used where the launch
  /// needs a flat tint of a tier (the glow behind the pulse).
  static const List<Color> ghanaTints = <Color>[
    Color(0xFFED4249),
    Color(0xFFF3CB3B),
    Color(0xFF4AAB75),
  ];

  static List<Path>? _tiers;

  /// Crown, middle, foundation.
  static List<Path> get tiers => _tiers ??= <Path>[
    Path()
      ..moveTo(260.275, 0)
      ..cubicTo(268.25, 0, 274.412, 3.625, 280.394, 10.6938)
      ..cubicTo(305.406, 40.4188, 341.656, 81.7438, 360.144, 113.825)
      ..cubicTo(368.662, 128.325, 357.787, 136.119, 345.644, 130.319)
      ..cubicTo(315.556, 116.544, 286.375, 105.125, 260.275, 105.125)
      ..cubicTo(234.175, 105.125, 204.994, 116.544, 174.906, 130.319)
      ..cubicTo(162.762, 136.119, 151.887, 128.325, 160.406, 113.825)
      ..cubicTo(178.894, 81.7438, 215.144, 40.4188, 240.156, 10.6938)
      ..cubicTo(246.137, 3.625, 252.3, 0, 260.275, 0)
      ..close(),
    Path()
      ..moveTo(260.275, 142.825)
      ..cubicTo(307.4, 142.825, 374.1, 194.481, 415.969, 244.869)
      ..cubicTo(422.856, 253.206, 422.856, 263.719, 415.425, 270.969)
      ..cubicTo(407.812, 278.219, 400.019, 277.675, 389.687, 272.781)
      ..cubicTo(340.387, 251.394, 300.15, 239.612, 260.275, 239.612)
      ..cubicTo(220.4, 239.612, 180.162, 251.394, 130.862, 272.781)
      ..cubicTo(120.531, 277.675, 112.737, 278.219, 105.125, 270.969)
      ..cubicTo(97.6937, 263.719, 97.6937, 253.206, 104.581, 244.869)
      ..cubicTo(146.45, 194.481, 213.15, 142.825, 260.275, 142.825)
      ..close(),
    Path()
      ..moveTo(260.275, 286.375)
      ..cubicTo(336.581, 286.375, 417.781, 320.994, 473.244, 373.919)
      ..cubicTo(480.856, 381.169, 484.119, 390.594, 489.375, 403.825)
      ..cubicTo(496.806, 422.494, 506.775, 446.781, 514.025, 467.625)
      ..cubicTo(520.912, 487.381, 503.331, 504.056, 484.119, 494.45)
      ..cubicTo(401.287, 444.244, 331.687, 413.975, 260.275, 413.975)
      ..cubicTo(188.862, 413.975, 119.262, 444.244, 36.4312, 494.45)
      ..cubicTo(17.2187, 504.056, -0.3626, 487.381, 6.5249, 467.625)
      ..cubicTo(13.7749, 446.781, 23.7437, 422.494, 31.175, 403.825)
      ..cubicTo(36.4312, 390.594, 39.6937, 381.169, 47.3062, 373.919)
      ..cubicTo(102.769, 320.994, 183.969, 286.375, 260.275, 286.375)
      ..close(),
  ];

  /// The scale and offset that put the ink box onto [dest].
  static Float64List toRect(Rect dest) {
    final s = dest.width / ink.width;
    return Float64List.fromList(<double>[
      s, 0, 0, 0, //
      0, s, 0, 0,
      0, 0, 1, 0,
      dest.left - ink.left * s, dest.top - ink.top * s, 0, 1,
    ]);
  }

  /// The three tiers as one path, placed on [dest].
  static Path unionOn(Rect dest) {
    final m = toRect(dest);
    final out = Path();
    for (final tier in tiers) {
      out.addPath(tier.transform(m), Offset.zero);
    }
    return out;
  }

  /// The ink rect for a mark [width] wide, centred on [center].
  static Rect inkRect(Offset center, double width) =>
      Rect.fromCenter(center: center, width: width, height: width * aspect);
}

/// Paints [material] so the mark's ink box fills [dest], with all of the
/// master file's effects. Blur radii scale with the mark, so it reads the same
/// at any size.
void paintAzamanMark(Canvas canvas, Rect dest, MarkMaterial material) {
  final s = dest.width / AzamanMarkGeometry.ink.width;
  if (s <= 0) return;
  final m = AzamanMarkGeometry.toRect(dest);
  final tiers = AzamanMarkGeometry.tiers;
  final fills = material.tiers;
  for (var i = 0; i < tiers.length; i++) {
    final path = tiers[i].transform(m);
    final (spanTop, spanBottom) = AzamanMarkGeometry.tierSpans[i];
    final top = Offset(
      dest.center.dx,
      dest.top + (spanTop - AzamanMarkGeometry.ink.top) * s,
    );
    final bottom = Offset(
      dest.center.dx,
      dest.top + (spanBottom - AzamanMarkGeometry.ink.top) * s,
    );

    // Drop shadow under the tier.
    canvas.drawPath(
      path.shift(Offset(0, 5 * s)),
      Paint()
        ..color = material.dropShadow
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, 2.5 * s),
    );

    // The tier's metal.
    canvas.drawPath(
      path,
      Paint()
        ..shader = ui.Gradient.linear(
          top,
          bottom,
          fills[i].colors,
          fills[i].stops,
        ),
    );

    canvas.save();
    canvas.clipPath(path);
    // Bevel: a 3.2-unit stroke on the outline, masked to the inside.
    canvas.drawPath(
      path,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3.2 * s
        ..shader = ui.Gradient.linear(
          top,
          bottom,
          material.bevel.colors,
          material.bevel.stops,
        ),
    );
    // Rim light along the top-left edges, then the cool inner shadow along
    // the bottom-right ones, in the master file's order.
    _innerShadow(canvas, path, Offset(1 * s, 2 * s), 1 * s, material.rimLight);
    _innerShadow(
      canvas,
      path,
      Offset(-1.5 * s, -3.5 * s),
      2.5 * s,
      material.innerShadow,
    );
    canvas.restore();
  }
}

/// An SVG inner shadow: inside [path] (the caller has clipped to it), paint
/// everything the path moved by [offset] does not cover, blurred.
void _innerShadow(
  Canvas canvas,
  Path path,
  Offset offset,
  double sigma,
  Color color,
) {
  final bounds = path.getBounds().inflate(sigma * 3 + offset.distance + 4);
  final outside = Path()
    ..fillType = PathFillType.evenOdd
    ..addRect(bounds)
    ..addPath(path.shift(offset), Offset.zero);
  canvas.drawPath(
    outside,
    Paint()
      ..color = color
      ..maskFilter = MaskFilter.blur(BlurStyle.normal, math.max(sigma, 0.01)),
  );
}

/// The mark rendered once to an image, so an animation can move and scale it
/// every frame without re-running the blurs.
class MarkRaster {
  MarkRaster._(this.image, this.inkInImage, this.pixelRatio);

  /// Room the drop shadow needs, as a share of the ink width (16 units).
  static const double shadowPadding = 16 / 510.55;

  /// Renders [material] for an ink box [maxInkWidth] logical pixels wide at
  /// [pixelRatio]. [padding] (a share of the ink width, on every side) is
  /// clear space around the mark: room for the drop shadow, and for anything
  /// that later moves the mark's pixels outward, such as a refraction.
  factory MarkRaster.render(
    MarkMaterial material, {
    required double maxInkWidth,
    required double pixelRatio,
    double padding = shadowPadding,
  }) => MarkRaster._paint(
    (canvas, ink) => paintAzamanMark(canvas, ink, material),
    maxInkWidth: maxInkWidth,
    pixelRatio: pixelRatio,
    padding: padding,
  );

  /// The mark's bare shape in white, no lighting or shadow: something to tint
  /// (colour fringes, say).
  factory MarkRaster.silhouette({
    required double maxInkWidth,
    required double pixelRatio,
    double padding = shadowPadding,
  }) => MarkRaster._paint(
    (canvas, ink) => canvas.drawPath(
      AzamanMarkGeometry.unionOn(ink),
      Paint()..color = const Color(0xFFFFFFFF),
    ),
    maxInkWidth: maxInkWidth,
    pixelRatio: pixelRatio,
    padding: padding,
  );

  factory MarkRaster._paint(
    void Function(Canvas canvas, Rect ink) paint, {
    required double maxInkWidth,
    required double pixelRatio,
    required double padding,
  }) {
    final pad = padding * maxInkWidth;
    final ink = Rect.fromLTWH(
      pad,
      pad,
      maxInkWidth,
      maxInkWidth * AzamanMarkGeometry.aspect,
    );
    final logical = Size(ink.width + pad * 2, ink.height + pad * 2);
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    canvas.scale(pixelRatio);
    paint(canvas, ink);
    final picture = recorder.endRecording();
    final image = picture.toImageSync(
      (logical.width * pixelRatio).ceil(),
      (logical.height * pixelRatio).ceil(),
    );
    picture.dispose();
    return MarkRaster._(image, ink, pixelRatio);
  }

  final ui.Image image;

  /// Where the ink box sits inside the image, in logical pixels.
  final Rect inkInImage;
  final double pixelRatio;

  /// Where the whole image lands when its ink box lands on [dest].
  Rect placement(Rect dest) {
    final k = dest.width / inkInImage.width;
    return Rect.fromLTWH(
      dest.left - inkInImage.left * k,
      dest.top - inkInImage.top * k,
      image.width / pixelRatio * k,
      image.height / pixelRatio * k,
    );
  }

  /// Draws the mark so its ink box lands on [dest].
  void draw(Canvas canvas, Rect dest, {double opacity = 1}) {
    if (opacity <= 0) return;
    final src = Rect.fromLTWH(
      0,
      0,
      image.width.toDouble(),
      image.height.toDouble(),
    );
    canvas.drawImageRect(
      image,
      src,
      placement(dest),
      Paint()
        ..filterQuality = FilterQuality.medium
        ..color = Color.fromRGBO(0, 0, 0, opacity.clamp(0.0, 1.0)),
    );
  }

  void dispose() => image.dispose();
}
