import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/painting.dart';

import 'package:azaman/visual/az_pictures.dart';
import 'wallet_material.dart';

/// The small repeating tile behind the leather and matte finishes.
///
/// The marks sit on a fixed grid, so one tile repeated by the GPU gives the
/// same picture as thousands of separate marks, for the price of one
/// rectangle. The tile holds the marks at full strength; the painter sets how
/// faint they are.
abstract final class WalletGrainTile {
  static final Map<(WalletMaterial, Color, double), ui.ImageShader> _tiles = {};
  static int _generation = 0;

  static ui.ImageShader shader(
    WalletMaterial material, {
    required Color ink,
    required double pixelRatio,
  }) {
    final generation = AzPictures.instance.generation;
    if (generation != _generation) {
      _generation = generation;
      for (final tile in _tiles.values) {
        tile.dispose();
      }
      _tiles.clear();
    }
    return _tiles[(material, ink, pixelRatio)] ??= _draw(
      material,
      ink,
      pixelRatio,
    );
  }

  /// Grid step in logical pixels.
  static double pitch(WalletMaterial material) =>
      material == WalletMaterial.carbonLeather ? 6 : 9;

  /// How many steps one tile holds: the fewest whose edge falls on a whole
  /// device pixel, so the seams never show at an odd pixel ratio.
  static int steps(double pitch, double pixelRatio) {
    var best = 1;
    var bestError = double.infinity;
    for (var n = 1; n <= 16; n++) {
      final side = n * pitch * pixelRatio;
      final error = (side - side.roundToDouble()).abs();
      if (error < bestError - 1e-6) {
        best = n;
        bestError = error;
      }
    }
    return best;
  }

  static ui.ImageShader _draw(
    WalletMaterial material,
    Color ink,
    double pixelRatio,
  ) {
    final step = pitch(material);
    final count = steps(step, pixelRatio);
    final side = count * step;
    final pixels = (side * pixelRatio).round();
    final scale = pixels / side;

    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder)..scale(scale);
    final pen = Paint()
      ..color = ink
      ..strokeCap = StrokeCap.round;
    for (var row = 0; row < count; row++) {
      for (var col = 0; col < count; col++) {
        final at = Offset(2 + col * step, 2 + row * step);
        if (material == WalletMaterial.carbonLeather) {
          canvas.drawLine(at, at + const Offset(1.5, 1.5), pen);
        } else {
          canvas.drawCircle(at, .7, pen);
        }
      }
    }
    final picture = recorder.endRecording();
    final image = picture.toImageSync(pixels, pixels);
    picture.dispose();
    final shader = ui.ImageShader(
      image,
      TileMode.repeated,
      TileMode.repeated,
      Float64List.fromList([
        1 / scale, 0, 0, 0, //
        0, 1 / scale, 0, 0, //
        0, 0, 1, 0, //
        0, 0, 0, 1,
      ]),
      filterQuality: FilterQuality.low,
    );
    return shader;
  }
}
