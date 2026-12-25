// =============================================================================
// SHOP AISLES — a shop's shelves, walked aisle by aisle.
//
// One aisle per catalogue section, in the order the server sends them (the
// merchant's own order, the featured one first, then "More"). Each aisle is a
// sign and a plank of product slots. A slot shows the Photo Studio cut-out
// first, then the first photo, then a glyph; the shop's cedi price or "—"
// (never converted, never USDC wording); a greyed picture with a label when it
// is sold out; and "Only N left" only when the server sent the figure.
//
// Tapping a slot opens the product sheet (variants and quantity, as the retail
// picker allows). Pulling a slot down into the tote adds it: hold a product
// and drag it onto the tote bar. The tote holds only what the customer has
// picked on this phone and says so ("not ordered yet"); an order exists only
// when checkout has been confirmed by the server, on the cart screen.
//
// Tiers (plan U.4): Full lifts and tilts the product as it is pulled and the
// tote opens to meet it; Lite drags without any flight or pulse; Still has no
// drag at all, only an Add button on every slot.
// =============================================================================

import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart' show CustomSemanticsAction;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hugeicons_pro/hugeicons.dart';

import '../../models/business_models.dart';
import '../../models/store_offer.dart';
import '../share/shop_share_button.dart';
import '../../providers/cart_provider.dart';
import '../../providers/theme_provider.dart';
import '../../screens/marketplace/cart_screen.dart';
import '../../theme/az_radius.dart';
import '../../theme/az_space.dart';
import '../../theme/az_text.dart';
import '../../utils/az_money.dart';
import '../../utils/azaman_haptics.dart';
import '../../visual/az_tier.dart';
import '../../widgets/azaman_network_image.dart';
import '../../widgets/marketplace/retail_dossier_picker.dart';
import '../../widgets/marketplace/retail_tray_commit.dart';
import '../experiences/restaurant/eat_dish_photo.dart';
import '../experiences/retail/retail_experience.dart';
import '../store_price.dart';
import 'product_stock.dart';
import 'shop_shelf_wall_screen.dart';
import 'shop_shelves.dart';

/// The cedi price a shelf prints, or "—" when the shop has not priced the
/// product. Never a conversion, never USDC.
String shopPriceLabel(BusinessProduct product) {
  final ghs = product.priceNow;
  if ((cediPesewas(ghs) ?? 0) <= 0) return '—';
  return AzMoney.ghsExact(ghs) ?? '—';
}

/// Why a product cannot be picked up right now ("Sold out", "Back 20 Dec",
/// "Unavailable"), or null when it can.
String? shopUnavailableLabel(BusinessProduct product) {
  if (product.stock.soldOut || product.soldOut) {
    return product.stock.shelfNote ?? 'Sold out';
  }
  if (!product.isActive) return 'Unavailable';
  return null;
}

/// Whether a product can be pulled into the tote: on sale and priced in
/// cedi by the shop.
bool shopCanTote(BusinessProduct product, RetailProduct retail) =>
    shopUnavailableLabel(product) == null &&
    retail.canEnterTray &&
    retail.priceGhs != null;

/// Whether the customer must choose something first (a size, a colour, an
/// add-on), so a blind add would be wrong.
bool shopNeedsChoice(BusinessProduct product, RetailProduct retail) =>
    retail.variants.isNotEmpty || product.optionGroups.isNotEmpty;

class ShopAislesScreen extends ConsumerStatefulWidget {
  final BusinessProfile? business;
  const ShopAislesScreen({
    this.business,
    super.key,
    required this.businessProfileId,
    required this.businessName,
    this.isTesting = false,
    required this.retailOf,
  });

  final String businessProfileId;
  final String businessName;

  /// The shop is one of Azaman's own testing businesses.
  final bool isTesting;
  final RetailProduct Function(BusinessProduct product) retailOf;

  @override
  ConsumerState<ShopAislesScreen> createState() => _ShopAislesScreenState();
}

class _ShopAislesScreenState extends ConsumerState<ShopAislesScreen> {
  final Map<String, GlobalKey> _signKeys = {};
  bool _catch = false;

  GlobalKey _signKey(String wallKey) =>
      _signKeys.putIfAbsent(wallKey, () => GlobalKey());

  Future<void> _jumpTo(String wallKey) async {
    final context = _signKey(wallKey).currentContext;
    if (context == null) return;
    await Scrollable.ensureVisible(
      context,
      duration: azReducedMotion(this.context)
          ? Duration.zero
          : const Duration(milliseconds: 280),
      curve: Curves.easeOutCubic,
    );
  }

  /// Puts the product in the tote (the shared cart, on this phone), or opens
  /// the sheet when something has to be chosen first.
  Future<void> _add(BusinessProduct source) async {
    final retail = widget.retailOf(source);
    if (!shopCanTote(source, retail)) return;
    if (shopNeedsChoice(source, retail)) {
      _openSheet(source);
      return;
    }
    final added = await retailCommitToTray(
      context,
      ref,
      businessProfileId: widget.businessProfileId,
      businessName: widget.businessName,
      isTesting: widget.isTesting,
      product: retail,
    );
    if (!added || !mounted) return;
    AzamanHaptics.selection();
    if (azTierOf(context, ref) == AzTier.full) {
      setState(() => _catch = true);
      Future<void>.delayed(const Duration(milliseconds: 260), () {
        if (mounted) setState(() => _catch = false);
      });
    }
  }

  void _openSheet(BusinessProduct source) {
    final colors = ref.read(themeProvider).colors;
    final retail = widget.retailOf(source);
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: colors.surface,
      showDragHandle: true,
      builder: (_) => ShopProductSheet(
        key: const Key('shop-product-sheet'),
        product: source,
        retail: retail,
        businessProfileId: widget.businessProfileId,
        businessName: widget.businessName,
        isTesting: widget.isTesting,
      ),
    );
  }

  void _openCart() => Navigator.of(
    context,
  ).push(MaterialPageRoute<void>(builder: (_) => const CartScreen.external()));

  void _openWall(ShopShelf shelf) => Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => ShopShelfWallScreen(
        business: widget.business,
        businessProfileId: widget.businessProfileId,
        businessName: widget.businessName,
        isTesting: widget.isTesting,
        shelfKey: shelf.wallKey,
        title: shelf.name,
        retailOf: widget.retailOf,
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final colors = ref.watch(themeProvider.select((t) => t.colors));
    final tier = azTierOf(context, ref);
    final shelves = ref.watch(shopShelvesProvider(widget.businessProfileId));
    return Scaffold(
      backgroundColor: colors.background,
      appBar: AppBar(
        backgroundColor: colors.background,
        foregroundColor: colors.textPrimary,
        surfaceTintColor: Colors.transparent,
        title: Text(
          widget.businessName,
          style: AzText.titleL.copyWith(color: colors.textPrimary),
        ),
      ),
      body: shelves.when(
        loading: () => const Center(
          child: SizedBox(
            width: 24,
            height: 24,
            child: CircularProgressIndicator(strokeWidth: 2),
          ),
        ),
        error: (_, __) => _failed(colors),
        data: (list) {
          // A failed read is null: say so, never "the shop is empty".
          if (list == null) return _failed(colors);
          if (list.isEmpty) {
            return Center(
              child: Padding(
                padding: AzSpace.page,
                child: Text(
                  'Nothing is on the shelves yet.',
                  key: const Key('shop-aisles-empty'),
                  style: AzText.body.copyWith(color: colors.textSecondary),
                ),
              ),
            );
          }
          return Column(
            children: [
              _AisleIndex(shelves: list, colors: colors, onJump: _jumpTo),
              Expanded(
                child: ListView(
                  key: const Key('shop-aisles-list'),
                  padding: const EdgeInsets.only(bottom: AzSpace.lg),
                  children: [
                    for (final shelf in list)
                      _Aisle(
                        business: widget.business,
                        key: Key('shop-aisle-${shelf.wallKey}'),
                        signKey: _signKey(shelf.wallKey),
                        shelf: shelf,
                        colors: colors,
                        tier: tier,
                        retailOf: widget.retailOf,
                        onOpen: _openSheet,
                        onAdd: _add,
                        onSeeAll: shelf.productCount > shelf.products.length
                            ? () => _openWall(shelf)
                            : null,
                      ),
                  ],
                ),
              ),
              ShopToteBar(
                businessProfileId: widget.businessProfileId,
                businessName: widget.businessName,
                isTesting: widget.isTesting,
                tier: tier,
                catching: _catch,
                onDrop: _add,
                onOpen: _openCart,
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _failed(AzamanColors colors) => Center(
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          'The shelves did not load.',
          key: const Key('shop-aisles-failed'),
          style: AzText.body.copyWith(color: colors.textSecondary),
        ),
        TextButton(
          onPressed: () =>
              ref.invalidate(shopShelvesProvider(widget.businessProfileId)),
          child: const Text('Try again'),
        ),
      ],
    ),
  );
}

// ── Aisle index: one sign chip per aisle, tap to jump ───────────────────────

class _AisleIndex extends StatelessWidget {
  const _AisleIndex({
    required this.shelves,
    required this.colors,
    required this.onJump,
  });

  final List<ShopShelf> shelves;
  final AzamanColors colors;
  final void Function(String wallKey) onJump;

  @override
  Widget build(BuildContext context) {
    if (shelves.length < 2) return const SizedBox.shrink();
    return SizedBox(
      height: 56,
      child: ListView(
        key: const Key('shop-aisle-index'),
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: AzSpace.lg),
        children: [
          for (final shelf in shelves)
            Padding(
              padding: const EdgeInsets.only(right: AzSpace.sm),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 48),
                  child: Material(
                    color: colors.softSurface,
                    shape: const StadiumBorder(),
                    clipBehavior: Clip.antiAlias,
                    child: InkWell(
                      key: Key('shop-aisle-sign-${shelf.wallKey}'),
                      onTap: () => onJump(shelf.wallKey),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: AzSpace.lg,
                        ),
                        child: Center(
                          widthFactor: 1,
                          child: Text(
                            shelf.name,
                            maxLines: 1,
                            style: AzText.label.copyWith(
                              color: colors.textPrimary,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

// ── One aisle: its sign and its plank of slots ──────────────────────────────

class _Aisle extends StatelessWidget {
  final BusinessProfile? business;
  const _Aisle({
    this.business,
    super.key,
    required this.signKey,
    required this.shelf,
    required this.colors,
    required this.tier,
    required this.retailOf,
    required this.onOpen,
    required this.onAdd,
    required this.onSeeAll,
  });

  final GlobalKey signKey;
  final ShopShelf shelf;
  final AzamanColors colors;
  final AzTier tier;
  final RetailProduct Function(BusinessProduct) retailOf;
  final void Function(BusinessProduct) onOpen;
  final void Function(BusinessProduct) onAdd;
  final VoidCallback? onSeeAll;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: AzSpace.lg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            key: signKey,
            padding: const EdgeInsets.symmetric(horizontal: AzSpace.lg),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    shelf.name,
                    semanticsLabel: '${shelf.name}, aisle',
                    style: AzText.titleL.copyWith(color: colors.textPrimary),
                  ),
                ),
                if (shelf.featured)
                  Padding(
                    padding: const EdgeInsets.only(left: AzSpace.sm),
                    child: Text(
                      'Featured',
                      key: Key('shop-aisle-featured-${shelf.wallKey}'),
                      style: AzText.label.copyWith(
                        color: colors.accent,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                if (onSeeAll != null)
                  TextButton(
                    key: Key('shop-aisle-all-${shelf.wallKey}'),
                    style: TextButton.styleFrom(
                      minimumSize: const Size(48, 48),
                    ),
                    onPressed: onSeeAll,
                    child: Text('See all ${shelf.productCount}'),
                  ),
              ],
            ),
          ),
          const SizedBox(height: AzSpace.sm),
          // The plank: a quiet lower tone the slots stand on.
          Container(
            margin: const EdgeInsets.symmetric(horizontal: AzSpace.sm),
            decoration: ShapeDecoration(
              color: colors.softSurface,
              shape: ContinuousRectangleBorder(
                borderRadius: BorderRadius.circular(AzRadius.xl * 2),
              ),
            ),
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.all(AzSpace.md),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (final product in shelf.products)
                    Padding(
                      padding: const EdgeInsets.only(right: AzSpace.md),
                      child: ShopSlot(
                        business: business,
                        key: Key('shop-slot-${product.id}'),
                        product: product,
                        retail: retailOf(product),
                        colors: colors,
                        tier: tier,
                        onOpen: () => onOpen(product),
                        onAdd: () => onAdd(product),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// ── A product slot ──────────────────────────────────────────────────────────

class ShopSlot extends StatelessWidget {
  final BusinessProfile? business;
  const ShopSlot({
    this.business,
    super.key,
    required this.product,
    required this.retail,
    required this.colors,
    required this.tier,
    required this.onOpen,
    required this.onAdd,
  });

  static const double width = 140;
  static const double photoHeight = 148;

  final BusinessProduct product;
  final RetailProduct retail;
  final AzamanColors colors;
  final AzTier tier;
  final VoidCallback onOpen;
  final VoidCallback onAdd;

  @override
  Widget build(BuildContext context) {
    final off = shopUnavailableLabel(product);
    final canTote = shopCanTote(product, retail);
    final low =
        product.stock.state == StockState.low && product.stock.left != null;
    final price = shopPriceLabel(product);
    final picture = EatDishPhoto(
      product: product,
      icon: HugeIconsStroke.shoppingBag01,
      colors: colors,
      width: width,
      height: photoHeight,
      unavailableLabel: off,
      radius: AzRadius.lg,
    );
    final body = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        picture,
        const SizedBox(height: AzSpace.sm),
        Text(
          product.name,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: AzText.body.copyWith(
            color: off == null ? colors.textPrimary : colors.textTertiary,
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: AzSpace.xxs),
        Text(
          price,
          key: Key('shop-slot-price-${product.id}'),
          style: AzText.bodyS.copyWith(
            color: off == null ? colors.accent : colors.textTertiary,
            fontWeight: FontWeight.w800,
          ),
        ),
        if (product.offerNow case final offer? when off == null)
          OfferNote(
            offer,
            key: Key('shop-slot-offer-${product.id}'),
            color: colors.textSecondary,
          ),
        if (off == null && low)
          Padding(
            padding: const EdgeInsets.only(top: AzSpace.xs),
            child: StockNote(
              key: Key('shop-slot-low-${product.id}'),
              stock: product.stock,
              quietColor: colors.textSecondary,
            ),
          ),
      ],
    );

    final tappable = Semantics(
      button: true,
      label: [
        product.name,
        price,
        ?off,
        if (off == null) ?product.offerNow?.line(),
      ].join(', '),
      customSemanticsActions: {
        if (canTote) const CustomSemanticsAction(label: 'Add to tote'): onAdd,
      },
      child: InkWell(
        onTap: onOpen,
        borderRadius: BorderRadius.circular(AzRadius.lg),
        child: body,
      ),
    );

    Widget slot = tappable;
    if (tier != AzTier.still && canTote) {
      slot = LongPressDraggable<BusinessProduct>(
        key: Key('shop-drag-${product.id}'),
        data: product,
        delay: const Duration(milliseconds: 220),
        maxSimultaneousDrags: 1,
        onDragStarted: AzamanHaptics.selection,
        feedback: Material(
          type: MaterialType.transparency,
          child: _Lifted(tier: tier, child: picture),
        ),
        childWhenDragging: Opacity(opacity: 0.35, child: tappable),
        child: tappable,
      );
    }

    return SizedBox(
      width: width,
      child: Stack(
        children: [
          slot,
          if (business != null)
            Positioned(
              left: 0,
              top: 0,
              child: ShopShareButton(business: business!, product: product),
            ),
          // Still: no drag, so every slot you can take has an Add button.
          if (tier == AzTier.still && canTote)
            Positioned(
              right: 0,
              top: 0,
              child: _AddButton(
                key: Key('shop-add-${product.id}'),
                name: product.name,
                colors: colors,
                onTap: onAdd,
              ),
            ),
        ],
      ),
    );
  }
}

/// The product as it is carried: Full tilts it 12 degrees towards the
/// customer and lifts it a little; Lite carries it as it is.
class _Lifted extends StatelessWidget {
  const _Lifted({required this.tier, required this.child});

  final AzTier tier;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (tier != AzTier.full) return child;
    return Transform.scale(
      scale: 1.06,
      child: Transform.rotate(angle: 12 * math.pi / 180, child: child),
    );
  }
}

class _AddButton extends StatelessWidget {
  const _AddButton({
    super.key,
    required this.name,
    required this.colors,
    required this.onTap,
  });

  final String name;
  final AzamanColors colors;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: 'Add $name to tote',
      child: SizedBox(
        width: 48,
        height: 48,
        child: Center(
          child: Material(
            color: colors.textPrimary,
            shape: const CircleBorder(),
            child: InkWell(
              customBorder: const CircleBorder(),
              onTap: onTap,
              child: SizedBox(
                width: 36,
                height: 36,
                child: Icon(
                  HugeIconsStroke.plusSign,
                  size: 18,
                  color: colors.background,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

// ── The tote bar ────────────────────────────────────────────────────────────

/// The basket as a bar: what the customer has picked in this shop on this
/// phone. It is a selection, not an order: it says "not ordered yet" until
/// the customer has paid on the cart screen and the server has confirmed it.
class ShopToteBar extends ConsumerWidget {
  const ShopToteBar({
    super.key,
    required this.businessProfileId,
    required this.businessName,
    this.isTesting = false,
    required this.tier,
    required this.catching,
    required this.onDrop,
    required this.onOpen,
  });

  final String businessProfileId;
  final String businessName;

  /// The shop is one of Azaman's own testing businesses.
  final bool isTesting;
  final AzTier tier;
  final bool catching;
  final void Function(BusinessProduct product) onDrop;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = ref.watch(themeProvider.select((t) => t.colors));
    final cart = ref.watch(cartProvider);
    final mine = cart.businessProfileId == businessProfileId
        ? cart.items
        : const <CartItem>[];
    final count = mine.fold<int>(0, (n, i) => n + i.quantity);
    final total = mine.isEmpty
        ? null
        : (cart.paysInCedi ? cart.totalLabel : null);
    final hint = tier == AzTier.still
        ? 'Tap + on a product to add it.'
        : 'Hold a product and pull it down here.';
    return DragTarget<BusinessProduct>(
      onWillAcceptWithDetails: (_) => true,
      onAcceptWithDetails: (d) => onDrop(d.data),
      builder: (context, candidates, _) {
        final hovering = candidates.isNotEmpty;
        final grow = tier == AzTier.full && (hovering || catching);
        return SafeArea(
          top: false,
          child: AnimatedScale(
            scale: grow ? 1.03 : 1,
            duration: tier == AzTier.full
                ? const Duration(milliseconds: 160)
                : Duration.zero,
            child: Semantics(
              container: true,
              liveRegion: true,
              label: mine.isEmpty
                  ? 'Your tote is empty'
                  : 'Your tote: $count items, not ordered yet',
              child: Container(
                key: const Key('shop-tote'),
                margin: const EdgeInsets.fromLTRB(
                  AzSpace.sm,
                  AzSpace.sm,
                  AzSpace.sm,
                  AzSpace.sm,
                ),
                padding: const EdgeInsets.fromLTRB(
                  AzSpace.lg,
                  AzSpace.md,
                  AzSpace.sm,
                  AzSpace.md,
                ),
                decoration: ShapeDecoration(
                  color: hovering ? colors.accent : colors.textPrimary,
                  shape: ContinuousRectangleBorder(
                    borderRadius: BorderRadius.circular(AzRadius.xl * 2),
                  ),
                  shadows: const [
                    BoxShadow(
                      color: Color(0x24000000),
                      blurRadius: 14,
                      offset: Offset(0, 4),
                    ),
                  ],
                ),
                child: Row(
                  children: [
                    Icon(
                      hovering
                          ? HugeIconsStroke.shoppingBagAdd
                          : HugeIconsStroke.shoppingBag01,
                      color: colors.background,
                    ),
                    const SizedBox(width: AzSpace.md),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            hovering
                                ? 'Let go to add'
                                : mine.isEmpty
                                ? 'Your tote is empty'
                                : '$count in your tote',
                            key: const Key('shop-tote-title'),
                            style: AzText.bodyL.copyWith(
                              color: colors.background,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          Text(
                            mine.isEmpty
                                ? hint
                                : 'Not ordered yet'
                                      '${total == null ? '' : ' · $total'}',
                            key: const Key('shop-tote-note'),
                            style: AzText.bodyS.copyWith(
                              color: colors.background.withValues(alpha: 0.78),
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (mine.isNotEmpty) ...[
                      for (final item in mine.take(3))
                        _ToteThumb(item: item, colors: colors),
                      const SizedBox(width: AzSpace.xs),
                      ConstrainedBox(
                        constraints: const BoxConstraints(
                          minWidth: 48,
                          minHeight: 48,
                        ),
                        child: TextButton(
                          key: const Key('shop-tote-review'),
                          style: TextButton.styleFrom(
                            backgroundColor: colors.background,
                            foregroundColor: colors.textPrimary,
                            shape: const StadiumBorder(),
                          ),
                          onPressed: onOpen,
                          child: const Text('Review'),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

class _ToteThumb extends StatelessWidget {
  const _ToteThumb({required this.item, required this.colors});

  final CartItem item;
  final AzamanColors colors;

  @override
  Widget build(BuildContext context) {
    final url = item.image_url;
    return Padding(
      padding: const EdgeInsets.only(right: AzSpace.xs),
      child: ClipPath(
        clipper: ShapeBorderClipper(
          shape: ContinuousRectangleBorder(
            borderRadius: BorderRadius.circular(AzRadius.md * 2),
          ),
        ),
        child: SizedBox(
          width: 32,
          height: 32,
          child: url == null || url.isEmpty
              ? ColoredBox(
                  color: colors.background.withValues(alpha: 0.2),
                  child: Icon(
                    HugeIconsStroke.shoppingBag01,
                    size: 16,
                    color: colors.background,
                  ),
                )
              : ColoredBox(
                  color: colors.background,
                  child: AzamanNetworkImage(
                    imageUrl: url,
                    fit: BoxFit.cover,
                    width: 32,
                    height: 32,
                  ),
                ),
        ),
      ),
    );
  }
}

// ── The product sheet ───────────────────────────────────────────────────────

/// One product, close up: its picture (cut-out first), name, cedi price, stock
/// line, words, and the variants and quantity the retail picker offers.
class ShopProductSheet extends ConsumerWidget {
  const ShopProductSheet({
    super.key,
    required this.product,
    required this.retail,
    required this.businessProfileId,
    required this.businessName,
    this.isTesting = false,
  });

  final BusinessProduct product;
  final RetailProduct retail;
  final String businessProfileId;
  final String businessName;

  /// The shop is one of Azaman's own testing businesses.
  final bool isTesting;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = ref.watch(themeProvider.select((t) => t.colors));
    final off = shopUnavailableLabel(product);
    final priced = retail.priceGhs != null;
    final note = product.stock.shelfNote;
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(AzSpace.xl, 0, AzSpace.xl, AzSpace.xl),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Center(
            child: EatDishPhoto(
              product: product,
              icon: HugeIconsStroke.shoppingBag01,
              colors: colors,
              width: 240,
              height: 240,
              unavailableLabel: off,
              radius: AzRadius.xl,
            ),
          ),
          const SizedBox(height: AzSpace.lg),
          Text(
            product.name,
            style: AzText.titleL.copyWith(color: colors.textPrimary),
          ),
          const SizedBox(height: AzSpace.xs),
          Text(
            shopPriceLabel(product),
            key: const Key('shop-sheet-price'),
            style: AzText.bodyL.copyWith(
              color: colors.textPrimary,
              fontWeight: FontWeight.w800,
            ),
          ),
          if (product.offerNow case final offer?)
            OfferNote(offer, color: colors.textSecondary, fontSize: 13),
          if (off == null &&
              product.stock.state == StockState.low &&
              product.stock.left != null &&
              note != null) ...[
            const SizedBox(height: AzSpace.xs),
            StockNote(stock: product.stock, quietColor: colors.textSecondary),
          ],
          if ((product.description ?? '').trim().isNotEmpty) ...[
            const SizedBox(height: AzSpace.md),
            Text(
              product.description!.trim(),
              style: AzText.body.copyWith(color: colors.textSecondary),
            ),
          ],
          const SizedBox(height: AzSpace.lg),
          if (off != null)
            Text(
              off,
              key: const Key('shop-sheet-off'),
              style: AzText.bodyL.copyWith(
                color: colors.textSecondary,
                fontWeight: FontWeight.w700,
              ),
            )
          else if (!priced)
            Text(
              'The shop has not set a price yet.',
              key: const Key('shop-sheet-unpriced'),
              style: AzText.body.copyWith(color: colors.textSecondary),
            )
          else
            RetailDossierPicker(
              product: retail,
              businessProfileId: businessProfileId,
              businessName: businessName,
              isTesting: isTesting,
            ),
        ],
      ),
    );
  }
}
