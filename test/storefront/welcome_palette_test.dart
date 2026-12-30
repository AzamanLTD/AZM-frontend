import 'dart:typed_data';

import 'package:azaman/storefront/widgets/welcome_palette.dart';
import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';

Uint8List _sample(int Function(int x, int y) rgba) {
  final data = ByteData(32 * 32 * 4);
  for (var y = 0; y < 32; y++) {
    for (var x = 0; x < 32; x++) {
      data.setUint32(4 * (y * 32 + x), rgba(x, y));
    }
  }
  return Uint8List.sublistView(data);
}

void main() {
  test('ink keeps dark colours and uses the first readable step on cream', () {
    const paper = Color(0xffffefda);
    const cases = {
      0xff000a19: 0xff000a19,
      0xffffffff: 0xff6e6e6e,
      0xffffdc28: 0xff7d6c14,
      0xfffa2828: 0xffd52222,
      0xff7b5adc: 0xff7757d5,
      0x40ffefda: 0xff736c62,
    };
    for (final entry in cases.entries) {
      final ink = welcomeInk(Color(entry.key));
      expect(ink, Color(entry.value));
      expect(
        (paper.computeLuminance() + .05) / (ink.computeLuminance() + .05),
        greaterThanOrEqualTo(4.5),
      );
      expect(welcomeInk(ink), ink);
    }
  });

  test('the edge wins over a larger centre even with transparent padding', () {
    final pixels = _sample((x, y) {
      if (x < 4 || y < 4 || x > 27 || y > 27) return 0xff000000;
      if (x == 4 || y == 4 || x == 27 || y == 27) return 0x0074c8ff;
      return 0xf7442eff;
    });
    expect(welcomeEdgeColor(pixels), const Color(0xff0074c8));
  });

  test('nearby colours share votes and the first bucket wins exact ties', () {
    final nearby = _sample((x, _) => x < 16 ? 0xe02835ff : 0xee2c39ff);
    expect(welcomeEdgeColor(nearby), const Color(0xffe72a37));
    final tie = _sample((x, _) => x < 16 ? 0x00bb88ff : 0xee2c39ff);
    expect(welcomeEdgeColor(tie), const Color(0xff00bb88));
  });

  test('blank or neutral artwork and invalid sample lengths use fallback', () {
    for (final rgba in [
      0xff0000bf,
      0xffffffff,
      0x000000ff,
      0x808891ff,
      0x2f0000ff,
    ]) {
      expect(welcomeEdgeColor(_sample((_, _) => rgba)), isNull);
    }
    expect(welcomeEdgeColor(Uint8List(4095)), isNull);
    expect(welcomeEdgeColor(Uint8List(4097)), isNull);
    expect(
      welcomeEdgeColor(_sample((_, _) => 0x301010c0)),
      const Color(0xff301010),
    );
  });

  const base = 'https://res.cloudinary.com/sample/image/upload/';
  const logo = 'azaman/business/logos/shop_2.png';
  test('only a small raster of the actual logo is requested', () {
    expect(
      welcomeLogoDisplayUrl('$base$logo'),
      '${base}c_limit,w_212,h_212,f_png/$logo',
    );
    expect(
      welcomeLogoSampleUrl('${base}v1700012345/$logo'),
      '${base}c_scale,w_32,h_32,f_png/v1700012345/$logo',
    );
    expect(
      welcomeLogoSampleUrl('$base$logo'),
      '${base}c_scale,w_32,h_32,f_png/$logo',
    );
  });

  test(
    'no file, external URL, transform, document or other folder resolves',
    () {
      for (final url in [
        '',
        'file:///private/logo.png',
        'data:image/svg+xml,<svg/>',
        'https://localhost/$logo',
        'https://res.cloudinary.com.evil.invalid/sample/image/upload/$logo',
        'https://someone@res.cloudinary.com/sample/image/upload/$logo',
        'http://res.cloudinary.com/sample/image/upload/$logo',
        '${base}f_svg/$logo',
        '${base}azaman/business/products/shop_2.png',
        '${base}azaman/business/logos/../other.png',
        '${base}azaman/business/logos/%2fother.png',
        '$base$logo.svg',
        '$base$logo?token=secret',
        '$base$logo#other',
      ]) {
        expect(welcomeLogoSampleUrl(url), isNull, reason: url);
        expect(welcomeLogoDisplayUrl(url), isNull, reason: url);
      }
    },
  );
}
