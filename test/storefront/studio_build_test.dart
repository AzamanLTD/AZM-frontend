import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import '../../tool/build_studio_preview.dart' as studio;

void main() {
  const index =
      '<head><base href="/studio-flutter/"></head>'
      '<script src="flutter_bootstrap.js"></script>';
  const preview = 'azaman-studio-preview-v1';

  test('only a dedicated preview gets the portal marker in the head', () {
    final tagged = studio.studioIndex(index, preview);
    expect(tagged.split('</head>').first, contains(studio.previewMarker));
    expect(
      File('web/index.html').readAsStringSync(),
      isNot(contains('azaman-studio-canvas')),
    );
    expect(
      () => studio.studioIndex(index, 'ordinary sign-in'),
      throwsFormatException,
    );
    expect(() => studio.studioIndex(tagged, preview), throwsFormatException);
  });

  test('rejects the wrong base, missing bootstrap and malformed head', () {
    for (final invalid in [
      index.replaceFirst('/studio-flutter/', '/'),
      index.replaceFirst('flutter_bootstrap.js', 'other.js'),
      index.replaceFirst('<head>', ''),
      '<head>$index',
    ]) {
      expect(() => studio.studioIndex(invalid, preview), throwsFormatException);
    }
  });
}
