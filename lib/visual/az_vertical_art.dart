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
import 'package:azaman/visual/az_vehicle_image.dart';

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
    if (kind != null) return AzGoodsArt(kind: kind, seed: seedAt(2));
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
  const AzVerticalArt({
    super.key,
    this.livery,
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
      color: livery ?? vertical.color,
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
                  child: _mirror(
                    seed,
                    vehicleLivery(
                      vertical == PortholeVertical.ride ? livery : null,
                      art,
                    ),
                  ),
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
