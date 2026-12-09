// The committed tour captures must be what they claim: each light capture is
// measurably brighter than its dark twin. The old tour once hardcoded the dark
// palette, so a "light" capture was a byte-identical copy and the evidence was
// false; this keeps that from coming back. Measured from the committed files
// in docs/screenshots/onboarding (see onboarding_capture_test.dart).
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';

import 'package:azaman/screens/intro/app_intro_screen.dart';

Future<double> _luminanceOf(Uint8List png) async {
  final codec = await ui.instantiateImageCodec(png);
  final frame = await codec.getNextFrame();
  final data = await frame.image.toByteData(format: ui.ImageByteFormat.rawRgba);
  final bytes = data!.buffer.asUint8List();
  var sum = 0;
  var count = 0;
  for (var i = 0; i < bytes.length; i += 16) {
    sum += (bytes[i] * 299 + bytes[i + 1] * 587 + bytes[i + 2] * 114) ~/ 1000;
    count++;
  }
  return sum / count;
}

void main() {
  test('every page has a light and a dark capture, and they differ', () async {
    for (var page = 1; page <= kIntroSlides.length; page++) {
      Future<double> lum(String mode) async => _luminanceOf(
        File(
          'docs/screenshots/onboarding/page_${page}_$mode.png',
        ).readAsBytesSync(),
      );
      final light = await lum('light');
      final dark = await lum('dark');
      expect(
        light,
        greaterThan(dark + 40),
        reason:
            'page $page: light ${light.toStringAsFixed(1)} is not clearly '
            'brighter than dark ${dark.toStringAsFixed(1)}',
      );
    }
  });
}
