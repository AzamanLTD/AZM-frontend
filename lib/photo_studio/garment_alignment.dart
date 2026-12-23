import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'studio_models.dart';
import 'studio_renderer.dart';

/// Estimate the centre line of a laid-out shirt using the torso below the
/// sleeves. Refuse clipped, fragmented or irregular silhouettes. This never
/// creates fabric or changes the width relative to the length.
double? shirtAngle(Uint8List rgba, int width, int height) {
  if (width < 32 || height < 32 || rgba.length != width * height * 4) {
    return null;
  }
  final rows = <(int, double, int, int)>[];
  for (var y = 0; y < height; y++) {
    var left = width, right = -1, count = 0;
    for (var x = 0; x < width; x++) {
      if (rgba[4 * (y * width + x) + 3] < 128) continue;
      left = math.min(left, x);
      right = x;
      count++;
    }
    if (count < 3) continue;
    if (y == 0 || y == height - 1 || left == 0 || right == width - 1) {
      return null;
    }
    rows.add((y, (left + right) / 2, right - left + 1, count));
  }
  if (rows.length < 30 || rows.last.$1 - rows.first.$1 + 1 != rows.length) {
    return null;
  }
  final torso = rows.sublist(
    (rows.length * .56).round(),
    (rows.length * .83).round(),
  );
  final avgWidth =
      torso.fold<int>(0, (sum, row) => sum + row.$3) / torso.length;
  if (avgWidth < rows.length * .28 || avgWidth > rows.length * 1.12) {
    return null;
  }
  final midY = (torso.first.$1 + torso.last.$1) / 2;
  final midX = torso.fold<double>(0, (sum, row) => sum + row.$2) / torso.length;
  double numerator = 0, denominator = 0;
  for (final (y, x, span, filled) in torso) {
    if (filled < span * .88 || (span - avgWidth).abs() > avgWidth * .18) {
      return null;
    }
    numerator += (y - midY) * (x - midX);
    denominator += (y - midY) * (y - midY);
  }
  final slope = numerator / denominator;
  if (slope.abs() > .45) return null;
  for (final (y, x, _, _) in torso) {
    if ((x - midX - slope * (y - midY)).abs() > math.max(1.5, avgWidth * .06)) {
      return null;
    }
  }
  return math.atan(slope);
}

Future<SubjectPlacement?> alignShirt(StudioScene scene) async {
  if (scene.cover || scene.subjectBounds.isEmpty) return null;
  final w = scene.photo.width, h = scene.photo.height;
  final scale = 192 / math.max(w, h);
  final width = math.max(1, (w * scale).round());
  final height = math.max(1, (h * scale).round());
  final recorder = ui.PictureRecorder();
  final canvas = ui.Canvas(recorder)..scale(width / w, height / h);
  paintStudioMask(
    canvas,
    ui.Rect.fromLTWH(0, 0, w.toDouble(), h.toDouble()),
    scene.mask,
    scene.doc,
  );
  final picture = recorder.endRecording();
  try {
    final image = await picture.toImage(width, height);
    try {
      final pixels = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
      if (pixels == null) return null;
      final angle = shirtAngle(Uint8List.sublistView(pixels), width, height);
      if (angle == null) return null;
      final bounds = scene.subjectBounds;
      final aspect = scene.doc.frame.aspect;
      final c = math.cos(angle), s = math.sin(angle).abs();
      final original = math.min(aspect / bounds.width, 1 / bounds.height);
      final fitted = math.min(
        aspect / (bounds.width * c + bounds.height * s),
        1 / (bounds.width * s + bounds.height * c),
      );
      return SubjectPlacement(rotation: angle, scale: fitted / original);
    } finally {
      image.dispose();
    }
  } finally {
    picture.dispose();
  }
}
