// =============================================================================
// SHOP RENDERS (milestone M3b)
//
//   ShopStorefrontHero   an isometric cut-away store (Blender, AZM-assets
//                        blender/m3b/shop_storefront.py) with six shelf tiers.
//                        The goods on the shelves are the store's REAL
//                        categories, one per tier in the store's own order:
//                        grocery, fashion, tech, beauty, home or general
//                        goods, chosen from the category's words. Fewer
//                        categories than tiers leave tiers bare; none leave
//                        every tier bare (caption "Shelves: —"). A hanging
//                        door sign swings a few times on Full: it reads
//                        Open or Closed when the store's state is known, and
//                        otherwise shows the store's initial.
//   ShopProductSpin      a product turntable for a merchant who uploaded four
//                        or more photos of one product: drag through them like
//                        turning the product. Fewer photos show as before.
//
// Tiers: Full swings the sign and sways the spin, Lite drags only, Still has
// arrows and no motion. Failed renders fall back to painted shelves.
// =============================================================================

import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/material.dart';
import 'package:azaman/utils/picture_size.dart';

import 'package:azaman/theme/az_radius.dart';
import 'package:azaman/theme/az_text.dart';
import 'package:azaman/visual/az_render_kit.dart';
import 'package:azaman/visual/az_tier.dart';

/// Shop violet (the vertical's colour).
const Color kShopViolet = Color(0xFF7B5CD6);

enum ShopGoodsKind { grocery, fashion, tech, beauty, home, general }

const List<(List<String>, ShopGoodsKind)> _goodsRules = [
  (
    [
      'grocery',
      'groceries',
      'food',
      'drink',
      'beverage',
      'snack',
      'provision',
      'supermarket',
      'fresh',
      'market',
    ],
    ShopGoodsKind.grocery,
  ),
  (
    [
      'fashion',
      'cloth',
      'clothes',
      'wear',
      'shirt',
      'dress',
      'shoe',
      'sneaker',
      'bag',
      'ankara',
      'kente',
      'jeans',
      'men',
      'women',
      'kids',
    ],
    ShopGoodsKind.fashion,
  ),
  (
    [
      'phone',
      'tech',
      'electronic',
      'gadget',
      'computer',
      'laptop',
      'accessor',
      'tv',
      'audio',
      'camera',
    ],
    ShopGoodsKind.tech,
  ),
  (
    [
      'beauty',
      'cosmetic',
      'skin',
      'hair',
      'perfume',
      'makeup',
      'health',
      'pharmacy',
    ],
    ShopGoodsKind.beauty,
  ),
  (
    [
      'home',
      'house',
      'furniture',
      'kitchen',
      'decor',
      'garden',
      'plant',
      'lamp',
      'bedding',
    ],
    ShopGoodsKind.home,
  ),
];

/// The goods for a category called [name]; unmatched words are general goods.
ShopGoodsKind shopGoodsKindFor(String name) {
  final n = name.toLowerCase();
  for (final (words, kind) in _goodsRules) {
    for (final w in words) {
      if (RegExp(r'\b' + RegExp.escape(w)).hasMatch(n)) return kind;
    }
  }
  return ShopGoodsKind.general;
}

String shopGoodsAsset(ShopGoodsKind k) =>
    'assets/render/shop/goods_${k.name}.webp';
const String kShopStoreAsset = 'assets/render/shop/store.webp';

/// Image positions (0..1, origin top-left) of the six shelf tiers, and of the
/// door sign's pole (printed by blender/m3b/shop_storefront.py).
const List<Offset> kShopSlots = [
  Offset(0.466, 0.2693),
  Offset(0.466, 0.199),
  Offset(0.6522, 0.3778),
  Offset(0.6522, 0.3075),
  Offset(0.8385, 0.4863),
  Offset(0.8385, 0.416),
];
const Offset kShopSign = Offset(0.0697, 0.236);

/// Goods sprites are 128 x 96 at a 720 px wide store; the shelf point is at
/// 0.5, 0.625 of the sprite.
const double _spriteW = 128 / 720, _spriteH = 96 / 720;
const Offset _spriteAnchor = Offset(0.5, 0.625);

/// Which goods go on which tier, from the store's real category names.
List<ShopGoodsKind> shopShelfPlan(List<String> categoryNames) => [
  for (final n
      in categoryNames
          .where((n) => n.trim().isNotEmpty)
          .take(kShopSlots.length))
    shopGoodsKindFor(n),
];

class ShopStorefrontHero extends StatefulWidget {
  const ShopStorefrontHero({
    super.key,
    required this.categoryNames,
    this.storeName,
    this.isOpen,
    this.accent = kShopViolet,
    this.mutedColor,
  });

  /// The store's real categories, in the store's order.
  final List<String> categoryNames;
  final String? storeName;

  /// Whether the store is open now, or null when the server did not say.
  final bool? isOpen;
  final Color accent;
  final Color? mutedColor;

  @override
  State<ShopStorefrontHero> createState() => _ShopStorefrontHeroState();
}

class _ShopStorefrontHeroState extends State<ShopStorefrontHero>
    with SingleTickerProviderStateMixin {
  late final AnimationController _swing = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1400),
  );
  bool _swung = false;

  @override
  void dispose() {
    _swing.dispose();
    super.dispose();
  }

  String get _signText {
    if (widget.isOpen != null) return widget.isOpen! ? 'Open' : 'Closed';
    final n = widget.storeName?.trim() ?? '';
    return n.isEmpty ? '—' : n.characters.first.toUpperCase();
  }

  @override
  Widget build(BuildContext context) {
    final plan = shopShelfPlan(widget.categoryNames);
    return AzRenderTierBuilder(
      builder: (context, tier) {
        if (tier == AzTier.full && !_swung) {
          _swung = true;
          _swing.repeat(reverse: true, count: 6);
        } else if (tier != AzTier.full && _swing.isAnimating) {
          _swing.stop();
        }
        final names = widget.categoryNames
            .where((n) => n.trim().isNotEmpty)
            .toList();
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(AzRadius.xxl),
              child: ColoredBox(
                color: widget.accent.withValues(alpha: 0.08),
                child: AspectRatio(
                  aspectRatio: 4 / 3,
                  child: Semantics(
                    container: true,
                    label: names.isEmpty
                        ? 'Illustration of a store'
                        : 'Illustration of a store with shelves of '
                              '${names.take(kShopSlots.length).join(', ')}',
                    child: ExcludeSemantics(
                      child: LayoutBuilder(
                        builder: (context, box) {
                          final w = box.maxWidth, h = box.maxHeight;
                          return Stack(
                            clipBehavior: Clip.none,
                            children: [
                              Positioned.fill(
                                child: AzRenderImage(
                                  key: const ValueKey('shop-store'),
                                  image: const AssetImage(kShopStoreAsset),
                                  fallback: CustomPaint(
                                    painter: _PaintedShelves(widget.accent),
                                  ),
                                ),
                              ),
                              for (var i = 0; i < plan.length; i++)
                                Positioned(
                                  left:
                                      kShopSlots[i].dx * w -
                                      _spriteAnchor.dx * _spriteW * w,
                                  top:
                                      kShopSlots[i].dy * h -
                                      _spriteAnchor.dy * _spriteH * w,
                                  width: _spriteW * w,
                                  height: _spriteH * w,
                                  child: AzRenderImage(
                                    key: ValueKey(
                                      'shop-goods-$i-${plan[i].name}',
                                    ),
                                    image: AssetImage(shopGoodsAsset(plan[i])),
                                    fallback: const SizedBox.shrink(),
                                  ),
                                ),
                              Positioned(
                                left: kShopSign.dx * w - 21,
                                top: kShopSign.dy * h,
                                child: AnimatedBuilder(
                                  animation: _swing,
                                  builder: (_, child) => Transform.rotate(
                                    alignment: Alignment.topCenter,
                                    angle: tier == AzTier.full
                                        ? (_swing.value - 0.5) * 0.5
                                        : 0,
                                    child: child,
                                  ),
                                  child: _Sign(
                                    text: _signText,
                                    accent: widget.accent,
                                  ),
                                ),
                              ),
                            ],
                          );
                        },
                      ),
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 8),
            Text(
              names.isEmpty
                  ? 'Shelves: —'
                  : names.length > kShopSlots.length
                  ? '${kShopSlots.length} of ${names.length} categories on the shelves'
                  : '${names.length} ${names.length == 1 ? 'category' : 'categories'} on the shelves',
              key: const ValueKey('shop-shelves-line'),
              style: AzText.caption.copyWith(color: widget.mutedColor),
            ),
          ],
        );
      },
    );
  }
}

class _Sign extends StatelessWidget {
  const _Sign({required this.text, required this.accent});
  final String text;
  final Color accent;

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    children: [
      Container(width: 2, height: 8, color: accent),
      Container(
        width: 42,
        height: 26,
        alignment: Alignment.center,
        decoration: ShapeDecoration(
          color: accent,
          shape: ContinuousRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
        ),
        child: Text(
          text,
          maxLines: 1,
          style: const TextStyle(
            color: Colors.white,
            fontSize: 11,
            fontWeight: FontWeight.w800,
          ),
        ),
      ),
    ],
  );
}

class _PaintedShelves extends CustomPainter {
  _PaintedShelves(this.accent);
  final Color accent;

  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()
      ..color = accent.withValues(alpha: 0.3)
      ..strokeWidth = 4
      ..strokeCap = StrokeCap.round;
    for (final o in kShopSlots) {
      final c = Offset(o.dx * size.width, o.dy * size.height);
      canvas.drawLine(c.translate(-34, 0), c.translate(34, 0), p);
    }
  }

  @override
  bool shouldRepaint(_PaintedShelves old) => old.accent != accent;
}

// ── Product spin ────────────────────────────────────────────────────────────

/// Four photos is the least that reads as turning a product.
const int kShopSpinMinPhotos = 4;

bool shopCanSpin(List<String> photoUrls) =>
    photoUrls.where((u) => u.trim().isNotEmpty).length >= kShopSpinMinPhotos;

class ShopProductSpin extends StatelessWidget {
  const ShopProductSpin({
    super.key,
    required this.photoUrls,
    required this.fallback,
    required this.productName,
    this.accent = kShopViolet,
  });

  final List<String> photoUrls;
  final Widget fallback;
  final String productName;
  final Color accent;

  @override
  Widget build(BuildContext context) {
    final urls = photoUrls.where((u) => u.trim().isNotEmpty).toList();
    final across =
        MediaQuery.sizeOf(context).width *
        MediaQuery.devicePixelRatioOf(context);
    AzRenderTurntable turntable(
      List<String> photos, {
      required Widget fallback,
      Key? key,
    }) => AzRenderTurntable(
      key: key,
      frames: [
        for (final (i, photo) in photos.indexed)
          ResizeImage(
            NetworkImage(
              photo,
              headers: photo == urls[i] ? null : kPictureHeaders,
            ),
            width: across.round(),
          ),
      ],
      initialFrame: 0,
      accent: accent,
      fallback: fallback,
      semanticLabel: '$productName, ${urls.length} photos to turn through',
    );
    final sized = [for (final u in urls) sizedPictureUrl(u, across)];
    return turntable(
      sized,
      key: const ValueKey('shop-product-spin'),
      // Sized copies that cannot be fetched give way to the originals.
      fallback: listEquals(sized, urls)
          ? fallback
          : turntable(urls, fallback: fallback),
    );
  }
}
