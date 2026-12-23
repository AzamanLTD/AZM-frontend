// =============================================================================
// AZAMAN — THE TOUR'S ILLUSTRATIONS, DRAWN IN CODE
//
// Five scenes share the public tour clock. Each is driven by a value `t` from 0 (the scene's first frame)
// to 1 (the scene at rest), so the tour can play them with its own clock and
// show them finished under reduced motion. The sticker and portraits are local
// artwork. The colours come from the member's card palette and the page's
// upper tone, so they follow light and dark and the applied card.
//
// Design rules held here: flat fills (no glow, no shadow), squircle avatars,
// cedi amounts written as GH₵, and a tick only once a payment is confirmed.
// =============================================================================
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/widgets/chat/chat_document_card.dart';
import 'package:azaman/widgets/chat/chat_tone.dart';
import 'package:azaman/widgets/sticker_sheet.dart';

import 'package:azaman/theme/az_motion.dart';
import 'package:azaman/theme/az_text.dart';
import 'package:azaman/theme/balance_card_brand.dart';
import 'package:azaman/widgets/az_crate.dart';
import 'package:azaman/widgets/send/send_party.dart';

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
enum IntroArt { chat, pay, verticals, group, network }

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
      IntroArt.chat => _SocialScene(t: t, group: false),
      IntroArt.pay => ReceiptScene(key: const ValueKey('intro-art-pay'), t: t),
      IntroArt.verticals => VerticalCrateArt(t: t, palette: palette),
      IntroArt.group => _SocialScene(t: t, group: true),
      IntroArt.network => _paint(NetworkPainter(t: t, palette: palette)),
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

/// A local illustration with no account, order, or payment actions.
class ReceiptScene extends ConsumerWidget {
  const ReceiptScene({super.key, required this.t});
  final double t;
  static const confirmedAt = .84;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tone = ChatTone.of(ref.watch(themeProvider));
    final confirmed = t >= confirmedAt;
    Widget beat(double start, Widget child) {
      final p = introInterval(t, start, start + .16, Curves.easeOutCubic);
      return Opacity(
        opacity: p,
        child: Transform.translate(
          offset: Offset(0, (1 - p) * 14),
          child: Transform.scale(scale: .94 + .06 * p, child: child),
        ),
      );
    }

    Widget message(String text, bool mine) => Align(
      alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
      child: Container(
        margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        decoration: BoxDecoration(
          color: mine ? tone.outgoingFill : tone.incomingFill,
          borderRadius: BorderRadius.circular(21).copyWith(
            bottomRight: Radius.circular(mine ? 5 : 21),
            bottomLeft: Radius.circular(mine ? 21 : 5),
          ),
          border: Border.all(color: tone.groundInk.withValues(alpha: .13)),
        ),
        child: Text(
          text,
          style: TextStyle(
            fontSize: 16,
            fontWeight: FontWeight.w600,
            color: mine ? tone.outgoingInk : tone.incomingInk,
          ),
        ),
      ),
    );
    return IgnorePointer(
      child: FittedBox(
        fit: BoxFit.contain,
        child: MediaQuery.withNoTextScaling(
          child: SizedBox(
            width: 344,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                beat(0, message('Dinner was great!', false)),
                beat(.19, message("Here's my share.", true)),
                beat(
                  .38,
                  ChatDocumentCard(
                    issuer: const ChatDocIssuer.person(
                      name: 'Kojo',
                      avatarUrl: 'art:person:headphones:6',
                    ),
                    docLabel: 'Example receipt',
                    tone: tone,
                    amountText: 'GH\u20b5 20.00',
                    fromMe: true,
                    zigzag: true,
                    status: confirmed
                        ? const ChatDocStatus.confirmed('Confirmed')
                        : const ChatDocStatus.waiting('Waiting'),
                    sealConfirmed: confirmed,
                  ),
                ),
                beat(.68, message('Checked my account. Got it!', false)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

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

/// The two halves grow from the stem. Static geometry keeps the resting
/// illustration identical at every motion tier.
class NetworkPainter extends CustomPainter {
  const NetworkPainter({required this.t, required this.palette});
  final double t;
  final IntroArtPalette palette;
  static const nodes = <Offset>[
    Offset(8, 179),
    Offset(27, 201),
    Offset(53, 196),
    Offset(67, 179),
    Offset(92, 171),
    Offset(101, 148),
    Offset(115, 131),
    Offset(111, 101),
    Offset(98, 89),
    Offset(96, 64),
    Offset(73, 48),
    Offset(61, 48),
    Offset(48, 31),
    Offset(24, 27),
    Offset(9, 41),
    Offset(9, 75),
    Offset(8, 108),
    Offset(9, 142),
    Offset(34, 162),
    Offset(63, 155),
    Offset(85, 126),
    Offset(60, 110),
    Offset(32, 126),
    Offset(37, 86),
    Offset(67, 76),
    Offset(37, 57),
    Offset(75, 98),
    Offset(35, 183),
  ];
  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    _fitBoard(canvas, size);
    canvas.translate(150, 5);
    final blue = palette.dark
        ? const Color(0xff47c6ff)
        : const Color(0xff2445d9);
    final teal = palette.dark
        ? const Color(0xff72efcc)
        : const Color(0xff00867b);
    for (final side in [-1, 1]) {
      canvas.save();
      canvas.scale(side.toDouble(), 1);
      final paint = Paint()..strokeCap = StrokeCap.round;
      double phase(Offset p) =>
          ((204 - p.dy) / 245 + p.dx / 800 + (side == 1 ? 0.025 : 0)) * .85;
      for (var i = 0; i < nodes.length; i++) {
        final a = nodes[i];
        for (var j = i + 1; j < nodes.length; j++) {
          final b = nodes[j];
          if ((a - b).distance > 43 && !(i == 0 && j == 17)) continue;
          final from = phase(a) < phase(b) ? a : b;
          final end = from == a ? b : a;
          final progress = introInterval(t, phase(from), phase(end) + .12);
          if (progress == 0) continue;
          paint
            ..strokeWidth = j == i + 1 ? 2.3 : 1.35
            ..color = blue.withValues(alpha: j == i + 1 ? 0.82 : .37);
          canvas.drawLine(from, Offset.lerp(from, end, progress)!, paint);
          if (progress < 1) {
            canvas.drawCircle(
              Offset.lerp(from, end, progress)!,
              2.7,
              paint..color = teal,
            );
          }
        }
      }
      for (var i = 0; i < nodes.length; i++) {
        final a = nodes[i];
        final p = introInterval(t, phase(a), phase(a) + .15, Curves.easeOut);
        final r = (i % 4 == 0 ? 5.6 : 3.4) * p;
        canvas.drawCircle(a, r + 1.2 * p, paint..color = palette.ground);
        canvas.drawCircle(a, r, paint..color = i % 4 == 0 ? teal : blue);
      }
      canvas.restore();
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(NetworkPainter old) =>
      old.t != t || old.palette != palette;
}

class _SocialScene extends StatelessWidget {
  const _SocialScene({required this.t, required this.group});
  final double t;
  final bool group;
  @override
  Widget build(BuildContext context) {
    const faces = [
      'woman:1',
      'headphones:6',
      'gele:5',
      'cap:7',
      'glasses:4',
      'man:11',
    ];
    const names = ['Ama', 'Kojo', 'Esi', 'Kwesi', 'Nana', 'Yaw'];
    Widget place(double x, double y, int order, Widget child) {
      final p = introInterval(
        t,
        order * .065,
        .43 + order * .065,
        Curves.easeOutCubic,
      );
      return Positioned(
        left: x,
        top: y,
        child: Opacity(
          opacity: p,
          child: Transform.translate(
            offset: Offset(0, 18 * (1 - p)),
            child: Transform.scale(scale: .78 + .22 * p, child: child),
          ),
        ),
      );
    }

    Widget face(int i, double size) => AzSquircleAvatar(
      size: size,
      name: names[i],
      url: 'art:person:${faces[i]}',
    );
    Widget label(int i, Color c) => DecoratedBox(
      decoration: BoxDecoration(
        color: c,
        borderRadius: BorderRadius.circular(18),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 5),
        child: Text(
          names[i],
          textScaler: TextScaler.noScaling,
          style: const TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w700,
            color: Colors.white,
          ),
        ),
      ),
    );
    return FittedBox(
      child: SizedBox(
        width: 340,
        height: 300,
        child: Stack(
          children: [
            Positioned.fill(child: CustomPaint(painter: _ThreadPath(t, group))),
            if (group) ...[
              for (var i = 0; i < 6; i++)
                place(
                  139 + 119 * math.cos(i * math.pi / 3),
                  119 + 109 * math.sin(i * math.pi / 3),
                  i,
                  face(i, 62),
                ),
              place(
                125,
                104,
                6,
                const PersonalSticker(
                  'assets/stickers/packs/ResistanceDog-02.tgs',
                  size: 90,
                  loop: false,
                ),
              ),
            ] else ...[
              place(21, 39, 0, face(0, 83)),
              place(95, 22, 1, label(0, const Color(0xff304fe1))),
              place(238, 151, 3, face(1, 86)),
              place(190, 229, 4, label(1, const Color(0xffbd2669))),
              place(54, 218, 5, face(2, 47)),
              place(249, 32, 2, face(3, 45)),
              place(
                107,
                76,
                3,
                Transform.rotate(
                  angle: -.22 * (1 - t),
                  child: const PersonalSticker(
                    'assets/stickers/packs/BoysClub-05.tgs',
                    size: 126,
                    loop: false,
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _ThreadPath extends CustomPainter {
  const _ThreadPath(this.t, this.group);
  final double t;
  final bool group;
  @override
  void paint(Canvas canvas, Size size) {
    final path = group
        ? (Path()..addOval(
            Rect.fromCenter(
              center: const Offset(170, 150),
              width: 238,
              height: 218,
            ),
          ))
        : (Path()
            ..moveTo(0, 188)
            ..cubicTo(111, 0, 190, 318, 340, 102));
    final metric = path.computeMetrics().first;
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.4
      ..strokeCap = StrokeCap.round
      ..color = const Color(0xff478bf7);
    for (double i = 0; i < metric.length * introInterval(t, 0, .7); i += 11) {
      canvas.drawPath(metric.extractPath(i, i + 5), paint);
    }
  }

  @override
  bool shouldRepaint(_ThreadPath old) => old.t != t || old.group != group;
}
