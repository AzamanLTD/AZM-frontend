// lib/business_page/page_sketch.dart
// =============================================================================
// A small drawing of each ready page, so they can be told apart before one is
// tried. Blocks only, the same ones the web portal draws, on a sheet of 60 by
// 84. A page built from parts is drawn from its parts.
// =============================================================================

import 'package:flutter/material.dart';

import 'package:azaman/business_page/page_data.dart';
import 'package:azaman/storefront/models/store_presentation.dart';

/// What a block stands for: the page's colour, its pale one, a picture, words,
/// a white card, words on the colour, the lime of a pump, an outline.
enum _Is { tone, wash, photo, words, card, onTone, lime, line }

typedef _Block = (
  double x,
  double y,
  double w,
  double h,
  _Is kind,
  double corner,
);

_Block _b(double x, double y, double w, double h, _Is k, [double r = 0]) =>
    (x, y, w, h, k, r);

List<_Block> _layout(String key) {
  const t = _Is.tone, w = _Is.wash, p = _Is.photo, l = _Is.words;
  const o = _Is.card, s = _Is.onTone, g = _Is.lime;
  List<_Block> pump() => [
    _b(0, 0, 60, 27, t),
    _b(9, 6, 42, 5, s, 1),
    _b(14, 11, 2, 11, s),
    _b(44, 11, 2, 11, s),
    _b(26, 14, 8, 8, g, 1),
  ];
  return switch (key) {
    'lookbook' => [
      _b(0, 0, 60, 50, p),
      _b(5, 34, 34, 5, s),
      _b(5, 42, 20, 2, s),
      for (final x in [5.0, 29.0, 53.0]) _b(x, 56, 21, 22, p, 3),
    ],
    'drop' => [
      _b(0, 0, 60, 56, t),
      _b(5, 6, 46, 6, s),
      _b(5, 14, 32, 6, s),
      _b(10, 25, 40, 27, p, 3),
      for (final x in [5.0, 25.0, 45.0]) _b(x, 61, 17, 18, p, 3),
    ],
    'aisles' => [
      _b(0, 0, 60, 24, w),
      _b(5, 6, 32, 4, l),
      _b(5, 15, 14, 5, t, 2),
      _b(21, 15, 14, 5, o, 2),
      _b(37, 15, 14, 5, o, 2),
      for (final y in [29.0, 56.0])
        for (final x in [5.0, 32.0]) _b(x, y, 23, 20, p, 3),
    ],
    'catalogue' => [
      _b(5, 6, 26, 4, l),
      _b(5, 14, 50, 8, w, 3),
      for (final y in [27.0, 41.0, 55.0, 69.0]) ...[
        _b(5, y, 10, 10, p, 2),
        _b(19, y + 3, 20, 3, l),
        _b(45, y + 3, 10, 3, t),
      ],
    ],
    'spotlight' => [
      _b(0, 0, 60, 66, w),
      _b(11, 7, 38, 36, p, 4),
      _b(5, 47, 26, 4, l),
      _b(5, 55, 50, 8, t, 3),
      for (final x in [5.0, 18.0, 31.0, 44.0]) _b(x, 70, 10, 10, p, 2),
    ],
    'boutique' => [
      _b(0, 0, 60, 84, w),
      _b(5, 6, 30, 4, l),
      _b(5, 15, 24, 44, p, 2),
      _b(31, 15, 24, 21, p, 2),
      _b(31, 38, 24, 21, p, 2),
      _b(8, 51, 12, 5, o, 2),
      _b(34, 29, 12, 5, o, 2),
      _b(34, 52, 12, 5, o, 2),
      _b(5, 64, 24, 16, p, 2),
      _b(31, 64, 24, 16, p, 2),
    ],
    'dishbook' => [
      _b(0, 0, 60, 46, p),
      _b(5, 51, 30, 4, l),
      _b(5, 58, 46, 2, l),
      _b(5, 62, 38, 2, l),
      _b(5, 70, 50, 9, t, 3),
    ],
    'counter' => [
      _b(0, 0, 60, 26, w),
      _b(5, 6, 40, 4, l),
      _b(5, 16, 14, 6, t, 2),
      _b(21, 16, 14, 6, o, 2),
      _b(37, 16, 14, 6, o, 2),
      for (final y in [32.0, 45.0, 58.0, 71.0]) ...[
        _b(5, y, 26, 3, l),
        _b(5, y + 5, 16, 2, w),
        _b(42, y, 13, 6, t, 3),
      ],
    ],
    'tasting' => [
      _b(4, 4, 52, 76, _Is.line),
      _b(18, 11, 24, 5, l),
      _b(24, 19, 12, 1, t),
      for (final y in [27.0, 40.0, 53.0, 66.0]) ...[
        _b(10, y, 4, 3, t),
        _b(17, y, 20, 3, l),
        _b(43, y, 8, 3, l),
        _b(17, y + 5, 26, 1, w),
      ],
    ],
    'combos' => [
      _b(0, 0, 60, 14, t),
      _b(5, 5, 28, 4, s),
      _b(5, 19, 50, 20, w, 3),
      _b(8, 22, 14, 14, p, 2),
      _b(26, 26, 22, 3, l),
      _b(29, 42, 2, 7, t),
      _b(26.5, 44.5, 7, 2, t),
      _b(5, 54, 23, 24, p, 3),
      _b(32, 54, 23, 24, p, 3),
    ],
    'cafe' => [
      _b(0, 0, 60, 26, t),
      _b(5, 6, 30, 5, s),
      _b(5, 16, 14, 6, s, 3),
      for (final y in [31.0, 57.0]) ...[
        _b(5, y, 23, 18, p, 9),
        _b(32, y, 23, 18, p, 9),
        _b(3, y + 19, 54, 2, t),
      ],
    ],
    'market' => [
      _b(0, 0, 60, 12, w),
      _b(5, 4, 26, 4, l),
      for (final y in [17.0, 40.0, 63.0]) ...[
        _b(5, y, 16, 3, t),
        for (final x in [5.0, 24.0, 43.0]) _b(x, y + 5, 16, 14, p, 2),
      ],
    ],
    'tower' => [
      _b(0, 0, 60, 48, t),
      for (final y in [6.0, 20.0, 34.0]) ...[
        _b(5, y + 2, 14, 3, s),
        for (final x in [30.0, 38.0, 46.0]) _b(x, y, 5, 8, s, 1),
      ],
      for (final y in [54.0, 68.0]) ...[
        _b(5, y, 10, 10, p, 2),
        _b(19, y + 3, 20, 3, l),
        _b(45, y + 3, 10, 3, t),
      ],
    ],
    'villas' => [
      _b(0, 0, 60, 13, w),
      _b(5, 4, 30, 4, l),
      for (final y in [18.0, 51.0])
        for (final x in [5.0, 32.0]) ...[
          _b(x, y, 23, 20, p, 3),
          _b(x, y + 22, 16, 3, l),
          _b(x, y + 27, 12, 2, t),
        ],
    ],
    'retreat' => [
      _b(0, 0, 60, 58, p),
      _b(5, 42, 40, 5, s),
      _b(5, 50, 24, 2, s),
      _b(5, 63, 26, 3, l),
      _b(5, 70, 50, 9, t, 3),
    ],
    'departures' => [
      _b(0, 0, 60, 22, t),
      _b(5, 9, 44, 7, s),
      for (final y in [27.0, 41.0, 55.0, 69.0]) ...[
        _b(5, y, 18, 8, l),
        _b(29, y + 1, 16, 2, w),
        _b(29, y + 5, 12, 2, t),
        _b(5, y + 11, 50, 0.6, w),
      ],
    ],
    'route' => [
      _b(0, 0, 60, 13, w),
      _b(5, 4, 30, 4, l),
      _b(11, 24, 1.4, 26, t),
      _b(8, 20, 7, 7, t, 3.5),
      _b(8, 45, 7, 7, t, 3.5),
      _b(20, 21, 24, 4, l),
      _b(20, 46, 20, 4, l),
      _b(5, 58, 50, 9, t, 3),
      _b(5, 70, 50, 9, t, 3),
    ],
    'fleet' => [
      _b(0, 0, 60, 40, w),
      _b(10, 10, 40, 20, t, 4),
      for (final x in [13.0, 24.0, 35.0]) _b(x, 13, 9, 7, s, 1),
      _b(15, 27, 7, 7, l, 3.5),
      _b(38, 27, 7, 7, l, 3.5),
      for (final y in [46.0, 58.0, 70.0]) ...[
        _b(5, y, 16, 4, l),
        _b(26, y, 14, 3, w),
        _b(45, y, 10, 4, t),
      ],
    ],
    'pump_board' => [
      ...pump(),
      _b(5, 31, 30, 3, l),
      for (final y in [37.0, 48.0, 59.0])
        for (final x in [5.0, 22.5, 40.0]) _b(x, y, 15, 9, w, 2),
      _b(5, 72, 50, 8, t, 3),
    ],
    'pump_ticket' => [
      ...pump(),
      _b(5, 31, 50, 37, _Is.line),
      _b(9, 35, 26, 3, l),
      _b(9, 41, 42, 6, w, 2),
      _b(9, 50, 12, 6, g, 2),
      _b(24, 50, 12, 6, w, 2),
      _b(39, 50, 12, 6, w, 2),
      _b(9, 59, 19, 6, w, 2),
      _b(32, 59, 19, 6, w, 2),
      _b(5, 72, 50, 8, t, 3),
    ],
    _ => const [],
  };
}

/// The same sheet for a page made of parts, from the parts themselves.
List<_Block> _built(Map<String, String> part) {
  const t = _Is.tone, w = _Is.wash, p = _Is.photo, l = _Is.words;
  final header = switch (part['header']) {
    'centered' => [_b(18, 5, 24, 4, l)],
    'split' => [_b(5, 5, 20, 4, l), _b(44, 4, 11, 6, t, 3)],
    _ => [_b(5, 5, 26, 4, l)],
  };
  final (banner, y) = switch (part['banner']) {
    'panorama' => ([_b(4, 13, 52, 14, p, 3)], 31.0),
    'poster' => ([_b(4, 13, 52, 26, p, 3), _b(8, 31, 24, 4, _Is.onTone)], 43.0),
    'collage' => (
      [
        _b(4, 13, 30, 24, p, 3),
        _b(36, 13, 20, 11, p, 3),
        _b(36, 26, 20, 11, p, 3),
      ],
      41.0,
    ),
    _ => (const <_Block>[], 13.0),
  };
  final categories = switch (part['categories']) {
    'photos' => [
      for (final x in [5.0, 18.0, 31.0, 44.0]) _b(x, y, 9, 9, p, 4.5),
    ],
    'tiles' => [
      for (final x in [5.0, 23.0, 41.0]) _b(x, y, 15, 9, w, 2),
    ],
    _ => [
      _b(5, y + 2, 14, 5, t, 2.5),
      _b(21, y + 2, 14, 5, w, 2.5),
      _b(37, y + 2, 14, 5, w, 2.5),
    ],
  };
  final under = y + 13;
  final cards = switch (part['cards']) {
    'grid' => [
      for (var down = under; down < 78; down += 19)
        for (final x in [5.0, 32.0]) _b(x, down, 23, 16, p, 3),
    ],
    'shelf' => [
      for (final x in [5.0, 28.0, 51.0]) _b(x, under, 20, 18, p, 3),
      for (final x in [5.0, 28.0, 51.0]) _b(x, under + 20, 14, 2, l),
    ],
    _ => [
      for (var down = under; down < 78; down += 12) ...[
        _b(5, down, 10, 9, p, 2),
        _b(19, down + 1, 20, 3, l),
        _b(45, down + 1, 10, 3, t),
      ],
    ],
  };
  return [...header, ...banner, ...categories, ...cards];
}

class PageSketch extends StatelessWidget {
  const PageSketch.layout(this._key, {super.key, required this.tone})
    : _parts = null;

  PageSketch.build(PageBuild build, {super.key, required this.tone})
    : _key = build.key,
      _parts = {
        for (final (i, part) in StoreComponents.choices.keys.indexed)
          part: build.parts[i],
      };

  final String _key;
  final Map<String, String>? _parts;

  /// The colour of the page it stands for.
  final Color tone;

  @override
  Widget build(BuildContext context) => CustomPaint(
    painter: _Sheet(_key, _parts, tone),
    child: const SizedBox.expand(),
  );
}

class _Sheet extends CustomPainter {
  _Sheet(this.key, this.parts, this.tone);

  final String key;
  final Map<String, String>? parts;
  final Color tone;

  @override
  void paint(Canvas canvas, Size size) {
    final dark = parts?['body'] == 'midnight';
    final paper = switch (parts?['body']) {
      'midnight' => const Color(0xff1d1e26),
      'cream' => const Color(0xfffbf1df),
      _ => const Color(0xfffaf9f6),
    };
    // A dark sheet needs a lighter block of the same colour to be seen.
    final ink = dark ? Color.lerp(tone, Colors.white, 0.45)! : tone;
    Color of(_Is kind) => switch (kind) {
      _Is.tone || _Is.line => ink,
      _Is.wash => Color.lerp(paper, ink, dark ? 0.28 : 0.16)!,
      _Is.photo => Color.lerp(paper, ink, dark ? 0.5 : 0.4)!,
      _Is.words => dark ? const Color(0xffe9e8e3) : const Color(0xff3b3d3a),
      _Is.card || _Is.onTone => Colors.white,
      _Is.lime => const Color(0xffc9ee5b),
    };
    canvas
      ..save()
      ..scale(size.width / 60, size.height / 84)
      ..clipRect(const Rect.fromLTWH(0, 0, 60, 84))
      ..drawRect(const Rect.fromLTWH(0, 0, 60, 84), Paint()..color = paper);
    final paint = Paint()..isAntiAlias = true;
    final own = parts;
    for (final (x, y, w, h, kind, corner)
        in own == null ? _layout(key) : _built(own)) {
      final box = RRect.fromRectAndRadius(
        Rect.fromLTWH(x, y, w, h),
        Radius.circular(corner),
      );
      paint
        ..color = of(kind)
        ..style = kind == _Is.line ? PaintingStyle.stroke : PaintingStyle.fill
        ..strokeWidth = 0.8;
      canvas.drawRRect(box, paint);
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_Sheet old) => old.key != key || old.tone != tone;
}
