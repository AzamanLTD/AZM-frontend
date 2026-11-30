// Renders the native launch screen images from the same code that draws the
// in-app launch, so the operating system's first frame and the animation's
// first frame are one image.
//
//   flutter test tool/launch_assets/render_launch_assets_test.dart
//
// Not part of the test suite (`flutter test` only runs test/). Run it after
// changing the mark, its materials or AzamanIntro.markWidth, and commit the
// images it writes.

import 'dart:io';
import 'dart:ui' as ui;

import 'package:azaman/experience/launch/azaman_intro.dart';
import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';

/// Room around the mark for its drop shadow, in dp. The mark's ink is
/// centred in every image, so a centred image puts the ink exactly where the
/// in-app launch draws it.
const double _canvas = 104;

/// Android 12+ draws the splash icon on a 288dp canvas (inside a 192dp
/// circle); the mark sits in its middle at the same 96dp.
const double _android12Canvas = 288;

const Map<String, double> _androidDensities = <String, double>{
  'mdpi': 1,
  'hdpi': 1.5,
  'xhdpi': 2,
  'xxhdpi': 3,
  'xxxhdpi': 4,
};

Future<void> _write(
  String path,
  double canvasDp,
  double scale,
  MarkMaterial material,
) async {
  final px = (canvasDp * scale).round();
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder);
  canvas.scale(px / canvasDp);
  paintAzamanMark(
    canvas,
    AzamanMarkGeometry.inkRect(
      Offset(canvasDp / 2, canvasDp / 2),
      AzamanIntro.markWidth,
    ),
    material,
  );
  final image = await recorder.endRecording().toImage(px, px);
  final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
  File(path)
    ..parent.createSync(recursive: true)
    ..writeAsBytesSync(bytes!.buffer.asUint8List());
  image.dispose();
}

void main() {
  test('render the native launch images', () async {
    const res = 'android/app/src/main/res';
    for (final MapEntry(key: dpi, value: k) in _androidDensities.entries) {
      // Light (default) and dark (night) devices.
      await _write(
        '$res/drawable-$dpi/splash_mark.png',
        _canvas,
        k,
        MarkMaterial.graphite,
      );
      await _write(
        '$res/drawable-night-$dpi/splash_mark.png',
        _canvas,
        k,
        MarkMaterial.silver,
      );
      await _write(
        '$res/drawable-$dpi/splash_icon.png',
        _android12Canvas,
        k,
        MarkMaterial.graphite,
      );
      await _write(
        '$res/drawable-night-$dpi/splash_icon.png',
        _android12Canvas,
        k,
        MarkMaterial.silver,
      );
    }

    const ios = 'ios/Runner/Assets.xcassets/LaunchImage.imageset';
    for (final (suffix, k) in <(String, double)>[
      ('', 1),
      ('@2x', 2),
      ('@3x', 3),
    ]) {
      await _write(
        '$ios/LaunchImage$suffix.png',
        _canvas,
        k,
        MarkMaterial.graphite,
      );
      await _write(
        '$ios/LaunchImageDark$suffix.png',
        _canvas,
        k,
        MarkMaterial.silver,
      );
    }
  });
}
