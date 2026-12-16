// =============================================================================
// AZAMAN AVATAR ART
//
// Original, drawn-in-code profile pictures for people who have no photo of
// their own (the demo build's contacts, and any place that wants an
// intentional picture instead of a bare initial). Nothing is downloaded: each
// picture is a flat illustration painted on a 100 x 100 canvas, a coloured
// ground with either a character (head and shoulders, with its own hair,
// headwear or glasses) or an object (a sun, a leaf, a football ...).
//
// Address:  art:person:<style>:<seed>      e.g. art:person:gele:3
//
// <style> is one of [AvatarArtStyle]; <seed> picks the ground colour and skin
// tone so two people of the same style still differ. The picture fills its
// box edge to edge; the caller crops it (squircle) like any other image.
// =============================================================================

import 'dart:math' as math;

import 'package:flutter/material.dart';

/// The picture styles. Characters first, then objects.
enum AvatarArtStyle {
  man,
  woman,
  gele,
  cap,
  glasses,
  braids,
  sun,
  leaf,
  football,
  headphones,
  moon,
  bird,
}

/// The art address for [style] with [seed].
String avatarArtUrl(AvatarArtStyle style, [int seed = 0]) =>
    'art:person:${style.name}:$seed';

/// Ground colours: a deep, a mid and a light tone of one hue each.
const List<List<Color>> _grounds = [
  [Color(0xFF1F4E5F), Color(0xFF2F7C8F)], // teal
  [Color(0xFF7A2E3A), Color(0xFFB4505F)], // rose
  [Color(0xFF3B3A7A), Color(0xFF6563C4)], // indigo
  [Color(0xFF8A5A12), Color(0xFFD39A2C)], // gold
  [Color(0xFF1F5A3A), Color(0xFF3F9867)], // green
  [Color(0xFF6A2E7A), Color(0xFFA55BB8)], // plum
  [Color(0xFF9A3B1A), Color(0xFFE0703F)], // terracotta
  [Color(0xFF244A8A), Color(0xFF4F86D6)], // blue
];

/// Skin tones (all warm browns, light to deep).
const List<Color> _skins = [
  Color(0xFF8D5A3B),
  Color(0xFF6B4129),
  Color(0xFFA9714B),
  Color(0xFF4E2F1E),
  Color(0xFF7B4B30),
];

const List<Color> _hairs = [
  Color(0xFF16100C),
  Color(0xFF2A1A12),
  Color(0xFF1B1B22),
];

/// Builds the picture for an `art:person:<style>:<seed>` address' parts.
Widget? azPersonArt(List<String> parts) {
  if (parts.length < 2) return null;
  final style = AvatarArtStyle.values.asNameMap()[parts[1]];
  if (style == null) return null;
  final seed = parts.length > 2 ? int.tryParse(parts[2]) ?? 0 : 0;
  return AzAvatarArt(style: style, seed: seed);
}

/// A drawn profile picture, filling its box.
class AzAvatarArt extends StatelessWidget {
  const AzAvatarArt({super.key, required this.style, this.seed = 0});

  final AvatarArtStyle style;
  final int seed;

  @override
  Widget build(BuildContext context) => RepaintBoundary(
    child: CustomPaint(
      painter: AzAvatarArtPainter(style: style, seed: seed),
      child: const SizedBox.expand(),
    ),
  );
}

class AzAvatarArtPainter extends CustomPainter {
  AzAvatarArtPainter({required this.style, required this.seed});

  final AvatarArtStyle style;
  final int seed;

  bool get _isCharacter => style.index <= AvatarArtStyle.braids.index;

  @override
  void paint(Canvas canvas, Size size) {
    final s = math.min(size.width, size.height) / 100;
    canvas.save();
    canvas.translate((size.width - 100 * s) / 2, (size.height - 100 * s) / 2);
    canvas.scale(s);

    final ground = _grounds[seed.abs() % _grounds.length];
    final skin = _skins[(seed.abs() ~/ 3) % _skins.length];
    final hair = _hairs[seed.abs() % _hairs.length];

    // Ground: a soft diagonal blend, with a calm arc of light.
    final rect = const Rect.fromLTWH(-4, -4, 108, 108);
    canvas.drawRect(
      rect,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: ground,
        ).createShader(rect),
    );
    canvas.drawCircle(
      const Offset(78, 20),
      34,
      Paint()..color = Colors.white.withValues(alpha: 0.10),
    );
    canvas.drawCircle(
      const Offset(16, 92),
      28,
      Paint()..color = Colors.black.withValues(alpha: 0.10),
    );

    if (_isCharacter) {
      _character(canvas, skin, hair, ground);
    } else {
      _object(canvas, ground);
    }
    canvas.restore();
  }

  // ── Characters ───────────────────────────────────────────────────────────

  void _character(Canvas canvas, Color skin, Color hair, List<Color> ground) {
    final skinP = Paint()..color = skin;
    final shade = Paint()..color = Colors.black.withValues(alpha: 0.14);
    final clothes = [
      const Color(0xFFF4EEE4),
      const Color(0xFF24303F),
      const Color(0xFFE8B84B),
      const Color(0xFFC8553D),
      const Color(0xFF2E7D6B),
    ][(seed.abs() ~/ 2) % 5];

    // Back hair first (long styles sit behind the head).
    if (style == AvatarArtStyle.woman) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          const Rect.fromLTWH(26, 28, 48, 56),
          const Radius.circular(24),
        ),
        Paint()..color = hair,
      );
    }
    if (style == AvatarArtStyle.braids) {
      for (var i = 0; i < 6; i++) {
        final x = 29.0 + i * 8.4;
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTWH(x - 2.6, 32, 5.2, 50 + (i % 2) * 6),
            const Radius.circular(3),
          ),
          Paint()..color = hair,
        );
      }
    }

    // Shoulders and neck.
    final body = Path()
      ..moveTo(8, 108)
      ..cubicTo(8, 78, 28, 70, 50, 70)
      ..cubicTo(72, 70, 92, 78, 92, 108)
      ..close();
    canvas.drawPath(body, Paint()..color = clothes);
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(43, 56, 14, 20),
        const Radius.circular(6),
      ),
      skinP,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(43, 56, 14, 8),
        const Radius.circular(4),
      ),
      shade,
    );
    // Collar notch.
    canvas.drawPath(
      Path()
        ..moveTo(42, 71)
        ..lineTo(50, 82)
        ..lineTo(58, 71)
        ..close(),
      skinP,
    );

    // Head.
    final head = Rect.fromCenter(
      center: const Offset(50, 42),
      width: 34,
      height: 40,
    );
    canvas.drawOval(head, skinP);

    // Hair / headwear on top.
    switch (style) {
      case AvatarArtStyle.man:
        canvas.drawPath(
          Path()
            ..moveTo(32, 40)
            ..cubicTo(30, 18, 70, 18, 68, 40)
            ..cubicTo(62, 31, 38, 31, 32, 40)
            ..close(),
          Paint()..color = hair,
        );
      case AvatarArtStyle.glasses:
        canvas.drawPath(
          Path()
            ..moveTo(32, 38)
            ..cubicTo(32, 16, 68, 16, 68, 38)
            ..cubicTo(60, 29, 40, 29, 32, 38)
            ..close(),
          Paint()..color = hair,
        );
        final frame = Paint()
          ..color = const Color(0xFF14181F)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.2;
        canvas.drawCircle(const Offset(42, 44), 6.2, frame);
        canvas.drawCircle(const Offset(58, 44), 6.2, frame);
        canvas.drawLine(const Offset(48.2, 44), const Offset(51.8, 44), frame);
      case AvatarArtStyle.cap:
        final capColor = ground.last;
        canvas.drawPath(
          Path()
            ..moveTo(31, 38)
            ..cubicTo(31, 14, 69, 14, 69, 38)
            ..close(),
          Paint()..color = Color.lerp(capColor, Colors.black, 0.25)!,
        );
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            const Rect.fromLTWH(30, 35, 46, 6),
            const Radius.circular(3),
          ),
          Paint()..color = Color.lerp(capColor, Colors.black, 0.4)!,
        );
      case AvatarArtStyle.woman:
        canvas.drawPath(
          Path()
            ..moveTo(31, 46)
            ..cubicTo(28, 16, 72, 16, 69, 46)
            ..cubicTo(66, 32, 54, 28, 44, 24)
            ..cubicTo(40, 32, 34, 36, 31, 46)
            ..close(),
          Paint()..color = hair,
        );
      case AvatarArtStyle.gele:
        // A folded head wrap in a bold colour, with a crest.
        final wrap = ground.last;
        canvas.drawPath(
          Path()
            ..moveTo(30, 40)
            ..cubicTo(26, 14, 74, 14, 70, 40)
            ..cubicTo(60, 32, 40, 32, 30, 40)
            ..close(),
          Paint()..color = wrap,
        );
        canvas.drawPath(
          Path()
            ..moveTo(38, 22)
            ..cubicTo(40, 6, 62, 4, 66, 18)
            ..cubicTo(58, 14, 50, 16, 38, 22)
            ..close(),
          Paint()..color = Color.lerp(wrap, Colors.white, 0.28)!,
        );
        canvas.drawPath(
          Path()
            ..moveTo(32, 33)
            ..cubicTo(44, 24, 58, 24, 68, 33),
          Paint()
            ..color = Colors.white.withValues(alpha: 0.35)
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.6,
        );
      case AvatarArtStyle.braids:
        canvas.drawPath(
          Path()
            ..moveTo(31, 40)
            ..cubicTo(30, 14, 70, 14, 69, 40)
            ..cubicTo(62, 28, 38, 28, 31, 40)
            ..close(),
          Paint()..color = hair,
        );
      default:
        break;
    }

    // Face: eyes and a quiet smile.
    final ink = Paint()..color = const Color(0xFF1A110C);
    if (style != AvatarArtStyle.glasses) {
      canvas.drawCircle(const Offset(43, 45), 1.9, ink);
      canvas.drawCircle(const Offset(57, 45), 1.9, ink);
    } else {
      canvas.drawCircle(const Offset(42, 44), 1.6, ink);
      canvas.drawCircle(const Offset(58, 44), 1.6, ink);
    }
    canvas.drawArc(
      Rect.fromCenter(center: const Offset(50, 54), width: 12, height: 7),
      0.2,
      math.pi - 0.4,
      false,
      Paint()
        ..color = const Color(0xFF3A1E14)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.8
        ..strokeCap = StrokeCap.round,
    );
  }

  // ── Objects ──────────────────────────────────────────────────────────────

  void _object(Canvas canvas, List<Color> ground) {
    const c = Offset(50, 50);
    final white = Paint()..color = Colors.white.withValues(alpha: 0.92);
    switch (style) {
      case AvatarArtStyle.sun:
        final ray = Paint()
          ..color = const Color(0xFFFFD66B)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 5
          ..strokeCap = StrokeCap.round;
        for (var i = 0; i < 12; i++) {
          final a = i * math.pi / 6;
          canvas.drawLine(
            c + Offset(math.cos(a), math.sin(a)) * 27,
            c + Offset(math.cos(a), math.sin(a)) * 38,
            ray,
          );
        }
        canvas.drawCircle(c, 20, Paint()..color = const Color(0xFFFFC93C));
        canvas.drawCircle(
          c + const Offset(-5, -5),
          9,
          Paint()..color = Colors.white.withValues(alpha: 0.25),
        );
      case AvatarArtStyle.leaf:
        final leaf = Path()
          ..moveTo(24, 76)
          ..cubicTo(18, 36, 50, 14, 80, 20)
          ..cubicTo(82, 54, 60, 82, 24, 76)
          ..close();
        canvas.drawPath(leaf, Paint()..color = const Color(0xFFBFE8B0));
        canvas.drawPath(
          Path()
            ..moveTo(24, 76)
            ..cubicTo(40, 56, 58, 40, 76, 24),
          Paint()
            ..color = const Color(0xFF2F7A4B)
            ..style = PaintingStyle.stroke
            ..strokeWidth = 3
            ..strokeCap = StrokeCap.round,
        );
        for (final t in [0.35, 0.55, 0.75]) {
          final p = Offset.lerp(const Offset(30, 70), const Offset(74, 26), t)!;
          canvas.drawLine(
            p,
            p + const Offset(12, 4),
            Paint()
              ..color = const Color(0xFF2F7A4B)
              ..strokeWidth = 2
              ..strokeCap = StrokeCap.round,
          );
        }
      case AvatarArtStyle.football:
        canvas.drawCircle(c, 29, white);
        final dark = Paint()..color = const Color(0xFF1B2230);
        final pent = Path();
        for (var i = 0; i < 5; i++) {
          final a = -math.pi / 2 + i * 2 * math.pi / 5;
          final p = c + Offset(math.cos(a), math.sin(a)) * 11;
          i == 0 ? pent.moveTo(p.dx, p.dy) : pent.lineTo(p.dx, p.dy);
        }
        pent.close();
        canvas.drawPath(pent, dark);
        for (var i = 0; i < 5; i++) {
          final a = -math.pi / 2 + i * 2 * math.pi / 5;
          final p1 = c + Offset(math.cos(a), math.sin(a)) * 11;
          final p2 = c + Offset(math.cos(a), math.sin(a)) * 21;
          canvas.drawLine(
            p1,
            p2,
            Paint()
              ..color = const Color(0xFF1B2230)
              ..strokeWidth = 2,
          );
          canvas.drawCircle(
            c + Offset(math.cos(a), math.sin(a)) * 26,
            4.2,
            dark,
          );
        }
      case AvatarArtStyle.headphones:
        final band = Paint()
          ..color = Colors.white
          ..style = PaintingStyle.stroke
          ..strokeWidth = 6
          ..strokeCap = StrokeCap.round;
        canvas.drawArc(
          Rect.fromCenter(center: const Offset(50, 54), width: 52, height: 52),
          math.pi,
          math.pi,
          false,
          band,
        );
        for (final x in [22.0, 78.0]) {
          canvas.drawRRect(
            RRect.fromRectAndRadius(
              Rect.fromCenter(center: Offset(x, 60), width: 14, height: 26),
              const Radius.circular(7),
            ),
            Paint()..color = const Color(0xFFFFC93C),
          );
        }
      case AvatarArtStyle.moon:
        canvas.drawCircle(c, 26, Paint()..color = const Color(0xFFFFE9A8));
        canvas.drawCircle(
          c + const Offset(12, -6),
          22,
          Paint()..color = ground.first,
        );
        for (final p in const [
          Offset(24, 24),
          Offset(78, 30),
          Offset(70, 78),
          Offset(22, 70),
        ]) {
          canvas.drawCircle(p, 2.2, white);
        }
      case AvatarArtStyle.bird:
        final body = Path()
          ..moveTo(20, 56)
          ..cubicTo(26, 30, 60, 26, 72, 44)
          ..cubicTo(80, 46, 84, 52, 86, 56)
          ..cubicTo(76, 56, 74, 58, 72, 62)
          ..cubicTo(60, 82, 30, 80, 20, 56)
          ..close();
        canvas.drawPath(body, Paint()..color = const Color(0xFFFFF1D6));
        canvas.drawPath(
          Path()
            ..moveTo(40, 54)
            ..cubicTo(48, 40, 62, 44, 66, 54)
            ..cubicTo(58, 66, 46, 64, 40, 54)
            ..close(),
          Paint()..color = Colors.black.withValues(alpha: 0.12),
        );
        canvas.drawCircle(
          const Offset(66, 46),
          2.2,
          Paint()..color = const Color(0xFF1B2230),
        );
        canvas.drawPath(
          Path()
            ..moveTo(84, 52)
            ..lineTo(94, 55)
            ..lineTo(84, 58)
            ..close(),
          Paint()..color = const Color(0xFFFFB02E),
        );
      default:
        break;
    }
  }

  @override
  bool shouldRepaint(AzAvatarArtPainter old) =>
      old.style != style || old.seed != seed;
}
