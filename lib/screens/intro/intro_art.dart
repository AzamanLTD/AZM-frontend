// =============================================================================
// AZAMAN — THE TOUR'S ILLUSTRATIONS, DRAWN IN CODE
//
// Five small scenes, one per page of the public tour. Every one is a
// CustomPainter driven by a single value `t` from 0 (the scene's first frame)
// to 1 (the scene at rest), so the tour can play them with its own clock and
// show them finished under reduced motion. No image files, no downloaded
// artwork: the colours come from the member's card palette and the page's
// upper tone, so they follow light and dark and the applied card.
//
// Design rules held here: flat fills (no glow, no shadow), squircle avatars,
// cedi amounts written as GH₵, and a tick only once a payment is confirmed.
// =============================================================================
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import 'package:azaman/theme/az_motion.dart';
import 'package:azaman/theme/az_text.dart';
import 'package:azaman/theme/balance_card_brand.dart';
import 'package:azaman/widgets/az_crate.dart';

/// The colours a scene is painted with.
@immutable
class IntroArtPalette {
  const IntroArtPalette({
    required this.dark,
    required this.ground,
    required this.ink,
    required this.inkSoft,
    required this.surface,
    required this.card,
    required this.success,
  });

  final bool dark;

  /// The upper tone the scene sits on.
  final Color ground;

  /// Lines and text drawn straight on the ground.
  final Color ink;
  final Color inkSoft;

  /// A step off the ground: chat bubbles, phone screens.
  final Color surface;

  /// The member's card colours.
  final AzamanCardPalette card;

  final Color success;

  @override
  bool operator ==(Object other) =>
      other is IntroArtPalette &&
      other.dark == dark &&
      other.ground == ground &&
      other.ink == ink &&
      other.inkSoft == inkSoft &&
      other.surface == surface &&
      other.card == card &&
      other.success == success;

  @override
  int get hashCode =>
      Object.hash(dark, ground, ink, inkSoft, surface, card, success);
}

/// Which scene a page shows.
enum IntroArt { chat, pay, verticals, susu, shield }

/// One scene, sized to the space it is given.
class IntroArtView extends StatelessWidget {
  const IntroArtView({
    super.key,
    required this.art,
    required this.t,
    required this.palette,
    required this.semanticLabel,
  });

  final IntroArt art;

  /// 0 = the scene's first frame, 1 = at rest.
  final double t;
  final IntroArtPalette palette;
  final String semanticLabel;

  @override
  Widget build(BuildContext context) {
    final Widget scene = switch (art) {
      IntroArt.chat => _paint(ChatToTransferPainter(t: t, palette: palette)),
      IntroArt.pay => _paint(PhoneToPhonePainter(t: t, palette: palette)),
      IntroArt.verticals => VerticalCrateArt(t: t, palette: palette),
      IntroArt.susu => _paint(SusuCirclePainter(t: t, palette: palette)),
      IntroArt.shield => _paint(ShieldPainter(t: t, palette: palette)),
    };
    return Semantics(
      image: true,
      label: semanticLabel,
      child: ExcludeSemantics(child: scene),
    );
  }

  Widget _paint(CustomPainter painter) => CustomPaint(
    key: ValueKey('intro-art-${art.name}'),
    painter: painter,
    child: const SizedBox.expand(),
  );
}

// ── Shared drawing helpers ──────────────────────────────────────────────────

/// Progress of [t] through the window [a]..[b], shaped by [curve].
double introInterval(
  double t,
  double a,
  double b, [
  Curve curve = Curves.linear,
]) {
  if (t <= a) return 0;
  if (t >= b) return 1;
  return curve.transform((t - a) / (b - a));
}

/// The scenes are drawn on a 300 x 240 board, scaled to fit and centred.
const Size _board = Size(300, 240);

void _fitBoard(Canvas canvas, Size size) {
  final s = math.min(size.width / _board.width, size.height / _board.height);
  canvas.translate(
    (size.width - _board.width * s) / 2,
    (size.height - _board.height * s) / 2,
  );
  canvas.scale(s);
}

Path _squircle(Rect r, double radius) => ContinuousRectangleBorder(
  borderRadius: BorderRadius.circular(radius * 2.1),
).getOuterPath(r);

void _text(
  Canvas canvas,
  String text,
  Offset at, {
  required Color color,
  double size = 12,
  FontWeight weight = FontWeight.w600,
  TextAlign align = TextAlign.left,
}) {
  final tp = TextPainter(
    text: TextSpan(
      text: text,
      style: TextStyle(
        fontFamily: AzText.uiFamily,
        fontSize: size,
        fontWeight: weight,
        color: color,
        height: 1.1,
        fontFeatures: AzText.tabular,
      ),
    ),
    textDirection: TextDirection.ltr,
    maxLines: 1,
  )..layout();
  final dx = switch (align) {
    TextAlign.center => -tp.width / 2,
    TextAlign.right => -tp.width,
    _ => 0.0,
  };
  tp.paint(canvas, at + Offset(dx, -tp.height / 2));
}

/// A squircle avatar with initials.
void _avatar(
  Canvas canvas,
  Offset centre,
  double size,
  String initials, {
  required Color fill,
  required Color ink,
}) {
  final r = Rect.fromCenter(center: centre, width: size, height: size);
  canvas.drawPath(_squircle(r, size * 0.3), Paint()..color = fill);
  _text(
    canvas,
    initials,
    centre,
    color: ink,
    size: size * 0.38,
    weight: FontWeight.w700,
    align: TextAlign.center,
  );
}

/// A rounded bar standing in for a line of text.
void _bar(Canvas canvas, Rect r, Color color) {
  canvas.drawRRect(
    RRect.fromRectAndRadius(r, Radius.circular(r.height / 2)),
    Paint()..color = color,
  );
}

Color _fade(Color c, double opacity) =>
    c.withValues(alpha: c.a * opacity.clamp(0.0, 1.0));

// ── 1. Your money, your people: chat bubbles become a cedi transfer ─────────

class ChatToTransferPainter extends CustomPainter {
  ChatToTransferPainter({required this.t, required this.palette});

  final double t;
  final IntroArtPalette palette;

  @override
  void paint(Canvas canvas, Size size) {
    _fitBoard(canvas, size);
    final p = palette;
    final card = p.card;

    // The friend's message arrives first, then the member's reply.
    final inA = introInterval(t, 0.0, 0.18, Curves.easeOutBack);
    final inB = introInterval(t, 0.1, 0.3, Curves.easeOutBack);
    // Then the reply turns into the transfer card.
    final m = introInterval(t, 0.36, 0.78, Curves.easeInOutCubic);
    final content = introInterval(t, 0.62, 0.92, Curves.easeOutCubic);

    // Friend: squircle avatar and a bubble, nudged up as the card grows.
    final lift = -18 * m;
    final dim = 1 - 0.45 * m;
    if (inA > 0) {
      canvas.save();
      canvas.translate(0, lift);
      const pivot = Offset(30, 72);
      canvas.translate(pivot.dx, pivot.dy);
      canvas.scale(inA.clamp(0.0, 1.2));
      canvas.translate(-pivot.dx, -pivot.dy);
      _avatar(
        canvas,
        const Offset(36, 56),
        28,
        'AM',
        fill: _fade(card.bright, dim),
        ink: _fade(card.inkPrimary, dim),
      );
      const bubble = Rect.fromLTWH(58, 34, 150, 44);
      canvas.drawPath(
        _squircle(bubble, 16),
        Paint()..color = _fade(p.surface, dim),
      );
      _bar(
        canvas,
        const Rect.fromLTWH(72, 46, 104, 8),
        _fade(p.inkSoft, 0.55 * dim),
      );
      _bar(
        canvas,
        const Rect.fromLTWH(72, 60, 70, 8),
        _fade(p.inkSoft, 0.4 * dim),
      );
      canvas.restore();
    }

    if (inB <= 0) return;

    // The reply bubble's rect grows into the card's rect.
    const from = Rect.fromLTWH(118, 96, 156, 42);
    const to = Rect.fromLTWH(36, 84, 228, 132);
    final rect = Rect.lerp(from, to, m)!;
    final radius = ui.lerpDouble(16, 22, m)!;

    canvas.save();
    final pivot = Offset(from.right, from.bottom);
    canvas.translate(pivot.dx, pivot.dy);
    canvas.scale(inB.clamp(0.0, 1.2));
    canvas.translate(-pivot.dx, -pivot.dy);
    final shape = _squircle(rect, radius);
    canvas.drawPath(
      shape,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Color.lerp(card.mid, card.bright, m)!,
            Color.lerp(card.mid, card.deep, m)!,
          ],
        ).createShader(rect),
    );

    // The bubble's own lines fade as it becomes a card.
    final lines = 1 - introInterval(m, 0, 0.4);
    if (lines > 0) {
      _bar(
        canvas,
        Rect.fromLTWH(rect.left + 14, rect.top + 12, rect.width * 0.56, 8),
        _fade(card.inkSecondary, lines),
      );
      _bar(
        canvas,
        Rect.fromLTWH(rect.left + 14, rect.top + 25, rect.width * 0.34, 8),
        _fade(card.inkTertiary, lines),
      );
    }

    if (content > 0) {
      final rise = 6 * (1 - content);
      final ink = _fade(card.inkPrimary, content);
      final soft = _fade(card.inkSecondary, content);
      _text(
        canvas,
        'Transfer in chat',
        Offset(rect.left + 18, rect.top + 22 + rise),
        color: soft,
        size: 11,
      );
      _avatar(
        canvas,
        Offset(rect.right - 30, rect.top + 26 + rise),
        28,
        'AM',
        fill: _fade(card.inkPrimary, 0.9 * content),
        ink: _fade(card.deep, content),
      );
      _text(
        canvas,
        'GH₵ 50.00',
        Offset(rect.left + 18, rect.top + 64 + rise),
        color: ink,
        size: 28,
        weight: FontWeight.w800,
      );
      _text(
        canvas,
        'To Ama, for lunch',
        Offset(rect.left + 18, rect.top + 94 + rise),
        color: soft,
        size: 11.5,
        weight: FontWeight.w500,
      );
      canvas.drawLine(
        Offset(rect.left + 18, rect.bottom - 18),
        Offset(rect.right - 18, rect.bottom - 18),
        Paint()
          ..color = _fade(card.inkDivider, content)
          ..strokeWidth = 1.2,
      );
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(ChatToTransferPainter old) =>
      old.t != t || old.palette != palette;
}

// ── 2. Pay anyone in cedi: phone to phone, tick only once confirmed ─────────

class PhoneToPhonePainter extends CustomPainter {
  PhoneToPhonePainter({required this.t, required this.palette});

  final double t;
  final IntroArtPalette palette;

  /// From this point of the scene the payment reads "Confirmed", and only
  /// from here may the tick appear.
  static const double confirmedAt = 0.84;

  static const Rect sender = Rect.fromLTWH(18, 70, 80, 150);
  static const Rect receiver = Rect.fromLTWH(202, 70, 80, 150);

  static Path travelPath() => Path()
    ..moveTo(sender.center.dx, sender.top + 6)
    ..cubicTo(80, -6, 220, -6, receiver.center.dx, receiver.top + 6);

  @override
  void paint(Canvas canvas, Size size) {
    _fitBoard(canvas, size);
    final p = palette;
    final card = p.card;

    final phones = introInterval(t, 0, 0.14, Curves.easeOutCubic);
    final lineDraw = introInterval(t, 0.08, 0.3, Curves.easeOutCubic);
    final travel = introInterval(t, 0.24, 0.7, Curves.easeInOutCubic);
    final arrived = t >= 0.7;
    final confirmed = t >= confirmedAt;
    final tick = introInterval(t, confirmedAt + 0.02, 0.98, Curves.easeOut);

    // Phones.
    for (final r in const [sender, receiver]) {
      final shifted = r.shift(Offset(0, 14 * (1 - phones)));
      canvas.drawPath(
        _squircle(shifted, 18),
        Paint()..color = _fade(p.surface, phones),
      );
      canvas.drawPath(
        _squircle(shifted, 18),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.4
          ..color = _fade(p.ink, 0.85 * phones),
      );
      _bar(
        canvas,
        Rect.fromCenter(
          center: Offset(shifted.center.dx, shifted.top + 12),
          width: 22,
          height: 4,
        ),
        _fade(p.inkSoft, 0.5 * phones),
      );
    }
    if (phones <= 0) return;

    _avatar(
      canvas,
      Offset(sender.center.dx, sender.top + 46),
      30,
      'KO',
      fill: card.mid,
      ink: card.inkPrimary,
    );
    _avatar(
      canvas,
      Offset(receiver.center.dx, receiver.top + 46),
      30,
      'AM',
      fill: card.bright,
      ink: card.inkPrimary,
    );

    // The amount waits on the sender's screen until it leaves.
    final waiting = 1 - introInterval(t, 0.22, 0.28);
    if (waiting > 0) {
      _text(
        canvas,
        'GH₵ 20.00',
        Offset(sender.center.dx, sender.top + 84),
        color: _fade(p.ink, waiting),
        size: 12,
        weight: FontWeight.w800,
        align: TextAlign.center,
      );
    }

    // The curved route, drawn in from the sender, dashed.
    final path = travelPath();
    final metric = path.computeMetrics().first;
    final dashPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2
      ..strokeCap = StrokeCap.round
      ..color = _fade(p.inkSoft, 0.55);
    final drawn = metric.length * lineDraw;
    for (double d = 0; d < drawn; d += 10) {
      canvas.drawPath(metric.extractPath(d, math.min(d + 5, drawn)), dashPaint);
    }

    // The amount travels along the route.
    final travelling = t >= 0.22 && !arrived;
    if (travelling) {
      final tangent = metric.getTangentForOffset(metric.length * travel)!;
      final pill = Rect.fromCenter(
        center: tangent.position,
        width: 84,
        height: 28,
      );
      canvas.drawPath(_squircle(pill, 12), Paint()..color = card.bright);
      _text(
        canvas,
        'GH₵ 20.00',
        pill.center,
        color: card.inkPrimary,
        size: 12,
        weight: FontWeight.w800,
        align: TextAlign.center,
      );
    }

    // The receiver: pending, then confirmed. Never a tick before that.
    final status = Offset(receiver.center.dx, receiver.top + 84);
    if (arrived && !confirmed) {
      _text(
        canvas,
        'GH₵ 20.00',
        status,
        color: p.ink,
        size: 12,
        weight: FontWeight.w800,
        align: TextAlign.center,
      );
      for (var i = 0; i < 3; i++) {
        canvas.drawCircle(
          Offset(receiver.center.dx - 10 + i * 10, receiver.top + 110),
          2.6,
          Paint()..color = _fade(p.inkSoft, 0.4 + 0.2 * i),
        );
      }
      _text(
        canvas,
        'Sending',
        Offset(receiver.center.dx, receiver.top + 130),
        color: p.inkSoft,
        size: 10,
        weight: FontWeight.w500,
        align: TextAlign.center,
      );
    }
    if (confirmed) {
      _text(
        canvas,
        '+GH₵ 20.00',
        status,
        color: p.ink,
        size: 12,
        weight: FontWeight.w800,
        align: TextAlign.center,
      );
      final c = Offset(receiver.center.dx, receiver.top + 110);
      canvas.drawCircle(c, 11, Paint()..color = p.success);
      final check = Path()
        ..moveTo(c.dx - 5, c.dy + 0.5)
        ..lineTo(c.dx - 1.5, c.dy + 4)
        ..lineTo(c.dx + 5.5, c.dy - 4);
      final m = check.computeMetrics().first;
      canvas.drawPath(
        m.extractPath(0, m.length * tick),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.4
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round
          ..color = const Color(0xFFFFFFFF),
      );
      _text(
        canvas,
        'Confirmed',
        Offset(receiver.center.dx, receiver.top + 130),
        color: p.ink,
        size: 10,
        weight: FontWeight.w700,
        align: TextAlign.center,
      );
    }
  }

  @override
  bool shouldRepaint(PhoneToPhonePainter old) =>
      old.t != t || old.palette != palette;
}

// ── 3. Eat, Shop, Stay, Ride, Fuel: the verticals flip past in a crate ──────

/// The five marketplace verticals, each with its own small drawing.
enum IntroVertical {
  eat('Eat', BalanceCardVariant.green),
  shop('Shop', BalanceCardVariant.dark),
  stay('Stay', BalanceCardVariant.blue),
  ride('Ride', BalanceCardVariant.red),
  fuel('Fuel', BalanceCardVariant.plum);

  const IntroVertical(this.label, this.variant);
  final String label;

  /// Eat, Shop, Stay and Ride keep the fixed category mapping
  /// ([kVerticalCardVariant]); Fuel takes the remaining palette.
  final BalanceCardVariant variant;
}

/// The crate of verticals. While the scene plays it flips from Eat to Fuel;
/// a person can also flip it by hand.
class VerticalCrateArt extends StatefulWidget {
  const VerticalCrateArt({super.key, required this.t, required this.palette});

  final double t;
  final IntroArtPalette palette;

  @override
  State<VerticalCrateArt> createState() => _VerticalCrateArtState();
}

class _VerticalCrateArtState extends State<VerticalCrateArt> {
  final AzCrateController _crate = AzCrateController(viewportFraction: 0.46);
  int _shown = 0;

  /// The vertical the scene has reached at [t]; null under reduced motion,
  /// where the crate rests on Eat and moves only by hand.
  int? _targetFor(double t) {
    if (!AzMotion.of(context).travel) return null;
    if (t <= 0 || t >= 1) return null;
    final step = introInterval(t, 0.12, 0.88);
    return (step * (IntroVertical.values.length - 1)).round();
  }

  @override
  void didUpdateWidget(VerticalCrateArt oldWidget) {
    super.didUpdateWidget(oldWidget);
    final target = _targetFor(widget.t);
    if (target == null || target == _shown) return;
    _shown = target;
    final tokens = AzMotion.tokens(context);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _crate.animateTo(target, duration: tokens.base, curve: tokens.decelerate);
    });
  }

  @override
  void dispose() {
    _crate.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final h = math.min(constraints.maxHeight, 210.0);
        final cardH = h - 16;
        final cardW = math.min(cardH * 0.8, 150.0);
        return Center(
          child: AzCrate<IntroVertical>(
            key: const ValueKey('intro-vertical-crate'),
            controller: _crate,
            height: h,
            maxTilt: 0.55,
            clearOnSelect: false,
            items: IntroVertical.values,
            semanticLabelOf: (v) => v.label,
            itemBuilder: (context, v, state) => _VerticalCard(
              vertical: v,
              width: cardW,
              height: cardH,
              dark: widget.palette.dark,
            ),
          ),
        );
      },
    );
  }
}

class _VerticalCard extends StatelessWidget {
  const _VerticalCard({
    required this.vertical,
    required this.width,
    required this.height,
    required this.dark,
  });

  final IntroVertical vertical;
  final double width;
  final double height;
  final bool dark;

  @override
  Widget build(BuildContext context) {
    final palette = kCardPalettes[vertical.variant]!;
    return Container(
      key: ValueKey('intro-vertical-${vertical.name}'),
      width: width,
      height: height,
      decoration: ShapeDecoration(
        shape: ContinuousRectangleBorder(
          borderRadius: BorderRadius.circular(48),
        ),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [palette.bright, palette.deep],
        ),
      ),
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 12),
      child: Column(
        children: [
          Expanded(
            child: CustomPaint(
              painter: VerticalGlyphPainter(
                vertical: vertical,
                ink: palette.inkPrimary,
              ),
              child: const SizedBox.expand(),
            ),
          ),
          const SizedBox(height: 6),
          Text(
            vertical.label,
            maxLines: 1,
            textScaler: TextScaler.noScaling,
            style: AzText.title.copyWith(
              color: palette.inkPrimary,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }
}

/// Plate, bag, key, coach and pump, on a 100 x 100 board.
class VerticalGlyphPainter extends CustomPainter {
  VerticalGlyphPainter({required this.vertical, required this.ink});

  final IntroVertical vertical;
  final Color ink;

  @override
  void paint(Canvas canvas, Size size) {
    final s = math.min(size.width, size.height) / 100;
    canvas.translate((size.width - 100 * s) / 2, (size.height - 100 * s) / 2);
    canvas.scale(s);
    final line = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 4.5
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..color = ink;
    final fill = Paint()..color = ink;
    final soft = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3
      ..color = ink.withValues(alpha: 0.45);

    switch (vertical) {
      case IntroVertical.eat:
        canvas.drawCircle(const Offset(50, 54), 28, line);
        canvas.drawCircle(const Offset(50, 54), 17, soft);
        // Fork.
        canvas.drawLine(const Offset(12, 30), const Offset(12, 84), line);
        for (final x in const [7.0, 12.0, 17.0]) {
          canvas.drawLine(Offset(x, 22), Offset(x, 36), line);
        }
        // Knife.
        canvas.drawLine(const Offset(88, 22), const Offset(88, 84), line);
        canvas.drawPath(
          Path()
            ..moveTo(88, 22)
            ..quadraticBezierTo(96, 34, 88, 52),
          line,
        );
        // Steam.
        for (final x in const [42.0, 58.0]) {
          canvas.drawPath(
            Path()
              ..moveTo(x, 18)
              ..cubicTo(x - 5, 13, x + 5, 9, x, 4),
            soft,
          );
        }
      case IntroVertical.shop:
        final body = Path()
          ..moveTo(20, 36)
          ..lineTo(80, 36)
          ..lineTo(84, 88)
          ..lineTo(16, 88)
          ..close();
        canvas.drawPath(body, line);
        canvas.drawPath(
          Path()
            ..moveTo(36, 46)
            ..lineTo(36, 30)
            ..arcToPoint(
              const Offset(64, 30),
              radius: const Radius.circular(14),
            )
            ..lineTo(64, 46),
          line,
        );
        canvas.drawCircle(const Offset(36, 48), 3.5, fill);
        canvas.drawCircle(const Offset(64, 48), 3.5, fill);
      case IntroVertical.stay:
        canvas.drawCircle(const Offset(30, 50), 18, line);
        canvas.drawCircle(const Offset(30, 50), 6, soft);
        canvas.drawLine(const Offset(48, 50), const Offset(90, 50), line);
        canvas.drawLine(const Offset(76, 50), const Offset(76, 64), line);
        canvas.drawLine(const Offset(86, 50), const Offset(86, 60), line);
        // A room tag on the ring.
        canvas.drawPath(
          _squircle(const Rect.fromLTWH(18, 74, 26, 18), 5),
          soft,
        );
      case IntroVertical.ride:
        final body = _squircle(const Rect.fromLTWH(8, 24, 84, 50), 12);
        canvas.drawPath(body, line);
        for (var i = 0; i < 4; i++) {
          canvas.drawPath(
            _squircle(Rect.fromLTWH(16 + i * 17.0, 32, 12, 14), 3),
            Paint()..color = ink.withValues(alpha: 0.5),
          );
        }
        canvas.drawLine(const Offset(8, 58), const Offset(92, 58), soft);
        for (final x in const [28.0, 72.0]) {
          canvas.drawCircle(Offset(x, 76), 9, fill);
          canvas.drawCircle(
            Offset(x, 76),
            3.5,
            Paint()..color = const Color(0x66000000),
          );
        }
      case IntroVertical.fuel:
        final pump = _squircle(const Rect.fromLTWH(18, 18, 40, 68), 8);
        canvas.drawPath(pump, line);
        canvas.drawPath(
          _squircle(const Rect.fromLTWH(25, 26, 26, 16), 4),
          Paint()..color = ink.withValues(alpha: 0.5),
        );
        canvas.drawLine(const Offset(10, 88), const Offset(66, 88), line);
        canvas.drawPath(
          Path()
            ..moveTo(58, 34)
            ..lineTo(70, 34)
            ..quadraticBezierTo(80, 34, 80, 44)
            ..lineTo(80, 68)
            ..quadraticBezierTo(80, 76, 72, 76),
          line,
        );
        canvas.drawPath(
          _squircle(const Rect.fromLTWH(74, 20, 12, 18), 3),
          fill,
        );
    }
  }

  @override
  bool shouldRepaint(VerticalGlyphPainter old) =>
      old.vertical != vertical || old.ink != ink;
}

// ── 4. Save together: a Susu circle fills slice by slice ────────────────────

class SusuCirclePainter extends CustomPainter {
  SusuCirclePainter({required this.t, required this.palette});

  final double t;
  final IntroArtPalette palette;

  static const int members = 6;
  static const List<String> initials = ['AM', 'KO', 'EA', 'YB', 'NK', 'AD'];

  /// GH₵ per member per round, so the pot is a real sum of what was paid.
  static const int share = 50;

  @override
  void paint(Canvas canvas, Size size) {
    _fitBoard(canvas, size);
    final p = palette;
    final card = p.card;
    const c = Offset(150, 120);
    const pieR = 62.0;
    const ringR = 78.0;

    final appear = introInterval(t, 0, 0.12, Curves.easeOutCubic);
    const sweep = 2 * math.pi / members;
    const start = -math.pi / 2;

    // Track of the progress ring and the empty circle.
    canvas.drawCircle(
      c,
      ringR,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 6
        ..color = _fade(p.inkSoft, 0.18 * appear),
    );
    canvas.drawCircle(c, pieR, Paint()..color = _fade(p.surface, appear));

    var filled = 0.0;
    for (var i = 0; i < members; i++) {
      final a = 0.14 + i * 0.12;
      final f = introInterval(t, a, a + 0.12, Curves.easeOutCubic);
      filled += f;
      if (f <= 0) continue;
      final from = start + i * sweep;
      canvas.drawArc(
        Rect.fromCircle(center: c, radius: pieR),
        from,
        sweep * f,
        true,
        Paint()..color = i.isEven ? card.bright : card.mid,
      );
    }
    // Hairline gaps between the slices, in the ground colour.
    for (var i = 0; i < members; i++) {
      final angle = start + i * sweep;
      canvas.drawLine(
        c,
        c + Offset(math.cos(angle), math.sin(angle)) * pieR,
        Paint()
          ..strokeWidth = 2
          ..color = _fade(p.ground, appear),
      );
    }

    // Progress ring: how much of the round has been paid in.
    final progress = filled / members;
    if (progress > 0) {
      canvas.drawArc(
        Rect.fromCircle(center: c, radius: ringR),
        start,
        2 * math.pi * progress,
        false,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 6
          ..strokeCap = StrokeCap.round
          ..color = p.ink,
      );
    }

    // Centre: the pot so far, a real sum of the paid slices.
    final paid = (filled + 0.001).floor().clamp(0, members);
    canvas.drawCircle(c, 36, Paint()..color = _fade(p.ground, appear));
    _text(
      canvas,
      'GH₵ ${paid * share}',
      c + const Offset(0, -6),
      color: _fade(p.ink, appear),
      size: 12,
      weight: FontWeight.w800,
      align: TextAlign.center,
    );
    _text(
      canvas,
      '$paid of $members',
      c + const Offset(0, 11),
      color: _fade(p.inkSoft, appear),
      size: 9.5,
      weight: FontWeight.w500,
      align: TextAlign.center,
    );

    // Members around the circle, in squircles.
    for (var i = 0; i < members; i++) {
      final mid = start + (i + 0.5) * sweep;
      final pos = c + Offset(math.cos(mid), math.sin(mid)) * 101;
      final show = introInterval(t, i * 0.02, 0.12 + i * 0.02);
      if (show <= 0) continue;
      final paidThis = introInterval(t, 0.14 + i * 0.12, 0.26 + i * 0.12) >= 1;
      _avatar(
        canvas,
        pos,
        26,
        initials[i],
        fill: _fade(paidThis ? card.bright : p.surface, show),
        ink: _fade(paidThis ? card.inkPrimary : p.ink, show),
      );
    }
  }

  @override
  bool shouldRepaint(SusuCirclePainter old) =>
      old.t != t || old.palette != palette;
}

// ── 5. Safe by design: a verification shield builds itself ──────────────────

class ShieldPainter extends CustomPainter {
  ShieldPainter({required this.t, required this.palette});

  final double t;
  final IntroArtPalette palette;

  static Path shield() => Path()
    ..moveTo(150, 18)
    ..cubicTo(170, 32, 194, 40, 218, 42)
    ..lineTo(216, 116)
    ..cubicTo(212, 168, 186, 198, 150, 222)
    ..cubicTo(114, 198, 88, 168, 84, 116)
    ..lineTo(82, 42)
    ..cubicTo(106, 40, 130, 32, 150, 18)
    ..close();

  @override
  void paint(Canvas canvas, Size size) {
    _fitBoard(canvas, size);
    final p = palette;
    final card = p.card;

    final outline = introInterval(t, 0, 0.42, Curves.easeInOutCubic);
    final fill = introInterval(t, 0.36, 0.56, Curves.easeOut);
    final inner = introInterval(t, 0.5, 0.72, Curves.easeOutBack);
    final rows = introInterval(t, 0.66, 0.86, Curves.easeOutCubic);
    final lock = introInterval(t, 0.82, 1, Curves.easeOutBack);

    final path = shield();
    if (fill > 0) {
      final bounds = path.getBounds();
      canvas.drawPath(
        path,
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [_fade(card.bright, fill), _fade(card.deep, fill)],
          ).createShader(bounds),
      );
    }
    final metric = path.computeMetrics().first;
    canvas.drawPath(
      metric.extractPath(0, metric.length * outline),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 4
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..color = p.ink,
    );

    // An ID card inside the shield: who the account belongs to.
    if (inner > 0) {
      canvas.save();
      const centre = Offset(150, 108);
      canvas.translate(centre.dx, centre.dy);
      canvas.scale(inner.clamp(0.0, 1.2));
      canvas.translate(-centre.dx, -centre.dy);
      final id = Rect.fromCenter(center: centre, width: 92, height: 60);
      canvas.drawPath(_squircle(id, 12), Paint()..color = card.inkPrimary);
      _avatar(
        canvas,
        Offset(id.left + 22, id.center.dy),
        28,
        'KO',
        fill: card.mid,
        ink: card.inkPrimary,
      );
      canvas.restore();
      if (rows > 0) {
        final x = id.left + 44;
        _bar(
          canvas,
          Rect.fromLTWH(x, id.top + 16, 36 * rows, 7),
          _fade(card.deep, 0.75),
        );
        _bar(
          canvas,
          Rect.fromLTWH(x, id.top + 28, 28 * rows, 6),
          _fade(card.deep, 0.45),
        );
        _bar(
          canvas,
          Rect.fromLTWH(x, id.top + 39, 20 * rows, 6),
          _fade(card.deep, 0.45),
        );
      }
    }

    // A padlock settles at the foot of the shield.
    if (lock > 0) {
      canvas.save();
      const centre = Offset(150, 172);
      canvas.translate(centre.dx, centre.dy);
      canvas.scale(lock.clamp(0.0, 1.2));
      canvas.translate(-centre.dx, -centre.dy);
      final body = Rect.fromCenter(
        center: centre + const Offset(0, 4),
        width: 30,
        height: 22,
      );
      canvas.drawPath(
        Path()
          ..moveTo(body.left + 7, body.top)
          ..lineTo(body.left + 7, body.top - 6)
          ..arcToPoint(
            Offset(body.right - 7, body.top - 6),
            radius: const Radius.circular(8),
          )
          ..lineTo(body.right - 7, body.top),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 3.4
          ..color = card.inkPrimary,
      );
      canvas.drawPath(_squircle(body, 6), Paint()..color = card.inkPrimary);
      canvas.drawCircle(body.center, 3, Paint()..color = card.deep);
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(ShieldPainter old) => old.t != t || old.palette != palette;
}
