// =============================================================================
// AZAMAN VERTICAL ART
//
// Our own pictures for places that have no photo of their own: a store cover,
// a dish tile, a room tile. Each vertical has its own scene, built from the
// Blender renders under assets/render (Eat dining room, Shop store, Stay
// facade and rooms) and the Ride and Fuel station renders, standing on a
// soft ground in the vertical's colour. It is an illustration and reads as
// one: it never stands in for a merchant's photo, and a real photo always
// wins over it.
//
// Addresses. Any image slot that takes a URL also takes one of these:
//
//   art:<vertical>[:<seed>]     a vertical's scene, e.g. art:eat:3
//   art:dish:<kind>[:<seed>]    one kind of dish on a tile, e.g. art:dish:rice
//   art:room:<kind>[:<seed>]    one kind of room, e.g. art:room:suite:4
//   art:person:<style>[:<seed>] a drawn profile picture, e.g. art:person:gele:3
//
// The seed picks the ground tone and whether the picture is mirrored, so two
// neighbouring tiles of the same kind do not look identical.
// =============================================================================

import 'package:flutter/material.dart';
import 'catalogue_fashion_art.dart';
import 'dart:math' as math;

import 'package:azaman/visual/az_avatar_art.dart' show azPersonArt;
import 'package:azaman/marketplace/experiences/hotel/stay_room_render.dart'
    show StayRoomKind, kStayFacadeAsset, stayRoomAsset;
import 'package:azaman/marketplace/experiences/restaurant/eat_renders.dart'
    show EatDishKind, eatDishAsset, eatDishKindFor, kEatDiningAsset;
import 'package:azaman/marketplace/portholes/porthole_scene.dart';
import 'package:azaman/marketplace/shop/shop_storefront_render.dart'
    show ShopGoodsKind, shopGoodsAsset;
import 'package:azaman/marketplace/portholes/porthole_vertical.dart';

const String kArtScheme = 'art:';

/// True when [url] is one of our own art addresses.
bool isArtUrl(String? url) => url != null && url.startsWith(kArtScheme);

/// The art address of [vertical]'s scene.
String artUrlFor(PortholeVertical vertical, [int seed = 0]) =>
    '$kArtScheme${vertical.name}:$seed';

/// The art address for a business category wire (FOOD_BEVERAGE, RETAIL ...).
String artUrlForCategory(String? wire, [int seed = 0]) =>
    artUrlFor(portholeVerticalForWire(wire), seed);

/// Which vertical a business category wire belongs to. Unknown wires fall
/// back to Shop, the general store.
PortholeVertical portholeVerticalForWire(String? wire) {
  switch (wire) {
    case 'FOOD_BEVERAGE':
      return PortholeVertical.eat;
    case 'HOSPITALITY':
    case 'REAL_ESTATE':
      return PortholeVertical.stay;
    case 'FUEL':
      return PortholeVertical.fuel;
    case 'LOGISTICS':
      return PortholeVertical.ride;
    default:
      return PortholeVertical.shop;
  }
}

/// A stable small number from [text], for [seed]s.
int artSeedOf(String text) {
  var h = 0;
  for (final u in text.codeUnits) {
    h = (h * 31 + u) & 0x7fffffff;
  }
  return h;
}

/// The art address of the illustration for a dish of this name.
String artDishUrlFor(String name, int seed) =>
    '${kArtScheme}dish:${(eatDishKindFor(name)?.name ?? 'bowl')}:$seed';

/// Builds the art for an `art:` address, or null when it is not one.
Widget? azArtFromUrl(String? url, {BoxFit fit = BoxFit.cover}) {
  if (!isArtUrl(url)) return null;
  final parts = url!.substring(kArtScheme.length).split(':');
  final head = parts.first;
  int seedAt(int i) => parts.length > i ? int.tryParse(parts[i]) ?? 0 : 0;
  if (head == 'person') return azPersonArt(parts);
  if (url == 'art:stay:event:jazz' || url == 'art:stay:event:sunset') {
    return RepaintBoundary(
      child: CustomPaint(
        painter: _EventPoster(jazz: parts.last == 'jazz'),
        child: const SizedBox.expand(),
      ),
    );
  }
  if (head == 'dish' && parts.length >= 2) {
    final kind = EatDishKind.values.asNameMap()[parts[1]];
    if (kind != null) return AzDishArt(kind: kind, seed: seedAt(2));
  }
  if (head == 'room' && parts.length >= 2) {
    final kind = StayRoomKind.values.asNameMap()[parts[1]];
    if (kind != null) return AzRoomArt(kind: kind, seed: seedAt(2));
  }
  if (head == 'goods' && parts.length >= 2) {
    final kind = ShopGoodsKind.values.asNameMap()[parts[1]];
    final view = seedAt(2);
    if (kind == ShopGoodsKind.fashion && view >= 1 && view <= 9 && view != 3) {
      return RepaintBoundary(
        child: CustomPaint(
          painter: CatalogueFashionArt(view),
          child: const SizedBox.expand(),
        ),
      );
    }
    if (kind != null) return AzGoodsArt(kind: kind, seed: view);
  }
  if (head == 'logo' && parts.length >= 2) {
    final v = PortholeVertical.values.asNameMap()[parts[1]];
    if (v != null) return AzLogoArt(vertical: v, seed: seedAt(2));
  }
  final vertical = PortholeVertical.values.asNameMap()[head];
  if (vertical != null) {
    return AzVerticalArt(vertical: vertical, seed: seedAt(1));
  }
  return null;
}

/// Original artwork for the two offline event listings. Keep the subject
/// above the lower third so the viewer caption never covers it.
class _EventPoster extends CustomPainter {
  const _EventPoster({required this.jazz});
  final bool jazz;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final r = size.shortestSide * .34;
    final center = Offset(w * .5, h * .39);
    final ink = Paint();
    canvas.save();
    canvas.clipRect(Offset.zero & size);
    canvas.drawRect(
      Offset.zero & size,
      ink..color = jazz ? const Color(0xff9055ed) : const Color(0xffff774b),
    );
    canvas.drawCircle(
      center,
      r,
      ink..color = jazz ? const Color(0xff17112d) : const Color(0xffffe2a2),
    );
    if (jazz) {
      ink
        ..style = PaintingStyle.stroke
        ..strokeWidth = r * .012
        ..color = const Color(0xff69549c);
      for (var i = 4; i < 10; i++) {
        canvas.drawCircle(center, r * i / 10, ink);
      }
      ink.style = PaintingStyle.fill;
      canvas.drawCircle(center, r * .32, ink..color = const Color(0xffffbc52));
      canvas.drawCircle(center, r * .06, ink..color = const Color(0xff17112d));
      ink
        ..style = PaintingStyle.stroke
        ..strokeWidth = r * .07
        ..strokeCap = StrokeCap.round
        ..color = Colors.white;
      canvas.drawPath(
        Path()
          ..moveTo(w * .90, center.dy - r * .9)
          ..lineTo(w * .90, center.dy)
          ..lineTo(center.dx + r * .55, center.dy + r * .45),
        ink,
      );
    } else {
      var y = center.dy + .22 * r;
      for (final color in const [
        0xffffbd65,
        0xffec5250,
        0xff145775,
        0xff102c48,
      ]) {
        final wave = Path()
          ..moveTo(0, y)
          ..cubicTo(w * .4, y - r * .46, w * .6, y + r * .46, w, y)
          ..lineTo(w, h)
          ..lineTo(0, h)
          ..close();
        canvas.drawPath(wave, ink..color = Color(color));
        y += .24 * r;
      }
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_EventPoster oldDelegate) => oldDelegate.jazz != jazz;
}

Color _ground(Color base, int seed, {required bool deep}) {
  // Three light tones; the seed steps between them.
  const lifts = [0.80, 0.72, 0.86];
  final lift = lifts[seed.abs() % lifts.length];
  final top = Color.lerp(base, const Color(0xFFFFFFFF), lift)!;
  return deep ? Color.lerp(top, base, 0.22)! : top;
}

class _Ground extends StatelessWidget {
  const _Ground({required this.color, required this.seed, required this.child});

  final Color color;
  final int seed;
  final Widget child;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      gradient: LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [
          _ground(color, seed, deep: false),
          _ground(color, seed, deep: true),
        ],
      ),
    ),
    child: child,
  );
}

Widget _mirror(int seed, Widget child) =>
    seed.isOdd ? Transform.flip(flipX: true, child: child) : child;

/// A vertical's scene on its ground: fills any box, never letterboxed.
class AzVerticalArt extends StatelessWidget {
  final Color? livery;
  final String? operatorName;
  const AzVerticalArt({
    super.key,
    this.livery,
    this.operatorName,
    required this.vertical,
    this.seed = 0,
  });

  final PortholeVertical vertical;
  final int seed;

  String get _asset => switch (vertical) {
    PortholeVertical.eat => kEatDiningAsset,
    PortholeVertical.shop => 'assets/render/shop/store.webp',
    PortholeVertical.stay => kStayFacadeAsset,
    PortholeVertical.ride => 'assets/visual/vehicles/ride_station.webp',
    PortholeVertical.fuel => 'assets/visual/vehicles/fuel_station.webp',
  };

  @override
  Widget build(BuildContext context) {
    final asset = _asset;
    return _Ground(
      color: vertical == PortholeVertical.ride
          ? vertical.color
          : livery ?? vertical.color,
      seed: seed,
      child: LayoutBuilder(
        builder: (context, box) {
          final w = box.hasBoundedWidth ? box.maxWidth : 300.0;
          final h = box.hasBoundedHeight ? box.maxHeight : 200.0;
          // Keep the entire vehicle or pump visible on wide cards.
          final wide =
              vertical == PortholeVertical.ride ||
              vertical == PortholeVertical.fuel;
          final side = wide ? h : ((h * 1.02) < w * 0.9 ? h * 1.02 : w * 0.9);
          final art = Image.asset(
            asset,
            fit: BoxFit.contain,
            errorBuilder: (_, __, ___) => CustomPaint(
              painter: PortholeScenePainter(
                vertical: vertical,
                animated: false,
              ),
            ),
          );
          return ClipRect(
            child: OverflowBox(
              alignment: wide ? Alignment.center : const Alignment(0, 0.35),
              minWidth: 0,
              minHeight: 0,
              maxWidth: wide ? w : side,
              maxHeight: side,
              child: SizedBox(
                width: wide ? w : side,
                height: side * (wide ? 1.0 : 0.86),
                child: ExcludeSemantics(
                  child: vertical == PortholeVertical.ride
                      ? CustomPaint(
                          foregroundPainter: _StationPaint(
                            livery,
                            operatorName,
                          ),
                          child: art,
                        )
                      : _mirror(seed, art),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

/// One kind of dish, rendered, on a tile of the Eat colour.
class AzDishArt extends StatelessWidget {
  const AzDishArt({super.key, required this.kind, this.seed = 0});

  final EatDishKind kind;
  final int seed;

  @override
  Widget build(BuildContext context) => _Ground(
    color: PortholeVertical.eat.color,
    seed: seed,
    child: Padding(
      padding: const EdgeInsets.all(8),
      child: ExcludeSemantics(
        child: _mirror(
          seed ~/ 3,
          Image.asset(
            eatDishAsset(kind),
            fit: BoxFit.contain,
            errorBuilder: (_, __, ___) => const SizedBox.shrink(),
          ),
        ),
      ),
    ),
  );
}

/// One kind of room, rendered, on a tile of the Stay colour.
class AzRoomArt extends StatelessWidget {
  const AzRoomArt({super.key, required this.kind, this.seed = 0});

  final StayRoomKind kind;
  final int seed;

  @override
  Widget build(BuildContext context) => _Ground(
    color: PortholeVertical.stay.color,
    seed: seed,
    child: Padding(
      padding: const EdgeInsets.all(6),
      child: ExcludeSemantics(
        child: Image.asset(
          stayRoomAsset(kind, seed.abs() % 12),
          fit: BoxFit.contain,
          errorBuilder: (_, __, ___) => const SizedBox.shrink(),
        ),
      ),
    ),
  );
}

/// A demo business's logo tile: the vertical's scene on its deep colour.
class AzLogoArt extends StatelessWidget {
  const AzLogoArt({super.key, required this.vertical, this.seed = 0});

  final PortholeVertical vertical;
  final int seed;

  @override
  Widget build(BuildContext context) {
    final base = vertical.color;
    final a = Color.lerp(
      base,
      const Color(0xFFFFFFFF),
      seed.isOdd ? 0.15 : 0.0,
    )!;
    final b = Color.lerp(base, const Color(0xFF000000), 0.35)!;
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [a, b],
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.all(5),
        child: ExcludeSemantics(
          child: CustomPaint(
            painter: PortholeScenePainter(vertical: vertical, animated: false),
          ),
        ),
      ),
    );
  }
}

/// One kind of goods, rendered, on a tile of the Shop colour.
class AzGoodsArt extends StatelessWidget {
  const AzGoodsArt({super.key, required this.kind, this.seed = 0});

  final ShopGoodsKind kind;
  final int seed;

  @override
  Widget build(BuildContext context) => _Ground(
    color: PortholeVertical.shop.color,
    seed: seed,
    child: Padding(
      padding: const EdgeInsets.all(14),
      child: ExcludeSemantics(
        child: _mirror(
          seed ~/ 3,
          Image.asset(
            shopGoodsAsset(kind),
            fit: BoxFit.contain,
            filterQuality: FilterQuality.medium,
            errorBuilder: (_, __, ___) => const SizedBox.shrink(),
          ),
        ),
      ),
    ),
  );
}

/// Coordinates follow the 800 by 450 Blender station render. Each polygon
/// covers a painted panel, leaving the glass, road, shadows and wheels intact.
class _StationPaint extends CustomPainter {
  const _StationPaint(this.color, this.name);
  final Color? color;
  final String? name;

  @override
  void paint(Canvas canvas, Size size) {
    final label = name?.trim() ?? '';
    if (color == null && label.isEmpty) return;
    final scale = math.min(size.width / 800, size.height / 450);
    canvas.save();
    canvas.translate(
      (size.width - 800 * scale) / 2,
      (size.height - 450 * scale) / 2,
    );
    canvas.scale(scale);
    final paint = Paint()
      ..color = (color ?? const Color(0xff174878)).withValues(alpha: .74);
    if (color != null) {
      canvas.drawPath(
        Path()
          ..moveTo(207, 140)
          ..lineTo(273, 102)
          ..lineTo(534, 152)
          ..lineTo(467, 190)
          ..close(),
        paint..color = color!.withValues(alpha: .32),
      );
      canvas.drawPath(
        Path()
          ..moveTo(207, 141)
          ..lineTo(468, 191)
          ..lineTo(478, 214)
          ..lineTo(454, 209)
          ..lineTo(454, 249)
          ..lineTo(491, 257)
          ..lineTo(492, 235)
          ..lineTo(519, 276)
          ..lineTo(206, 214)
          ..lineTo(206, 141)
          ..fillType = PathFillType.evenOdd
          ..moveTo(240, 159)
          ..lineTo(435, 198)
          ..lineTo(435, 236)
          ..lineTo(240, 197)
          ..close(),
        paint..color = color!.withValues(alpha: .68),
      );
      canvas.drawPath(
        Path()
          ..moveTo(516, 264)
          ..lineTo(589, 234)
          ..lineTo(598, 248)
          ..lineTo(527, 281)
          ..close(),
        paint..color = color!.withValues(alpha: .47),
      );
    }
    final stripe = color ?? const Color(0xff184c81);
    canvas.translate(205, 215);
    canvas.skew(0, .198);
    canvas.drawRect(const Rect.fromLTWH(0, 0, 304, 12), paint..color = stripe);
    if (label.isNotEmpty) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          const Rect.fromLTWH(86, -5, 149, 31),
          const Radius.circular(4),
        ),
        paint,
      );
      final text = TextPainter(
        text: TextSpan(
          text: label,
          style: TextStyle(
            fontFamily: 'Roboto',
            fontSize: 20,
            fontWeight: FontWeight.w800,
            color: stripe.computeLuminance() > .179
                ? Colors.black
                : Colors.white,
          ),
        ),
        textDirection: TextDirection.ltr,
        maxLines: 1,
        ellipsis: '\u2026',
      )..layout(maxWidth: 139);
      text.paint(
        canvas,
        Offset(160.5 - text.width / 2, 10.5 - text.height / 2),
      );
      text.dispose();
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_StationPaint oldDelegate) =>
      oldDelegate.color != color || oldDelegate.name != name;
}
