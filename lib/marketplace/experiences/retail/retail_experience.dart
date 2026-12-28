import 'package:azaman/marketplace/shop/product_stock.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hugeicons_pro/hugeicons.dart';

import 'package:azaman/marketplace/shop/shop_storefront_render.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/providers/cart_provider.dart';
import 'package:azaman/models/product_options.dart' show parseProductOptions;
import 'package:azaman/theme/az_radius.dart';
import 'package:azaman/theme/az_space.dart';
import 'package:azaman/theme/az_text.dart';
import 'package:azaman/theme/motion_tokens.dart';
import 'package:azaman/utils/az_money.dart';
import 'package:azaman/visual/az_tier.dart';
import 'package:azaman/widgets/azaman_network_image.dart';
import 'package:azaman/widgets/azaman_sheet.dart';

import 'retail_variant_swatches.dart';
import 'package:azaman/widgets/az_fit_text.dart';

part 'shop_rack.dart';

// ── Retail shelf geometry (TASK-012) ─────────────────────────────────────────
// Exported so the permanent test can pin the parallax math and the lift rule.

/// Card width / gap / rail height of the shared retail shelf.
const double kRetailShelfCardWidth = 168;
const double kRetailShelfGap = 10;
const double kRetailShelfHeight = 250;

/// Damped downward travel that commits a lifted card to the tray.
const double kRetailLiftCommitTravel = 48;

/// Follow factor applied to each drag update (the "spring damping").
const double kRetailLiftDamping = 0.5;

/// Maximum visual travel of a lifted card, in px.
const double kRetailLiftMaxTravel = 96;

bool retailLiftCommits(double travel) => travel >= kRetailLiftCommitTravel;

/// Horizontal shelf-depth offset for card [index]: ±6px across the viewport,
/// 0 at the centre. Pure so it can be unit-tested.
double retailShelfParallaxOffset({
  required int index,
  required double scrollX,
  required double viewportWidth,
  double cardWidth = kRetailShelfCardWidth,
  double gap = kRetailShelfGap,
}) {
  if (viewportWidth <= 0) return 0;
  final cardCenter = index * (cardWidth + gap) + cardWidth / 2;
  final viewportCenter = scrollX + viewportWidth / 2;
  final progress = ((cardCenter - viewportCenter) / (viewportWidth / 2))
      .clamp(-1.0, 1.0)
      .toDouble();
  return progress * 6.0;
}

/// Depth scale for card [index]: 1.0 at the centre, 0.97 at the edges.
double retailShelfParallaxScale({
  required int index,
  required double scrollX,
  required double viewportWidth,
  double cardWidth = kRetailShelfCardWidth,
  double gap = kRetailShelfGap,
}) {
  if (viewportWidth <= 0) return 1.0;
  final cardCenter = index * (cardWidth + gap) + cardWidth / 2;
  final viewportCenter = scrollX + viewportWidth / 2;
  final progress = ((cardCenter - viewportCenter) / (viewportWidth / 2))
      .clamp(-1.0, 1.0)
      .toDouble()
      .abs();
  return 1.0 - progress * 0.03;
}

/// Luminance-preserving greyscale matrix for unavailable products.
const List<double> _kDesaturateMatrix = <double>[
  0.2126, 0.7152, 0.0722, 0, 0, //
  0.2126, 0.7152, 0.0722, 0, 0, //
  0.2126, 0.7152, 0.0722, 0, 0, //
  0, 0, 0, 1, 0,
];

class RetailProduct {
  final String? businessProfileId;
  final String id;
  final String name;
  final String? description;

  /// The price the shelf SHOWS, in [currency] (cedi first when the server
  /// sent one).
  final double? price;
  final String? currency;

  /// The product's USDC price — what the shared tray (a USDC cart) holds.
  /// Kept apart from [price] so a cedi figure is never put in the tray as
  /// if it were USDC.
  final double? priceUsdc;

  /// The merchant's exact cedi price ("1800.00"), when it has one. A cart of
  /// lines that all have one is checked out in cedis.
  final String? priceGhs;
  final List<String> imageUrls;
  final List<String> tags;
  final Map<String, dynamic> variants;
  final bool available;

  /// What the shop says about stock (only N left, sold out, back soon).
  final ProductStock stock;

  /// The product alone on a transparent background (Photo Studio cut-out).
  final String? cutoutUrl;

  const RetailProduct({
    this.businessProfileId,
    required this.id,
    required this.name,
    this.description,
    this.price,
    this.currency,
    this.priceUsdc,
    this.priceGhs,
    this.imageUrls = const [],
    this.tags = const [],
    this.variants = const {},
    this.available = true,
    this.stock = ProductStock.untracked,
    this.cutoutUrl,
  });

  factory RetailProduct.fromJson(Map<String, dynamic> json) {
    final images = json['imageUrls'] ?? json['images'];
    final tags = json['tags'];
    final variants = json['variants'];
    final stock = ProductStock.fromJson(json);
    // Counted products may arrive as option groups or as the older
    // swatch map. A quick look can only quote a flat price.
    final groups = stock.choices == null
        ? null
        : parseProductOptions(variants, null);
    final flat =
        groups == null ||
        groups.every(
          (g) => g.options.every(
            (o) => o.priceDelta == 0 && (o.priceDeltaGhsPesewas ?? 0) == 0,
          ),
        );
    return RetailProduct(
      businessProfileId: json['businessProfileId']?.toString(),
      id: (json['id'] ?? json['productId'] ?? '').toString(),
      name: (json['name'] ?? json['title'] ?? 'Product').toString(),
      description: json['description']?.toString(),
      price: _toDouble(json['price'] ?? json['priceUsdc']),
      currency: json['currency']?.toString(),
      priceUsdc: _toDouble(json['priceUsdc']),
      priceGhs: AzMoney.ghsExact(json['priceGhs']?.toString()) == null
          ? null
          : json['priceGhs'].toString().trim(),
      stock: stock,
      imageUrls: images is List
          ? images.map((v) => v.toString()).where((v) => v.isNotEmpty).toList()
          : const [],
      tags: tags is List
          ? tags.map((v) => v.toString()).where((v) => v.isNotEmpty).toList()
          : const [],
      variants: groups != null
          ? {
              for (final group in groups)
                if (group.required || group.name == stock.choices?.group)
                  group.name: [for (final option in group.options) option.name],
            }
          : variants is Map
          ? Map<String, dynamic>.from(variants)
          : const {},
      available:
          flat && json['available'] != false && json['isActive'] != false,
    );
  }

  /// The unit price the shared tray holds, in USDC: [priceUsdc] when the
  /// server sent one, else [price] when it is itself USDC (or carries no
  /// currency, the legacy USDC shape). A cedi-only product has none — it is
  /// shown, but it cannot enter a USDC tray.
  double? get trayUnitPriceUsdc {
    final usdc = priceUsdc;
    if (usdc != null && usdc.isFinite && usdc >= 0) return usdc;
    final c = currency?.trim().toUpperCase() ?? '';
    if (c.isEmpty || c == 'USDC' || c == 'USD') return price;
    return null;
  }

  /// Whether this product can go in the tray: available, not sold out, with
  /// a price in cedis or USDC.
  bool get canEnterTray =>
      available &&
      !stock.soldOut &&
      (priceGhs != null || trayUnitPriceUsdc != null);

  /// The add button's label for this product.
  String get addLabel => !available
      ? 'Unavailable'
      : stock.soldOut
      ? (stock.shelfNote ?? 'Sold out')
      : priceGhs == null && trayUnitPriceUsdc == null
      ? 'Price unavailable'
      : 'Add to bag';

  /// The price as the app's one money formatter writes it, the same as the
  /// cart: "GH₵ 1,850.00", with thousands separators. A verified cedi price
  /// is shown digit for digit.
  String get formattedPrice {
    final exactGhs = AzMoney.ghsExact(priceGhs);
    if (exactGhs != null) return exactGhs;
    if (price == null) return 'Price unavailable';
    final code = currency?.trim().toUpperCase() ?? '';
    if (code == 'GHS') return AzMoney.ghs(price!);
    if (code == 'USDC' || code == 'USD' || code.isEmpty) {
      return AzMoney.usdc(price!);
    }
    return '$code${AzMoney.nbsp}${AzMoney.amount(price!)}';
  }

  static double? _toDouble(dynamic value) {
    if (value is num) return value.toDouble();
    return double.tryParse(value?.toString() ?? '');
  }
}

class RetailCollection {
  final String id;
  final String title;
  final String? subtitle;
  final List<RetailProduct> products;

  const RetailCollection({
    required this.id,
    required this.title,
    this.subtitle,
    this.products = const [],
  });
}

typedef RetailLiftCommit = void Function(RetailProduct product);

/// How a shelf sits on the surface around it: the product tiles' surface,
/// the image well behind a product with no photo, and the ledge the row
/// stands on. Without one the shelf uses the app's own card colours.
class RetailShelfStyle {
  final Color tile;
  final Color imageWell;
  final Color ledge;

  const RetailShelfStyle({
    required this.tile,
    required this.imageWell,
    required this.ledge,
  });
}

class RetailCollectionBox extends ConsumerStatefulWidget {
  final RetailCollection collection;
  final ValueChanged<RetailProduct> onProductTap;

  /// When non-null, available cards can be dragged DOWN to commit to the
  /// tray (≥ [kRetailLiftCommitTravel] px of travel). The marketplace stage
  /// does not pass this — it sits in a scrolling page; the storefront does.
  final RetailLiftCommit? liftCommit;

  /// Side margin of the title and the first/last card, so the shelf lines
  /// up with the page around it while the cards still scroll edge to edge.
  final double inset;

  /// Tile, image-well and ledge colours for the surface the shelf sits on;
  /// when set, the row stands on a ledge.
  final RetailShelfStyle? style;

  /// Scroll-linked shelf depth (per-card parallax). Disabled automatically
  /// under reduced motion (aligned with TASK-024).
  final bool enableParallax;

  /// Hold on a card: a quick look (its options, its add).
  final void Function(RetailProduct product)? onProductLongPress;

  /// "See all": the shelf as a full wall. Shown when set.
  final VoidCallback? onSeeAll;

  /// How many products the shelf really holds (the server's count), when
  /// more than the row shows.
  final int? totalCount;

  /// The merchant's featured shelf: marked in its header.
  final bool featured;

  /// Products in the row.
  final int maxProducts;
  final bool showcase;
  final Widget Function(RetailProduct)? shareButton;

  const RetailCollectionBox({
    super.key,
    required this.collection,
    required this.onProductTap,
    this.liftCommit,
    this.enableParallax = true,
    this.inset = 0,
    this.style,
    this.onProductLongPress,
    this.onSeeAll,
    this.totalCount,
    this.featured = false,
    this.maxProducts = 6,
    this.showcase = false,
    this.shareButton,
  });

  @override
  ConsumerState<RetailCollectionBox> createState() =>
      _RetailCollectionBoxState();
}

class _RetailCollectionBoxState extends ConsumerState<RetailCollectionBox> {
  final ScrollController _shelfCtrl = ScrollController();
  double _scrollX = 0;

  @override
  void initState() {
    super.initState();
    _shelfCtrl.addListener(() {
      if (mounted) setState(() => _scrollX = _shelfCtrl.offset);
    });
  }

  @override
  void dispose() {
    _shelfCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = ref.watch(themeProvider.select((t) => t.colors));
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    final products = widget.collection.products
        .take(widget.maxProducts)
        .toList(growable: false);
    if (widget.showcase && products.isNotEmpty) {
      return ShopRack(
        key: ValueKey(
          Object.hash(
            widget.collection.id,
            Object.hashAll(products.map((p) => p.id)),
          ),
        ),
        products: products,
        onOpen: widget.onProductTap,
        shareButton: widget.shareButton,
      );
    }
    final inset = widget.inset;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: EdgeInsets.symmetric(horizontal: inset),
          child: _header(colors, products),
        ),
        const SizedBox(height: AzSpace.md),
        SizedBox(
          height: kRetailShelfHeight,
          child: LayoutBuilder(
            builder: (context, constraints) {
              final viewportWidth = constraints.maxWidth;
              return ListView.separated(
                controller: _shelfCtrl,
                padding: EdgeInsets.symmetric(horizontal: inset),
                // Cards lift out of the rail during a drag — do not clip.
                clipBehavior: Clip.none,
                scrollDirection: Axis.horizontal,
                itemCount: products.length,
                separatorBuilder: (_, __) =>
                    const SizedBox(width: kRetailShelfGap),
                itemBuilder: (context, index) => SizedBox(
                  width: kRetailShelfCardWidth,
                  child: _ParallaxCard(
                    index: index,
                    // The inset moves every card right by the same amount.
                    scrollX: _scrollX - inset,
                    viewportWidth: viewportWidth,
                    enabled: widget.enableParallax && !reduceMotion,
                    child: _LiftableCard(
                      style: widget.style,
                      product: products[index],
                      onTap: () => widget.onProductTap(products[index]),
                      onLongPress: widget.onProductLongPress == null
                          ? null
                          : () => widget.onProductLongPress!(products[index]),
                      onCommit: widget.liftCommit == null
                          ? null
                          : () => widget.liftCommit!(products[index]),
                    ),
                  ),
                ),
              );
            },
          ),
        ),
        if (widget.style != null)
          // The ledge the row stands on: a flat lip, no shadow.
          Padding(
            key: const Key('retail-shelf-ledge'),
            padding: EdgeInsets.fromLTRB(
              (inset - 6).clamp(0.0, inset),
              4,
              (inset - 6).clamp(0.0, inset),
              0,
            ),
            child: Container(
              height: 6,
              decoration: BoxDecoration(
                color: widget.style!.ledge,
                borderRadius: BorderRadius.circular(3),
              ),
            ),
          ),
      ],
    );
  }

  Widget _header(AzamanColors colors, List<RetailProduct> products) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Flexible(
                    child: Text(
                      widget.collection.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AzText.titleL.copyWith(color: colors.textPrimary),
                    ),
                  ),
                  if (widget.featured) ...[
                    const SizedBox(width: AzSpace.xs),
                    Container(
                      key: const Key('retail-shelf-featured'),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: colors.accent.withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Text(
                        'Featured',
                        style: AzText.caption.copyWith(
                          color: colors.accent,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
              if (widget.collection.subtitle?.isNotEmpty == true) ...[
                const SizedBox(height: AzSpace.xxs),
                Text(
                  widget.collection.subtitle!,
                  style: AzText.bodyS.copyWith(color: colors.textTertiary),
                ),
              ],
            ],
          ),
        ),
        if (widget.onSeeAll != null)
          // In the ink of the tone the shelf sits on, as Eat's section
          // links are: never an accent that fights the lower tone.
          Semantics(
            button: true,
            label:
                'See all ${widget.totalCount ?? widget.collection.products.length} '
                'in ${widget.collection.title}',
            excludeSemantics: true,
            child: InkWell(
              key: Key('retail-shelf-see-all-${widget.collection.id}'),
              onTap: widget.onSeeAll,
              customBorder: const StadiumBorder(),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: AzSpace.sm,
                  vertical: AzSpace.xs,
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      'See all ${widget.totalCount ?? widget.collection.products.length}',
                      style: AzText.caption.copyWith(
                        color: colors.textPrimary,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(width: 2),
                    Icon(
                      HugeIconsStroke.arrowRight01,
                      size: 16,
                      color: colors.textPrimary,
                    ),
                  ],
                ),
              ),
            ),
          )
        else if (widget.collection.products.length > 1)
          Text(
            // Honest count: when the shelf shows fewer products than
            // the collection holds, say so instead of understating.
            products.length < widget.collection.products.length
                ? '${products.length} of '
                      '${widget.collection.products.length} items'
                : '${products.length} items',
            style: AzText.caption.copyWith(color: colors.textTertiary),
          ),
      ],
    );
  }
}

/// Scroll-linked depth: cards off the viewport centre translate and shrink
/// slightly, so the shelf reads as a shallow 3-D rack.
class _ParallaxCard extends StatelessWidget {
  final int index;
  final double scrollX;
  final double viewportWidth;
  final bool enabled;
  final Widget child;

  const _ParallaxCard({
    required this.index,
    required this.scrollX,
    required this.viewportWidth,
    required this.enabled,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    if (!enabled) return child;
    final dx = retailShelfParallaxOffset(
      index: index,
      scrollX: scrollX,
      viewportWidth: viewportWidth,
    );
    final scale = retailShelfParallaxScale(
      index: index,
      scrollX: scrollX,
      viewportWidth: viewportWidth,
    );
    return Transform.translate(
      offset: Offset(dx, 0),
      child: Transform.scale(scale: scale, child: child),
    );
  }
}

/// The lift gesture: a vertical drag claims the card (the horizontal list
/// keeps horizontal drags), the card follows with damping, and a release
/// after ≥ [kRetailLiftCommitTravel] px commits. A miss settles back with an
/// easeOutBack spring. Reduced motion disables the gesture entirely — the
/// quick-look button remains the primary path.
class _LiftableCard extends StatefulWidget {
  final RetailProduct product;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;
  final VoidCallback? onCommit;
  final RetailShelfStyle? style;

  const _LiftableCard({
    required this.product,
    required this.onTap,
    this.onLongPress,
    this.onCommit,
    this.style,
  });

  @override
  State<_LiftableCard> createState() => _LiftableCardState();
}

class _LiftableCardState extends State<_LiftableCard>
    with SingleTickerProviderStateMixin {
  late final AnimationController _settle;
  double _travel = 0;
  double _settleFrom = 0;
  bool _dragging = false;

  @override
  void initState() {
    super.initState();
    _settle = AnimationController(vsync: this, duration: MotionTokens.standard);
  }

  @override
  void dispose() {
    _settle.dispose();
    super.dispose();
  }

  bool get _liftEnabled {
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    return widget.onCommit != null &&
        widget.product.available &&
        // An unknown price can never be a blind commit — the tray must not
        // accept a product whose price the server did not send.
        widget.product.canEnterTray &&
        !reduceMotion;
  }

  double get _visualTravel => _dragging
      ? _travel
      : _settleFrom * (1 - Curves.easeOutBack.transform(_settle.value));

  void _onDragStart(DragStartDetails details) {
    setState(() {
      _dragging = true;
      _settleFrom = 0;
      _travel = 0;
    });
    _settle.stop();
  }

  void _onDragUpdate(DragUpdateDetails details) {
    setState(() {
      _travel = (_travel + details.delta.dy * kRetailLiftDamping)
          .clamp(0.0, kRetailLiftMaxTravel)
          .toDouble();
    });
  }

  void _onDragEnd(DragEndDetails details) {
    final committed = retailLiftCommits(_travel);
    setState(() {
      _dragging = false;
      _settleFrom = _travel;
      _travel = 0;
    });
    if (committed) widget.onCommit!();
    _settle.forward(from: 0);
  }

  @override
  Widget build(BuildContext context) {
    final travel = _visualTravel;
    final liftRatio = (travel / kRetailLiftMaxTravel).clamp(0.0, 1.0);
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onVerticalDragStart: _liftEnabled ? _onDragStart : null,
      onVerticalDragUpdate: _liftEnabled ? _onDragUpdate : null,
      onVerticalDragEnd: _liftEnabled ? _onDragEnd : null,
      child: Transform.translate(
        offset: Offset(0, travel),
        child: Transform.scale(
          scale: 1.0 + liftRatio * 0.06,
          child: DecoratedBox(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(AzRadius.lg),
              boxShadow: travel > 0
                  ? [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.20 * liftRatio),
                        blurRadius: 20,
                        offset: const Offset(0, 10),
                      ),
                    ]
                  : const [],
            ),
            child: RetailProductCard(
              product: widget.product,
              onTap: widget.onTap,
              onLongPress: widget.onLongPress,
              style: widget.style,
            ),
          ),
        ),
      ),
    );
  }
}

class RetailProductCard extends ConsumerStatefulWidget {
  final RetailProduct product;
  final VoidCallback onTap;

  /// Hold: a quick look. Null when the shelf offers none.
  final VoidCallback? onLongPress;

  /// The shelf's tile and image-well colours; the app's card colours when
  /// null.
  final RetailShelfStyle? style;

  const RetailProductCard({
    super.key,
    required this.product,
    required this.onTap,
    this.onLongPress,
    this.style,
  });

  @override
  ConsumerState<RetailProductCard> createState() => _RetailProductCardState();
}

class _RetailProductCardState extends ConsumerState<RetailProductCard> {
  @override
  Widget build(BuildContext context) {
    final colors = ref.watch(themeProvider.select((t) => t.colors));
    final product = widget.product;
    // The Photo Studio cut-out, when the shop has one, stands on the shelf's
    // one clean backdrop (the image well), whole and uncropped, so phone
    // photos read as a tidy shelf. Otherwise the first photo fills the well.
    final cutout = product.cutoutUrl;
    final image =
        cutout ?? (product.imageUrls.isEmpty ? null : product.imageUrls.first);
    return Semantics(
      button: true,
      label: '${product.name}, ${product.formattedPrice}',
      child: Material(
        color: widget.style?.tile ?? colors.surface,
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AzRadius.lg),
          side: widget.style == null
              ? BorderSide(color: colors.divider)
              : BorderSide.none,
        ),
        child: InkWell(
          onTap: product.available ? widget.onTap : null,
          onLongPress: widget.onLongPress,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: image == null
                    ? _desaturateWhenUnavailable(
                        _RetailImageFallback(well: widget.style?.imageWell),
                      )
                    : _desaturateWhenUnavailable(
                        cutout != null
                            ? ColoredBox(
                                key: Key('retail-cutout-${product.id}'),
                                color:
                                    widget.style?.imageWell ??
                                    colors.softSurface,
                                child: Padding(
                                  padding: const EdgeInsets.all(10),
                                  child: AzamanNetworkImage(
                                    imageUrl: cutout,
                                    fit: BoxFit.contain,
                                    errorWidget: (_, __, ___) =>
                                        _RetailImageFallback(
                                          well: widget.style?.imageWell,
                                        ),
                                  ),
                                ),
                              )
                            : AzamanNetworkImage(
                                imageUrl: image,
                                fit: BoxFit.cover,
                                errorWidget: (_, __, ___) =>
                                    _RetailImageFallback(
                                      well: widget.style?.imageWell,
                                    ),
                              ),
                      ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(10, 9, 10, 10),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // The unavailable state covers the whole card: the
                    // title greys out with the image. The state line below
                    // deliberately stays at full strength so the reason is
                    // always readable.
                    _desaturateWhenUnavailable(
                      AzFitText(
                        product.name,
                        maxLines: 2,
                        style: AzText.bodyL.copyWith(
                          color: colors.textPrimary,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    const SizedBox(height: 4),
                    AzFitText(
                      product.available
                          ? product.formattedPrice
                          : 'Currently unavailable',
                      maxLines: 2,
                      largeLines: product.available ? 1 : 2,
                      style: AzText.bodyS.copyWith(
                        color: product.available && !product.stock.soldOut
                            ? colors.accent
                            : colors.textTertiary,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    // "Only 2 left", "Sold out", "Back 20 Dec": the shop's
                    // own count, said only when there is something to say.
                    if (product.available && product.stock.shelfNote != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 2),
                        child: StockNote(
                          key: ValueKey('stock-note-${product.id}'),
                          stock: product.stock,
                          quietColor: colors.textSecondary,
                          fontSize: 11,
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// Applies the unavailable presentation — luminance-preserving
  /// desaturation plus a dim — to ANY part of the card (image, title), so
  /// the whole product reads as out of stock. The state line is never
  /// wrapped: its text must stay readable.
  Widget _desaturateWhenUnavailable(Widget content) {
    if (widget.product.available && !widget.product.stock.soldOut) {
      return content;
    }
    return ColorFiltered(
      colorFilter: const ColorFilter.matrix(_kDesaturateMatrix),
      child: Opacity(opacity: 0.55, child: content),
    );
  }
}

Future<void> showRetailQuickLook(
  BuildContext context, {
  required RetailProduct product,
  required ValueChanged<RetailCartSelection> onAddToCart,
}) {
  // NEW-B: Panel weight. The quick-look body is a SingleChildScrollView, so
  // classify() returns panel, and the add-to-cart row is the pinned commit.
  return AzamanSheet.showPanel<void>(
    context,
    builder: (sheetContext, scrollController) => RetailQuickLookSheet(
      product: product,
      scrollController: scrollController,
      onAddToCart: (selection) {
        Navigator.of(sheetContext).pop();
        onAddToCart(selection);
      },
    ),
  );
}

class RetailCartSelection {
  final RetailProduct product;
  final Map<String, String> variants;
  final int quantity;

  const RetailCartSelection({
    required this.product,
    this.variants = const {},
    this.quantity = 1,
  });
}

class RetailQuickLookSheet extends ConsumerStatefulWidget {
  final RetailProduct product;
  final ValueChanged<RetailCartSelection> onAddToCart;

  /// The sheet's own scroll controller, supplied by [showRetailQuickLook].
  final ScrollController scrollController;

  const RetailQuickLookSheet({
    super.key,
    required this.product,
    required this.onAddToCart,
    required this.scrollController,
  });

  @override
  ConsumerState<RetailQuickLookSheet> createState() =>
      _RetailQuickLookSheetState();
}

class _RetailQuickLookSheetState extends ConsumerState<RetailQuickLookSheet> {
  final Map<String, String> _selections = {};
  int _quantity = 1;

  bool get _allVariantsSelected =>
      widget.product.variants.keys.every(_selections.containsKey);

  @override
  Widget build(BuildContext context) {
    final colors = ref.watch(themeProvider.select((t) => t.colors));
    final image = widget.product.imageUrls.isEmpty
        ? null
        : widget.product.imageUrls.first;
    final variants = widget.product.variants;
    final product = widget.product;
    final left = ref
        .watch(cartProvider)
        .remainingStock(
          product.businessProfileId,
          product.id,
          product.stock.left,
          product.stock.choices,
          _selections,
        );
    final canIncrease = left == null || _quantity < left;

    // NEW-B: the weight owns surface, radius, handle and safe-area, so the old
    // SafeArea + Material + clip are deleted. The Add-to-bag row is PINNED
    // below the scroll area — see §I.8.3. It used to be the last child of the
    // scroll view, and on a Panel opened at the 45% rest detent that put the
    // one control the whole sheet exists for below the fold.
    return Padding(
      padding: const EdgeInsets.fromLTRB(18, 8, 18, 20),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Flexible(
            child: SingleChildScrollView(
              controller: widget.scrollController,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          'Quick look',
                          style: AzText.titleL.copyWith(
                            color: colors.textPrimary,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                      IconButton(
                        tooltip: 'Close',
                        onPressed: () => Navigator.of(context).pop(),
                        icon: Icon(
                          HugeIconsSolid.cancel01,
                          size: 20,
                          color: colors.textTertiary,
                        ),
                      ),
                    ],
                  ),
                  if (shopCanSpin(widget.product.imageUrls))
                    ClipRRect(
                      borderRadius: BorderRadius.circular(AzRadius.lg),
                      child: AspectRatio(
                        aspectRatio: 1.2,
                        child: ShopProductSpin(
                          photoUrls: widget.product.imageUrls,
                          productName: widget.product.name,
                          fallback: const _RetailImageFallback(),
                        ),
                      ),
                    )
                  else if (image != null)
                    ClipRRect(
                      borderRadius: BorderRadius.circular(AzRadius.lg),
                      child: AspectRatio(
                        aspectRatio: 1.2,
                        child: AzamanNetworkImage(
                          imageUrl: image,
                          fit: BoxFit.cover,
                          errorWidget: (_, __, ___) =>
                              const _RetailImageFallback(),
                        ),
                      ),
                    ),
                  const SizedBox(height: AzSpace.md),
                  Text(
                    widget.product.name,
                    style: AzText.titleL.copyWith(
                      color: colors.textPrimary,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: AzSpace.xxs),
                  Text(
                    widget.product.formattedPrice,
                    style: AzText.money(colors.accent, size: AzText.sizeTitle),
                  ),
                  if (widget.product.description?.isNotEmpty == true) ...[
                    const SizedBox(height: AzSpace.sm),
                    Text(
                      widget.product.description!,
                      style: AzText.body.copyWith(color: colors.textSecondary),
                    ),
                  ],
                  if (variants.isNotEmpty) ...[
                    const SizedBox(height: AzSpace.md),
                    for (final entry in variants.entries)
                      RetailVariantSwatches(
                        keyName: entry.key,
                        values: _variantValues(entry.value),
                        selected: _selections[entry.key],
                        colors: colors,
                        onSelected: (value) =>
                            setState(() => _selections[entry.key] = value),
                      ),
                  ],
                  const SizedBox(height: AzSpace.md),
                  Row(
                    children: [
                      Text(
                        'Quantity',
                        style: AzText.label.copyWith(
                          color: colors.textSecondary,
                        ),
                      ),
                      const Spacer(),
                      IconButton(
                        tooltip: 'Decrease quantity',
                        onPressed: _quantity > 1
                            ? () => setState(() => _quantity--)
                            : null,
                        icon: Icon(
                          HugeIconsStroke.minusSign,
                          size: 18,
                          color: _quantity > 1
                              ? colors.textSecondary
                              : colors.divider,
                        ),
                        visualDensity: VisualDensity.compact,
                      ),
                      AnimatedSwitcher(
                        duration: MotionTokens.microInteraction,
                        transitionBuilder: (child, animation) =>
                            ScaleTransition(scale: animation, child: child),
                        child: Text(
                          '$_quantity',
                          key: ValueKey(_quantity),
                          style: AzText.title.copyWith(
                            color: colors.textPrimary,
                          ),
                        ),
                      ),
                      IconButton(
                        tooltip: 'Increase quantity',
                        onPressed: canIncrease
                            ? () => setState(() => _quantity++)
                            : null,
                        icon: Icon(
                          HugeIconsStroke.plusSign,
                          size: 18,
                          color: canIncrease ? colors.accent : colors.divider,
                        ),
                        visualDensity: VisualDensity.compact,
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                ],
              ),
            ),
          ),
          SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              // An unknown price is not zero — never commit it to the tray.
              onPressed:
                  widget.product.canEnterTray &&
                      _allVariantsSelected &&
                      (left == null || _quantity <= left)
                  ? () => widget.onAddToCart(
                      RetailCartSelection(
                        product: widget.product,
                        variants: Map.unmodifiable(_selections),
                        quantity: _quantity,
                      ),
                    )
                  : null,
              icon: const Icon(HugeIconsStroke.shoppingBag01, size: 18),
              label: Text(
                product.stock.soldOutFor(_selections)
                    ? 'Sold out'
                    : left == 0
                    ? 'All available units in bag'
                    : left != null && _quantity > left
                    ? 'Only $left more available'
                    : product.addLabel,
              ),
            ),
          ),
        ],
      ),
    );
  }

  List<String> _variantValues(dynamic raw) {
    final values = raw is List
        ? raw
              .map((value) => value.toString())
              .where((value) => value.isNotEmpty)
              .toList()
        : [raw.toString()];
    return values;
  }
}

class _RetailImageFallback extends ConsumerWidget {
  const _RetailImageFallback({this.well});

  final Color? well;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = ref.watch(themeProvider.select((t) => t.colors));
    return ColoredBox(
      color: well ?? colors.softSurface,
      child: Center(
        child: Icon(
          HugeIconsStroke.shoppingBag01,
          size: 34,
          color: colors.textTertiary,
        ),
      ),
    );
  }
}
