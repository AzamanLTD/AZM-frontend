// =============================================================================
// SHOP PRODUCT PAGE — one product, the way a shopper decides on it.
//
// A square photo first (a 3D turn when the shop has shot four or more angles,
// a swipe gallery otherwise), then the name, the cedi price, the stock line,
// the size and colour chips, how it gets to you, the shop that sells it, more
// from the shop and what you looked at before. A fixed bar carries the
// quantity and one button with the line's total, so the way to buy never
// scrolls away.
//
// Everything comes from the product the shelf already loaded. Nothing is
// invented: a price the shop has not set is "—", delivery is "chosen at
// checkout" because the server sends no estimate, and there are no star
// ratings because the server keeps no product reviews. The page adds to the
// cart through the same action as everywhere else (addStoreProductToCart), so
// cedi/USDC rules, sold-out and the one-store-per-cart prompt stay in one
// place.
//
// Tiers (plan U.4): Full eases the photo in; Lite and Still show it at rest.
// No frosted glass; the round buttons are solid.
// =============================================================================

import 'package:flutter/material.dart';
import 'package:azaman/providers/cart_provider.dart';
import 'package:azaman/screens/store_story_screen.dart';
import 'package:azaman/services/store_shelf.dart';
import 'package:azaman/marketplace/shop/shop_fit_notes.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hugeicons_pro/hugeicons.dart';

import 'package:azaman/marketplace/share/marketplace_share.dart';
import 'package:azaman/marketplace/share/marketplace_share_sheet.dart';
import 'package:azaman/marketplace/shop/product_question_screen.dart';
import 'package:azaman/marketplace/shop/product_stock.dart';
import 'package:azaman/marketplace/shop/shop_aisles_screen.dart'
    show shopPriceLabel, shopUnavailableLabel;
import 'package:azaman/marketplace/shop/shop_storefront_render.dart'
    show ShopProductSpin, shopCanSpin;
import 'package:azaman/marketplace/store_price.dart'
    show cediDeltaLabel, cediTimes;
import 'package:azaman/models/business_models.dart';
import 'package:azaman/safety/store_report.dart';
import 'package:azaman/models/product_options.dart';
import 'package:azaman/models/store_offer.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/services/business_service.dart';
import 'package:azaman/theme/az_radius.dart';
import 'package:azaman/theme/az_space.dart';
import 'package:azaman/theme/az_text.dart';
import 'package:azaman/utils/az_money.dart';
import 'package:azaman/utils/azaman_haptics.dart';
import 'package:azaman/utils/offer_words.dart';
import 'package:azaman/visual/az_tier.dart' show azReducedMotion;
import 'package:azaman/widgets/azaman_network_image.dart';
import 'package:azaman/widgets/marketplace/product_options_sheet.dart'
    show ProductChoice;
import 'package:azaman/widgets/marketplace/store_cart_actions.dart';
import 'package:azaman/widgets/marketplace/store_order_pay.dart'
    show storeUsdcLabel;
import 'package:azaman/widgets/marketplace/testing_tag.dart';

/// The products this shopper looked at, newest first. Lives for the session;
/// nothing is sent anywhere.
typedef ShopVisit = ({BusinessProfile seller, BusinessProduct product});

final shopVisitAccountProvider = Provider<String?>(
  (ref) => ref.watch(
    authProvider.select((a) => a.isAuthenticated ? a.user?.azamanId : null),
  ),
);

final shopVisitsProvider = StateProvider<List<ShopVisit>>((ref) {
  ref.watch(shopVisitAccountProvider);
  return const [];
});

final shopRecentlyViewedProvider = Provider<List<BusinessProduct>>(
  (ref) => [for (final visit in ref.watch(shopVisitsProvider)) visit.product],
);

void rememberShopVisit(
  WidgetRef ref,
  BusinessProfile seller,
  BusinessProduct product,
) {
  if (seller.id.isEmpty ||
      product.id.isEmpty ||
      product.businessProfileId != seller.id) {
    return;
  }
  final visits = ref.read(shopVisitsProvider.notifier);
  visits.state = [
    (seller: seller, product: product),
    ...visits.state.where(
      (v) => v.product.id != product.id || v.seller.id != seller.id,
    ),
  ].take(8).toList(growable: false);
}

final refreshShopListingProvider =
    Provider<Future<BusinessProduct?> Function(String)>(
      (ref) => ref.watch(businessServiceProvider).getProductById,
    );

/// [seen] with [product] moved to the front, at most [limit] long.
List<BusinessProduct> shopRecentlyViewedWith(
  List<BusinessProduct> seen,
  BusinessProduct product, {
  int limit = 8,
}) => [product, ...seen.where((p) => p.id != product.id)].take(limit).toList();

/// What the main button says for a product that is not (yet) addable, or null.
String? shopAddBlocker({
  required String? unavailable,
  required String? selectionProblem,
}) => unavailable ?? selectionProblem;

class ShopProductPage extends ConsumerStatefulWidget {
  const ShopProductPage({
    super.key,
    required this.business,
    required this.product,
    this.moreFromShop = const [],
    this.returnsToBag = false,
    this.detailStyle,
  });

  final String? detailStyle;
  final BusinessProfile business;
  final BusinessProduct product;

  /// The shop's other products, for the "More from" rail.
  final List<BusinessProduct> moreFromShop;

  /// A floating storefront bag already acknowledges a successful addition.
  final bool returnsToBag;

  @override
  ConsumerState<ShopProductPage> createState() => _ShopProductPageState();
}

class _ShopProductPageState extends ConsumerState<ShopProductPage> {
  final OptionSelection _selection = {};
  int _quantity = 1;
  bool _adding = false;
  final ScrollController _scroll = ScrollController();
  bool _barSolid = false;

  List<ProductOptionGroup> get _groups => widget.product.optionGroups;

  @override
  void initState() {
    super.initState();
    // After the first frame: a provider may not change while the tree builds.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      rememberShopVisit(ref, widget.business, widget.product);
    });
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  void _onScroll(double photoSide) {
    final solid = _scroll.hasClients && _scroll.offset > photoSide - 96;
    if (solid != _barSolid) setState(() => _barSolid = solid);
  }

  void _toggle(ProductOptionGroup g, ProductOption o) {
    AzamanHaptics.selection();
    setState(() {
      final chosen = [...(_selection[g.name] ?? const <String>[])];
      if (g.single) {
        if (chosen.contains(o.name)) {
          if (!g.required) chosen.clear();
        } else {
          chosen
            ..clear()
            ..add(o.name);
        }
      } else if (chosen.contains(o.name)) {
        chosen.remove(o.name);
      } else if (chosen.length < g.maxSelection) {
        chosen.add(o.name);
      }
      _selection[g.name] = chosen;
    });
  }

  Future<void> _add({required double? unit, required String? unitGhs}) async {
    if (_adding) return;
    setState(() => _adding = true);
    final added = await addStoreProductToCart(
      context,
      ref,
      business: widget.business,
      product: widget.product,
      announce:
          !widget.returnsToBag || MediaQuery.accessibleNavigationOf(context),
      quantity: _quantity,
      choice: widget.product.hasOptions
          ? ProductChoice(
              unitPrice: unit,
              unitPriceGhs: unitGhs,
              variants: selectionAsVariants(_selection),
              quantity: _quantity,
            )
          : null,
    );
    if (!mounted) return;
    setState(() => _adding = false);
    if (added) Navigator.of(context).maybePop();
  }

  @override
  Widget build(BuildContext context) {
    final colors = ref.watch(themeProvider.select((t) => t.colors));
    final product = widget.product;
    final chartGroups = _groups;
    final chartSizes = [
      for (final g in chartGroups)
        if (g.isVariant)
          for (final option in g.options)
            if (option.bodySize != null) option,
    ];
    final sizeCategory = chartSizes.isEmpty
        ? fitCategoryFor(product.category)
        : fitCategoryFor(chartSizes.first.bodySize!.kind);
    final width = MediaQuery.sizeOf(context).width;
    final photoSide = width.clamp(280.0, 520.0);
    final unavailable = shopUnavailableLabel(product);

    final unit = product.hasOptions
        ? configuredUnitPrice(product.priceUsdc, _groups, _selection)
        : product.knownPriceUsdc;
    final unitGhs = product.hasOptions
        ? configuredUnitPriceGhs(product.priceGhs, _groups, _selection)
        : product.priceGhs;
    // The basket keeps the price before the offer; what is shown is after it.
    final offer = unavailable == null ? product.offerNow : null;
    final unitNow = offer?.priceFor(unitGhs) ?? unitGhs;
    final unitLabel = AzMoney.ghsExact(unitNow);
    final total = AzMoney.ghsExact(cediTimes(unitNow, _quantity));
    final selectionProblem = product.hasOptions
        ? optionSelectionProblem(_groups, _selection)
        : null;
    final priced = unitGhs != null && unitLabel != null;
    final left = ref
        .watch(cartProvider)
        .remainingStock(
          widget.business.id,
          widget.product.id,
          widget.product.stock.left,
          widget.product.stock.choices,
          selectionAsVariants(_selection),
        );
    final blocker = shopAddBlocker(
      unavailable: unavailable,
      selectionProblem:
          selectionProblem ??
          (left != null && _quantity > left
              ? (left == 0
                    ? widget.product.stock.soldOutFor(
                            selectionAsVariants(_selection),
                          )
                          ? 'Sold out'
                          : 'All available units in bag'
                    : 'Only $left more available')
              : null) ??
          (priced ? null : 'Price unavailable'),
    );

    final recent = [
      for (final p in ref.watch(shopRecentlyViewedProvider))
        if (p.id != product.id && p.businessProfileId == widget.business.id) p,
    ];
    final more = [
      for (final p in widget.moreFromShop)
        if (p.id != product.id && p.businessProfileId == widget.business.id) p,
    ];

    final clearance = MediaQuery.paddingOf(context).bottom;
    final share = MarketplaceShare.product(widget.business, product);
    final seller = ref.watch(storySellerProvider);
    return Scaffold(
      key: const Key('shop-product-page'),
      backgroundColor: colors.background,
      body: Stack(
        children: [
          NotificationListener<ScrollUpdateNotification>(
            onNotification: (_) {
              _onScroll(photoSide);
              return false;
            },
            child: CustomScrollView(
              controller: _scroll,
              slivers: [
                SliverToBoxAdapter(
                  child: _Photos(
                    key: const Key('shop-product-photos'),
                    product: product,
                    side: photoSide,
                    colors: colors,
                    unavailable: unavailable,
                  ),
                ),
                SliverToBoxAdapter(
                  child: Transform.translate(
                    offset: const Offset(0, -AzSpace.xl),
                    child: Container(
                      decoration: BoxDecoration(
                        color: colors.background,
                        borderRadius: AzRadius.sheetTop,
                      ),
                      padding: const EdgeInsets.fromLTRB(
                        AzSpace.xl,
                        AzSpace.xl,
                        AzSpace.xl,
                        0,
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            product.name,
                            key: const Key('shop-product-name'),
                            style: AzText.titleXl.copyWith(
                              fontFamily: switch (widget.detailStyle) {
                                'editorial' => 'DMSerifDisplay',
                                'poster' => 'Anton',
                                _ => AzText.titleXl.fontFamily,
                              },
                              fontSize:
                                  const [
                                    'editorial',
                                    'poster',
                                  ].contains(widget.detailStyle)
                                  ? 30
                                  : null,
                              color: colors.textPrimary,
                            ),
                          ),
                          const SizedBox(height: AzSpace.xs),
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.center,
                            children: [
                              Text(
                                unitLabel ?? shopPriceLabel(product),
                                key: const Key('shop-product-price'),
                                style: AzText.titleL.copyWith(
                                  color: colors.textPrimary,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                              if (product.hasOptions && unitLabel != null) ...[
                                const SizedBox(width: AzSpace.sm),
                                Text(
                                  'each',
                                  style: AzText.bodyS.copyWith(
                                    color: colors.textTertiary,
                                  ),
                                ),
                              ],
                              const Spacer(),
                              if (unavailable == null &&
                                  product.stock.state == StockState.low &&
                                  product.stock.left != null)
                                StockNote(
                                  stock: product.stock,
                                  quietColor: colors.textSecondary,
                                  fontSize: 12,
                                ),
                            ],
                          ),
                          if (offer != null) ...[
                            const SizedBox(height: AzSpace.xxs),
                            _OfferLines(
                              key: const Key('shop-product-offer'),
                              offer: offer,
                              was: unitNow == unitGhs ? null : unitGhs,
                              colors: colors,
                            ),
                          ],
                          if (unavailable != null) ...[
                            const SizedBox(height: AzSpace.sm),
                            Text(
                              unavailable,
                              key: const Key('shop-product-off'),
                              style: AzText.bodyL.copyWith(
                                color: colors.textSecondary,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ],
                          if (sizeCategory case final category?)
                            TextButton.icon(
                              onPressed: () => showShopFitNotes(
                                context,
                                category: category,
                                sizes: chartSizes,
                                soldOut: {
                                  for (final g in chartGroups)
                                    if (g.isVariant)
                                      for (final o in g.options)
                                        if (soldOutSize(
                                          product,
                                          g.name,
                                          o.name,
                                        ))
                                          o,
                                },
                              ),
                              icon: const Icon(HugeIconsStroke.settings02),
                              label: const Text('My sizes'),
                            ),
                          for (final g in _groups) ...[
                            const SizedBox(height: AzSpace.xl),
                            _OptionGroup(
                              group: g,
                              chosen: _selection[g.name] ?? const [],
                              baseGhs: AzMoney.ghsExact(product.priceGhs),
                              colors: colors,
                              onToggle: (o) => _toggle(g, o),
                            ),
                          ],
                          const SizedBox(height: AzSpace.xl),
                          if (share != null &&
                              widget.business.id.isNotEmpty &&
                              product.id.isNotEmpty) ...[
                            OutlinedButton.icon(
                              key: const Key('shop-product-question'),
                              style: OutlinedButton.styleFrom(
                                minimumSize: const Size(0, 48),
                                foregroundColor: colors.textPrimary,
                              ),
                              onPressed: () => Navigator.of(context).push(
                                MaterialPageRoute<void>(
                                  builder: (_) => ProductQuestionScreen(
                                    business: widget.business,
                                    product: product,
                                  ),
                                ),
                              ),
                              icon: const Icon(HugeIconsStroke.message01),
                              label: const Text('Ask the shop'),
                            ),
                            const SizedBox(height: AzSpace.sm),
                          ],
                          _InfoCard(
                            key: const Key('shop-product-delivery'),
                            icon: HugeIconsStroke.deliveryTruck01,
                            title: 'Delivery or pickup',
                            body:
                                'You choose how it reaches you at checkout, and '
                                'the shop confirms the time.',
                            colors: colors,
                          ),
                          const SizedBox(height: AzSpace.sm),
                          _InfoCard(
                            key: const Key('shop-product-protected'),
                            icon: HugeIconsStroke.store01,
                            title: widget.business.isTesting
                                ? 'A testing shop'
                                : 'Pay the shop directly',
                            body: widget.business.isTesting
                                ? 'This shop belongs to Azaman and is for trying the app. Nothing is charged and nothing is delivered.'
                                : 'Wait for the shop to accept. Pay outside Azaman by mobile money or bank, then upload proof.',
                            colors: colors,
                          ),
                          if (widget.business.isVerified) ...[
                            const SizedBox(height: AzSpace.sm),
                            _InfoCard(
                              key: const Key('shop-product-verified'),
                              icon: HugeIconsStroke.checkmarkBadge01,
                              title: 'Verified seller',
                              body:
                                  '${widget.business.businessName} has passed '
                                  "Azaman's business checks.",
                              colors: colors,
                            ),
                          ],
                          if ((product.description ?? '')
                              .trim()
                              .isNotEmpty) ...[
                            const SizedBox(height: AzSpace.xl),
                            Text(
                              'About this product',
                              style: AzText.title.copyWith(
                                color: colors.textPrimary,
                              ),
                            ),
                            const SizedBox(height: AzSpace.xs),
                            Text(
                              product.description!.trim(),
                              key: const Key('shop-product-about'),
                              style: AzText.body.copyWith(
                                color: colors.textSecondary,
                                height: 1.45,
                              ),
                            ),
                          ],
                          const SizedBox(height: AzSpace.xl),
                          _SoldBy(
                            key: const Key('shop-product-seller'),
                            business: widget.business,
                            colors: colors,
                          ),
                          ReportGoodLink(
                            product: product,
                            color: colors.textSecondary,
                          ),
                          if (more.isNotEmpty) ...[
                            const SizedBox(height: AzSpace.xxl),
                            _Rail(
                              key: const Key('shop-product-more'),
                              title:
                                  'More from ${widget.business.businessName}',
                              products: more,
                              colors: colors,
                              onOpen: _openOther,
                            ),
                          ],
                          if (recent.isNotEmpty) ...[
                            const SizedBox(height: AzSpace.xxl),
                            _Rail(
                              key: const Key('shop-product-recent'),
                              title: 'Recently viewed',
                              products: recent,
                              colors: colors,
                              onOpen: _openOther,
                            ),
                          ],
                          // Room for the fixed bar.
                          SizedBox(height: 120 + clearance),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          if (_barSolid)
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              child: Container(
                key: const Key('shop-product-topbar'),
                height: MediaQuery.paddingOf(context).top + 64,
                padding: EdgeInsets.only(
                  top: MediaQuery.paddingOf(context).top,
                  left: 72,
                  right: share == null ? AzSpace.lg : 72,
                ),
                alignment: Alignment.centerLeft,
                decoration: BoxDecoration(
                  color: colors.background,
                  border: Border(bottom: BorderSide(color: colors.divider)),
                ),
                child: Text(
                  product.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AzText.title.copyWith(color: colors.textPrimary),
                ),
              ),
            ),
          Positioned(
            top: MediaQuery.paddingOf(context).top + AzSpace.sm,
            left: AzSpace.md,
            child: _RoundButton(
              key: const Key('shop-product-back'),
              icon: HugeIconsStroke.arrowLeft01,
              label: 'Back',
              colors: colors,
              onTap: () => Navigator.of(context).maybePop(),
            ),
          ),
          if (share != null)
            Positioned(
              top: MediaQuery.paddingOf(context).top + AzSpace.sm,
              right: AzSpace.md,
              child: _RoundButton(
                key: const Key('shop-product-share'),
                icon: HugeIconsStroke.share01,
                label: 'Share product',
                colors: colors,
                onTap: () => showMarketplaceShareSheet(context, share),
              ),
            ),
          if (seller != null && seller.id == widget.business.id)
            Positioned(
              top: MediaQuery.paddingOf(context).top + AzSpace.sm,
              right: AzSpace.md + (share == null ? 0 : 56),
              child: _RoundButton(
                key: const Key('shop-product-to-story'),
                icon: HugeIconsStroke.megaphone01,
                label: 'Sell from my shop\'s story',
                colors: colors,
                onTap: () => Navigator.of(context).push<void>(
                  MaterialPageRoute(
                    builder: (_) => StoreStoryScreen(
                      business: seller,
                      items: [storySaleProduct(widget.product)],
                    ),
                  ),
                ),
              ),
            ),
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: _BuyBar(
              colors: colors,
              quantity: _quantity,
              onMinus: _quantity > 1 ? () => setState(() => _quantity--) : null,
              onPlus: _quantity < 99 && (left == null || _quantity < left)
                  ? () => setState(() => _quantity++)
                  : null,
              label: blocker ?? 'Add to bag · ${total ?? '—'}',
              onAdd: blocker == null && !_adding
                  ? () => _add(unit: unit, unitGhs: unitGhs)
                  : null,
              bottomInset: clearance,
              showQuantity: unavailable == null,
            ),
          ),
        ],
      ),
    );
  }

  void _openOther(BusinessProduct other) {
    if (other.businessProfileId != widget.business.id) return;
    Navigator.of(context).pushReplacement(
      MaterialPageRoute<void>(
        builder: (_) => ShopProductPage(
          business: widget.business,
          product: other,
          detailStyle: widget.detailStyle,
          moreFromShop: widget.moreFromShop,
          returnsToBag: widget.returnsToBag,
        ),
      ),
    );
  }
}

/// What it was, what comes off, and until when.
class _OfferLines extends StatelessWidget {
  const _OfferLines({
    super.key,
    required this.offer,
    required this.was,
    required this.colors,
  });

  final StoreOffer offer;

  /// The price of the chosen size before the offer, when each piece costs
  /// less now.
  final String? was;
  final AzamanColors colors;

  @override
  Widget build(BuildContext context) {
    final before = AzMoney.ghsExact(was);
    final words = [?offer.what, ...offer.asks, ?untilWords(offer.endsAt)];
    return MergeSemantics(
      child: Wrap(
        spacing: AzSpace.sm,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          if (before != null)
            Text(
              before,
              semanticsLabel: 'Before $before',
              style: AzText.body.copyWith(
                color: colors.textSecondary,
                decoration: TextDecoration.lineThrough,
                decorationColor: colors.textSecondary,
              ),
            ),
          Text(
            words.join(', '),
            style: AzText.body.copyWith(
              color: colors.textPrimary,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }
}

// ── Photos ──────────────────────────────────────────────────────────────────

class _Photos extends StatefulWidget {
  const _Photos({
    super.key,
    required this.product,
    required this.side,
    required this.colors,
    required this.unavailable,
  });

  final BusinessProduct product;
  final double side;
  final AzamanColors colors;
  final String? unavailable;

  @override
  State<_Photos> createState() => _PhotosState();
}

class _PhotosState extends State<_Photos> {
  int _page = 0;

  @override
  Widget build(BuildContext context) {
    final colors = widget.colors;
    final urls = [
      for (final u in widget.product.imageUrls)
        if (u.trim().isNotEmpty) u,
    ];
    final empty = ColoredBox(
      color: colors.softSurface,
      child: Center(
        child: Icon(
          HugeIconsStroke.shoppingBag01,
          size: 56,
          color: colors.textTertiary,
        ),
      ),
    );
    final spin = shopCanSpin(urls);
    final Widget stage = urls.isEmpty
        ? empty
        : spin
        ? ShopProductSpin(
            photoUrls: urls,
            productName: widget.product.name,
            fallback: AzamanNetworkImage(
              imageUrl: urls.first,
              fit: BoxFit.cover,
            ),
          )
        : PageView.builder(
            key: const Key('shop-product-gallery'),
            itemCount: urls.length,
            onPageChanged: (i) => setState(() => _page = i),
            itemBuilder: (_, i) => SizedBox.expand(
              child: AzamanNetworkImage(imageUrl: urls[i], fit: BoxFit.cover),
            ),
          );
    return SizedBox(
      height: widget.side,
      width: double.infinity,
      child: Stack(
        fit: StackFit.expand,
        children: [
          ColoredBox(color: colors.softSurface, child: stage),
          if (widget.unavailable != null)
            Positioned(
              left: AzSpace.lg,
              bottom: AzSpace.xxl,
              child: _Pill(
                label: widget.unavailable!,
                fill: colors.background,
                ink: colors.textPrimary,
              ),
            ),
          if (urls.length > 1 && !spin)
            Positioned(
              left: 0,
              right: 0,
              bottom: AzSpace.xxl,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  for (var i = 0; i < urls.length; i++)
                    AnimatedContainer(
                      duration: azReducedMotion(context)
                          ? Duration.zero
                          : const Duration(milliseconds: 180),
                      margin: const EdgeInsets.symmetric(horizontal: 3),
                      width: i == _page ? 18 : 6,
                      height: 6,
                      decoration: BoxDecoration(
                        color: i == _page
                            ? colors.textPrimary
                            : colors.textPrimary.withValues(alpha: 0.28),
                        borderRadius: AzRadius.brPill,
                      ),
                    ),
                ],
              ),
            ),
          if (spin)
            Positioned(
              right: AzSpace.lg,
              bottom: AzSpace.xxl,
              child: _Pill(
                label: '3D · drag to turn',
                fill: colors.background,
                ink: colors.textPrimary,
              ),
            ),
        ],
      ),
    );
  }
}

class _Pill extends StatelessWidget {
  const _Pill({required this.label, required this.fill, required this.ink});

  final String label;
  final Color fill;
  final Color ink;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
    decoration: BoxDecoration(color: fill, borderRadius: AzRadius.brPill),
    child: Text(
      label,
      style: AzText.label.copyWith(color: ink, fontWeight: FontWeight.w700),
    ),
  );
}

// ── Options ─────────────────────────────────────────────────────────────────

class _OptionGroup extends StatelessWidget {
  const _OptionGroup({
    required this.group,
    required this.chosen,
    required this.baseGhs,
    required this.colors,
    required this.onToggle,
  });

  final ProductOptionGroup group;
  final List<String> chosen;
  final String? baseGhs;
  final AzamanColors colors;
  final ValueChanged<ProductOption> onToggle;

  String _extra(ProductOption o) {
    if (baseGhs != null && o.priceDeltaGhsPesewas != null) {
      return o.priceDeltaGhsPesewas == 0
          ? ''
          : ' · ${cediDeltaLabel(o.priceDeltaGhsPesewas!)}';
    }
    if (o.priceDelta == 0) return '';
    return ' · ${o.priceDelta > 0 ? '+' : '−'}${storeUsdcLabel(o.priceDelta.abs())}';
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Row(
        children: [
          Expanded(
            child: Text(
              group.name,
              style: AzText.title.copyWith(color: colors.textPrimary),
            ),
          ),
          Text(
            chosen.isNotEmpty
                ? chosen.join(', ')
                : group.required
                ? 'Required'
                : (group.single ? 'Optional' : 'Up to ${group.maxSelection}'),
            style: AzText.bodyS.copyWith(
              color: chosen.isNotEmpty
                  ? colors.textSecondary
                  : colors.textTertiary,
            ),
          ),
        ],
      ),
      const SizedBox(height: AzSpace.sm),
      Wrap(
        spacing: AzSpace.sm,
        runSpacing: AzSpace.sm,
        children: [
          for (final o in group.options)
            _Chip(
              key: ValueKey('shop-option-${group.name}-${o.name}'),
              label: '${o.name}${_extra(o)}',
              selected: chosen.contains(o.name),
              colors: colors,
              onTap: () => onToggle(o),
            ),
        ],
      ),
    ],
  );
}

class _Chip extends StatelessWidget {
  const _Chip({
    super.key,
    required this.label,
    required this.selected,
    required this.colors,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final AzamanColors colors;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    selected: selected,
    label: label,
    child: GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Container(
        constraints: const BoxConstraints(minHeight: 48, minWidth: 56),
        padding: const EdgeInsets.symmetric(horizontal: AzSpace.lg),
        decoration: BoxDecoration(
          color: selected ? colors.textPrimary : colors.card,
          borderRadius: AzRadius.brMd,
          border: Border.all(
            color: selected ? colors.textPrimary : colors.divider,
            width: selected ? 1.5 : 1,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Text(
              label,
              style: AzText.body.copyWith(
                color: selected ? colors.background : colors.textPrimary,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

// ── Cards and rails ─────────────────────────────────────────────────────────

class _InfoCard extends StatelessWidget {
  const _InfoCard({
    super.key,
    required this.icon,
    required this.title,
    required this.body,
    required this.colors,
  });

  final IconData icon;
  final String title;
  final String body;
  final AzamanColors colors;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(AzSpace.lg),
    decoration: BoxDecoration(color: colors.card, borderRadius: AzRadius.brLg),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: 24, color: colors.textPrimary),
        const SizedBox(width: AzSpace.md),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: AzText.title.copyWith(color: colors.textPrimary),
              ),
              const SizedBox(height: 2),
              Text(
                body,
                style: AzText.bodyS.copyWith(
                  color: colors.textSecondary,
                  height: 1.4,
                ),
              ),
            ],
          ),
        ),
      ],
    ),
  );
}

class _SoldBy extends StatelessWidget {
  const _SoldBy({super.key, required this.business, required this.colors});

  final BusinessProfile business;
  final AzamanColors colors;

  @override
  Widget build(BuildContext context) {
    const size = 48.0;
    final logo = business.logoUrl;
    final initial = business.businessName.trim().isEmpty
        ? '—'
        : business.businessName.trim().characters.first.toUpperCase();
    return Row(
      children: [
        ClipPath(
          clipper: ShapeBorderClipper(
            shape: ContinuousRectangleBorder(
              borderRadius: BorderRadius.circular(size * 0.5),
            ),
          ),
          child: SizedBox(
            width: size,
            height: size,
            child: logo != null && logo.isNotEmpty
                ? AzamanNetworkImage(imageUrl: logo, fit: BoxFit.cover)
                : ColoredBox(
                    color: colors.softSurface,
                    child: Center(
                      child: Text(
                        initial,
                        style: AzText.titleL.copyWith(
                          color: colors.textPrimary,
                        ),
                      ),
                    ),
                  ),
          ),
        ),
        const SizedBox(width: AzSpace.md),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Sold by',
                style: AzText.caption.copyWith(color: colors.textTertiary),
              ),
              Text(
                business.businessName,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AzText.title.copyWith(color: colors.textPrimary),
              ),
            ],
          ),
        ),
        if (business.isTesting)
          TestingTag(ink: colors.textPrimary)
        else if (business.isVerified)
          Icon(HugeIconsSolid.checkmarkBadge01, size: 22, color: colors.accent),
      ],
    );
  }
}

class _Rail extends StatelessWidget {
  const _Rail({
    super.key,
    required this.title,
    required this.products,
    required this.colors,
    required this.onOpen,
  });

  final String title;
  final List<BusinessProduct> products;
  final AzamanColors colors;
  final ValueChanged<BusinessProduct> onOpen;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(title, style: AzText.titleL.copyWith(color: colors.textPrimary)),
      const SizedBox(height: AzSpace.md),
      SizedBox(
        height: 196,
        child: ListView.separated(
          scrollDirection: Axis.horizontal,
          clipBehavior: Clip.none,
          itemCount: products.length,
          separatorBuilder: (_, __) => const SizedBox(width: AzSpace.md),
          itemBuilder: (_, i) {
            final p = products[i];
            final image = p.primaryImage;
            return Semantics(
              button: true,
              label: '${p.name}, ${shopPriceLabel(p)}',
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => onOpen(p),
                child: SizedBox(
                  width: 132,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      ClipRRect(
                        borderRadius: AzRadius.brLg,
                        child: SizedBox(
                          width: 132,
                          height: 132,
                          child: image != null
                              ? AzamanNetworkImage(
                                  imageUrl: image,
                                  fit: BoxFit.cover,
                                )
                              : ColoredBox(
                                  color: colors.softSurface,
                                  child: Icon(
                                    HugeIconsStroke.shoppingBag01,
                                    color: colors.textTertiary,
                                  ),
                                ),
                        ),
                      ),
                      const SizedBox(height: AzSpace.xs),
                      Text(
                        p.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AzText.body.copyWith(
                          color: colors.textPrimary,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      Text(
                        shopPriceLabel(p),
                        style: AzText.bodyS.copyWith(
                          color: colors.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            );
          },
        ),
      ),
    ],
  );
}

// ── Fixed bar and round button ──────────────────────────────────────────────

class _BuyBar extends StatelessWidget {
  const _BuyBar({
    required this.colors,
    required this.quantity,
    required this.onMinus,
    required this.onPlus,
    required this.label,
    required this.onAdd,
    required this.bottomInset,
    required this.showQuantity,
  });

  final AzamanColors colors;
  final int quantity;
  final VoidCallback? onMinus;
  final VoidCallback? onPlus;
  final String label;
  final VoidCallback? onAdd;
  final double bottomInset;
  final bool showQuantity;

  @override
  Widget build(BuildContext context) => Container(
    key: const Key('shop-product-bar'),
    padding: EdgeInsets.fromLTRB(
      AzSpace.lg,
      AzSpace.md,
      AzSpace.lg,
      AzSpace.md + bottomInset,
    ),
    decoration: BoxDecoration(
      color: colors.background,
      border: Border(top: BorderSide(color: colors.divider)),
      boxShadow: const [
        BoxShadow(
          color: Color(0x1A000000),
          blurRadius: 16,
          offset: Offset(0, -4),
        ),
      ],
    ),
    child: Row(
      children: [
        if (showQuantity) ...[
          _Stepper(
            colors: colors,
            quantity: quantity,
            onMinus: onMinus,
            onPlus: onPlus,
          ),
          const SizedBox(width: AzSpace.md),
        ],
        Expanded(
          child: SizedBox(
            child: FilledButton(
              style: FilledButton.styleFrom(
                minimumSize: const Size(48, 52),
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 10,
                ),
              ),
              key: const Key('shop-product-add'),
              onPressed: onAdd == null
                  ? null
                  : () {
                      AzamanHaptics.selection();
                      onAdd!();
                    },
              child: Text(
                label,
                textAlign: TextAlign.center,
                style: AzText.button,
              ),
            ),
          ),
        ),
      ],
    ),
  );
}

class _Stepper extends StatelessWidget {
  const _Stepper({
    required this.colors,
    required this.quantity,
    required this.onMinus,
    required this.onPlus,
  });

  final AzamanColors colors;
  final int quantity;
  final VoidCallback? onMinus;
  final VoidCallback? onPlus;

  Widget _btn(IconData icon, String label, VoidCallback? onTap, Key key) =>
      Semantics(
        button: true,
        label: label,
        enabled: onTap != null,
        child: InkWell(
          key: key,
          customBorder: const CircleBorder(),
          onTap: onTap,
          child: SizedBox(
            width: 48,
            height: 48,
            child: Icon(
              icon,
              size: 20,
              color: onTap == null ? colors.divider : colors.textPrimary,
            ),
          ),
        ),
      );

  @override
  Widget build(BuildContext context) => Container(
    decoration: BoxDecoration(
      color: colors.card,
      borderRadius: AzRadius.brPill,
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        _btn(
          HugeIconsStroke.minusSign,
          'Decrease quantity',
          onMinus,
          const Key('shop-product-minus'),
        ),
        SizedBox(
          width: 28,
          child: Text(
            '$quantity',
            textAlign: TextAlign.center,
            style: AzText.title.copyWith(color: colors.textPrimary),
          ),
        ),
        _btn(
          HugeIconsStroke.plusSign,
          'Increase quantity',
          onPlus,
          const Key('shop-product-plus'),
        ),
      ],
    ),
  );
}

class _RoundButton extends StatelessWidget {
  const _RoundButton({
    super.key,
    required this.icon,
    required this.label,
    required this.onTap,
    required this.colors,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final AzamanColors colors;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: label,
    child: Material(
      color: colors.background,
      elevation: 2,
      shadowColor: const Color(0x33000000),
      shape: const CircleBorder(),
      child: InkWell(
        customBorder: const CircleBorder(),
        onTap: () {
          AzamanHaptics.selection();
          onTap();
        },
        child: SizedBox(
          width: 48,
          height: 48,
          child: Icon(icon, size: 22, color: colors.textPrimary),
        ),
      ),
    ),
  );
}
