import 'dart:async';

import 'package:flutter/material.dart';
import 'package:azaman/marketplace/share/shop_share_button.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hugeicons_pro/hugeicons.dart';

import 'package:azaman/marketplace/shop/product_stock.dart';
import 'package:azaman/models/business_models.dart';
import 'package:azaman/models/product_options.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/marketplace/shop/shop_fit_notes.dart';
import 'package:azaman/theme/az_radius.dart';
import 'package:azaman/theme/az_space.dart';
import 'package:azaman/theme/az_text.dart';
import 'package:azaman/utils/az_money.dart';
import 'package:azaman/utils/azaman_haptics.dart';
import 'package:azaman/widgets/azaman_network_image.dart';
import 'package:azaman/widgets/marketplace/marketplace_dossier_sheet.dart';
import 'package:azaman/widgets/marketplace/marketplace_experience_scope.dart';
import 'package:azaman/widgets/marketplace/retail_dossier_picker.dart';
import 'package:azaman/widgets/marketplace/retail_tray_commit.dart';
import 'package:azaman/marketplace/shop/shop_aisles_screen.dart';
import 'package:azaman/marketplace/shop/shop_shelves.dart';
import 'package:azaman/marketplace/shop/shop_shelf_wall_screen.dart';
import 'package:azaman/widgets/marketplace/restaurant_menu_journey_adapter.dart';
import 'package:azaman/widgets/marketplace/restaurant_commit_surface.dart';
import 'package:azaman/marketplace/experience/marketplace_experience_capabilities.dart';
import 'package:azaman/marketplace/experiences/marketplace_experience_blueprint.dart';
import 'package:azaman/marketplace/menu/menu_document.dart';
import 'package:azaman/marketplace/store_query.dart';
import 'package:azaman/marketplace/experiences/marketplace_tempo.dart';
import 'package:azaman/marketplace/experiences/restaurant/restaurant_experience.dart';
import 'package:azaman/marketplace/experiences/restaurant/restaurant_order_mode.dart';
import 'package:azaman/marketplace/experiences/retail/retail_experience.dart';
import 'package:azaman/widgets/home/home_panel_scope.dart';
import 'package:azaman/widgets/marketplace/hotel_floor_plan_preview.dart';
import 'package:azaman/widgets/marketplace/service_experience_stage.dart';
import 'package:azaman/widgets/marketplace/transit_seat_preview.dart';
import 'package:azaman/widgets/marketplace/transit/journey_thread.dart';

class MarketplaceVerticalExperienceStage extends StatelessWidget {
  final BusinessProfile business;
  final AzamanColors colors;
  final void Function(String route)? onNavigate;
  final VoidCallback? onOpenOrderSheet;
  final VoidCallback? onOpenCatalogView;
  final List<CatalogSection> menuSections;
  final List<BusinessProduct> uncategorisedProducts;
  final void Function(BusinessProduct product)? onOrderProduct;

  /// Opens a product on the shop's own product page. When given, a shelf
  /// product with a known source opens there, whatever its options; the
  /// dossier sheet stays for stages that give no such handler.
  final void Function(BusinessProduct product)? onOpenProduct;
  final void Function(
    BusinessProduct product,
    Map<String, String> selections,
    int quantity,
  )?
  onAddToTray;
  final Map<String, RestaurantDish> restaurantDishesById;
  final String? dineInContext;
  final RestaurantOrderMode orderMode;
  final ValueChanged<RestaurantOrderMode>? onOrderModeChanged;
  final bool dineInAvailable;
  final Map<String, dynamic>? experience;

  const MarketplaceVerticalExperienceStage({
    super.key,
    required this.business,
    required this.colors,
    this.onNavigate,
    this.onOpenOrderSheet,
    this.onOpenCatalogView,
    this.menuSections = const [],
    this.uncategorisedProducts = const [],
    this.onOrderProduct,
    this.onOpenProduct,
    this.onAddToTray,
    this.restaurantDishesById = const {},
    this.dineInContext,
    this.orderMode = RestaurantOrderMode.takeaway,
    this.onOrderModeChanged,
    this.dineInAvailable = true,
    this.experience,
    this.storeQuery = '',
    this.now,
  });

  /// Store-scoped search text (Overhaul 03 §1.3). Supplied by the host from
  /// `marketplaceSearchProvider` while it is in `store` scope; empty when
  /// nothing is typed. Applied as a local sieve to the loaded catalog.
  final String storeQuery;

  /// Clock for menu availability windows; defaults to `DateTime.now()`.
  final DateTime? now;

  bool get _hasMenu =>
      menuSections.isNotEmpty || uncategorisedProducts.isNotEmpty;

  /// Canonical menu (§3.1): one document feeds the flip-book and any list
  /// rendering; the store query filters it before it reaches either.
  MenuDocument menuDocumentAt(DateTime renderNow) => MenuDocument.build(
    sections: menuSections,
    uncategorised: uncategorisedProducts,
    dishesById: restaurantDishesById,
    now: renderNow,
  ).filtered(storeQuery);

  /// Compatibility getter for existing callers/tests. The rendered stage
  /// samples the clock once per build and uses [menuDocumentAt] thereafter.
  MenuDocument get menuDocument => menuDocumentAt(now ?? DateTime.now());

  /// Products that match the store query (identity-preserving when empty).
  List<BusinessProduct> get visibleProducts => storeQuery.trim().isEmpty
      ? business.products
      : business.products
            .where(
              (p) => matchesStoreQuery(
                storeQuery,
                name: p.name,
                description: p.description,
                tags: p.tags,
              ),
            )
            .toList(growable: false);
  MarketplaceExperienceBlueprint get _blueprint =>
      MarketplaceExperienceBlueprint.fromJson(experience, business.category);

  @override
  Widget build(BuildContext context) {
    final blueprint = _blueprint;
    // One clock sample for this render. Availability decisions must not move
    // between menu/header reads during the same build.
    final renderNow = now ?? DateTime.now();
    final profile = MarketplaceExperienceCatalog.fromCategory(
      business.category,
    );
    late final Widget stage;
    switch (blueprint.preset) {
      case 'DINING_JOURNEY':
        stage = _hasMenu && (onAddToTray != null || onOrderProduct != null)
            ? _restaurantStage(blueprint, renderNow)
            : _bookCtaCard(
                icon: HugeIconsStroke.restaurantTable,
                title: 'Reserve a Table',
                subtitle:
                    'Request a dine-in reservation — the business will confirm or counter-propose a time.',
                buttonLabel: 'Request Reservation',
                onTap: onOpenOrderSheet,
                blueprint: blueprint,
              );
        break;
      case 'SHOP_FLOOR':
        stage = _retailStage(context, blueprint);
        break;
      case 'BUILDING_WALK':
        stage = _hotelStage(blueprint);
        break;
      case 'TRAVEL_JOURNEY':
        stage = _transitStage(blueprint);
        break;
      case 'SERVICE_JOURNEY':
        stage = ServiceExperienceStage(
          business: business,
          colors: colors,
          offerings: business.products,
          blueprint: blueprint,
          onContinue: onOpenOrderSheet ?? onOpenCatalogView,
          onOpenCatalog: onOpenCatalogView,
        );
        break;
      default:
        stage = _legacyStage(context, profile, renderNow);
        break;
    }
    return MarketplaceExperienceScope(
      blueprint: blueprint,
      colors: colors,
      child: AnimatedSwitcher(
        duration: MarketplaceTempo.standard(context, blueprint.motionTempo),
        switchInCurve: MarketplaceTempo.enterCurve(blueprint.motionTempo),
        switchOutCurve: MarketplaceTempo.exitCurve(blueprint.motionTempo),
        child: KeyedSubtree(
          key: ValueKey('${blueprint.preset}:${blueprint.motionTempo}'),
          child: stage,
        ),
      ),
    );
  }

  Widget _legacyStage(
    BuildContext context,
    MarketplaceExperienceProfile profile,
    DateTime renderNow,
  ) {
    if (profile.supports(MarketplaceExperienceCapability.menuFlipbook)) {
      if (_hasMenu && (onAddToTray != null || onOrderProduct != null)) {
        return _restaurantStage(_blueprint, renderNow);
      }
      if (profile.supports(MarketplaceExperienceCapability.reservation)) {
        return _bookCtaCard(
          icon: HugeIconsStroke.restaurantTable,
          title: 'Reserve a Table',
          subtitle:
              'Request a dine-in reservation — the business will confirm or counter-propose a time.',
          buttonLabel: 'Request Reservation',
          onTap: onOpenOrderSheet,
          blueprint: _blueprint,
        );
      }
    }
    if (profile.supports(MarketplaceExperienceCapability.retailCollection)) {
      return _retailStage(context, _blueprint);
    }
    if (profile.supports(MarketplaceExperienceCapability.hotelFloorMap)) {
      return _hotelStage(_blueprint);
    }
    if (profile.supports(MarketplaceExperienceCapability.transitSeatMap)) {
      return _transitStage(_blueprint);
    }
    return ServiceExperienceStage(
      business: business,
      colors: colors,
      offerings: business.products,
      blueprint: _blueprint,
      onContinue: onOpenOrderSheet ?? onOpenCatalogView,
      onOpenCatalog: onOpenCatalogView,
    );
  }

  Widget _stageHeader(
    MarketplaceExperienceBlueprint blueprint, {
    required String title,
  }) {
    if (!blueprint.showNavigationContext) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 10),
      child: Row(
        children: [
          Container(
            width: 34,
            height: 34,
            decoration: BoxDecoration(
              color: colors.accentSurface,
              borderRadius: BorderRadius.circular(AzRadius.md),
            ),
            child: Icon(
              _navigationGlyph(blueprint.navigationMode),
              size: 18,
              color: colors.accent,
            ),
          ),
          const SizedBox(width: AzSpace.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: AzText.titleL.copyWith(color: colors.textPrimary),
                ),
                const SizedBox(height: AzSpace.xxs),
                Text(
                  blueprint.navigationLabel,
                  style: AzText.caption.copyWith(color: colors.textTertiary),
                ),
              ],
            ),
          ),
          Text(
            blueprint.detailLabel,
            style: AzText.caption.copyWith(color: colors.textTertiary),
          ),
        ],
      ),
    );
  }

  /// Per-navigation-mode glyph. Names verified in-repo (see the icon table in
  /// TASK-008 Step 5b); all four exist in `hugeicons_pro`.
  IconData _navigationGlyph(MarketplaceNavigationMode mode) {
    switch (mode) {
      case MarketplaceNavigationMode.contextual:
        return HugeIconsSolid.flash;
      case MarketplaceNavigationMode.floorTraverse:
        return HugeIconsSolid.bank;
      case MarketplaceNavigationMode.aisleTraverse:
        return HugeIconsSolid.store01;
      case MarketplaceNavigationMode.journeyTimeline:
        return HugeIconsSolid.arrowDataTransferHorizontal;
    }
  }

  Widget _restaurantStage(
    MarketplaceExperienceBlueprint blueprint,
    DateTime renderNow,
  ) {
    return RestaurantCommitSurface(
      style: blueprint.commitStyle,
      motionTempo: blueprint.motionTempo,
      childBuilder: (onCommit) => RestaurantMenuJourneyAdapter(
        document: menuDocumentAt(renderNow),
        businessName: business.businessName,
        sections: menuSections,
        uncategorisedProducts: uncategorisedProducts,
        dishesById: restaurantDishesById,
        colors: colors,
        onAddToTray: (product, selections, quantity) {
          // Presentation only (TASK-013 financial-consistency
          // correction): resolve the SAME canonical effective unit price
          // the cart mutation uses, so the rip never contradicts the
          // build/detail price. Financial authority stays in the
          // business layer; an unknown price renders an explicit
          // unavailable state, never a 0.00 substitute.
          final dish = restaurantDishesById[product.id];
          final effectiveUnit = dish == null
              ? product.knownPriceUsdc
              : restaurantEffectiveUnitPrice(
                  dish: dish,
                  fallbackPrice: product.priceUsdc,
                  selections: selections,
                );
          unawaited(
            onCommit(
              () {
                if (onAddToTray != null) {
                  onAddToTray!.call(product, selections, quantity);
                } else {
                  onOrderProduct?.call(product);
                }
              },
              label: product.name,
              subtitle: effectiveUnit == null
                  ? 'Price unavailable'
                  : '$quantity × ${effectiveUnit.toStringAsFixed(2)} USDC',
            ),
          );
        },
        showGallery: blueprint.showGallery,
        showSpecifications: blueprint.showSpecifications,
        showOptions: blueprint.showOptions,
        showQuantity: blueprint.showQuantity,
        dineInContext: blueprint.customerContext.enabled ? dineInContext : null,
        orderMode: orderMode,
        onOrderModeChanged: onOrderModeChanged,
        dineInAvailable: dineInAvailable,
        detailPresentation: blueprint.detailPresentation,
      ),
    );
  }

  Widget _retailStage(
    BuildContext context,
    MarketplaceExperienceBlueprint blueprint,
  ) {
    if (business.products.isEmpty) {
      return _bookCtaCard(
        icon: HugeIconsStroke.shoppingBag01,
        title: 'Shop the Catalog',
        subtitle: 'Explore the shop for available products.',
        buttonLabel: 'Shop Now',
        onTap: onOpenCatalogView,
        blueprint: blueprint,
      );
    }
    final products = visibleProducts
        .take(6)
        .map(_retailOf)
        .toList(growable: false);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // One shelf per catalogue section, in the merchant's order, the
        // featured one first (GET /storefront/:id/shelves). Until they load,
        // or if they cannot, the single shelf from the store read.
        Consumer(
          builder: (context, ref, _) {
            final style = _shelfStyle(ref.watch(themeProvider));
            final shelves = ref
                .watch(shopShelvesProvider(business.id))
                .valueOrNull;
            if (onOpenProduct != null && storeQuery.trim().isEmpty) {
              final curated =
                  shelves?.where((s) => s.products.isNotEmpty).toList() ??
                  const <ShopShelf>[];
              final rows = curated.isNotEmpty
                  ? curated
                  : [
                      for (final section in menuSections)
                        if (section.products.isNotEmpty)
                          ShopShelf(
                            id: section.id,
                            name: section.name,
                            featured: false,
                            productCount: section.products.length,
                            products: section.products,
                          ),
                      if (uncategorisedProducts.isNotEmpty ||
                          menuSections.isEmpty)
                        ShopShelf(
                          id: null,
                          name: menuSections.isEmpty ? 'Shelf' : 'More',
                          featured: false,
                          productCount: menuSections.isEmpty
                              ? business.products.length
                              : uncategorisedProducts.length,
                          products: menuSections.isEmpty
                              ? business.products
                              : uncategorisedProducts,
                        ),
                    ];
              if (rows.isNotEmpty) {
                return _StoreRack(
                  key: ValueKey(business.id),
                  rows: rows,
                  colors: colors,
                  onBrowse: curated.isEmpty
                      ? onOpenCatalogView
                      : () => Navigator.of(context).push(
                          MaterialPageRoute<void>(
                            builder: (_) => ShopAislesScreen(
                              business: business,
                              businessProfileId: business.id,
                              businessName: business.businessName,
                              isTesting: business.isTesting,
                              retailOf: _retailOf,
                            ),
                          ),
                        ),
                  onWall: curated.isEmpty
                      ? null
                      : (row) => Navigator.of(context).push(
                          MaterialPageRoute<void>(
                            builder: (_) => ShopShelfWallScreen(
                              business: business,
                              businessProfileId: business.id,
                              businessName: business.businessName,
                              isTesting: business.isTesting,
                              shelfKey: row.wallKey,
                              title: row.name,
                              retailOf: _retailOf,
                            ),
                          ),
                        ),
                  onOpen: onOpenProduct!,
                  business: business,
                );
              }
            }
            if (shelves == null ||
                shelves.isEmpty ||
                storeQuery.trim().isNotEmpty) {
              return RetailCollectionBox(
                inset: 16,
                style: style,
                collection: RetailCollection(
                  id: 'marketplace-${business.bizId}',
                  title: 'Shelf',
                  products: products,
                ),
                // No lift-to-commit here: the shelf sits in a scrolling
                // page, and a card's vertical drag would take the page's
                // scroll. Tap adds; hold opens the quick look.
                onProductTap: (product) =>
                    _tapRetail(context, ref, blueprint, product),
                onProductLongPress: (product) =>
                    _openRetailProduct(context, blueprint, product),
              );
            }
            final sources = {
              for (final shelf in shelves)
                for (final p in shelf.products) p.id: p,
            };
            return Column(
              key: const Key('shop-shelves'),
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // The whole shop, aisle by aisle, with the tote to pull
                // products into.
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, AzSpace.md),
                  child: SizedBox(
                    width: double.infinity,
                    child: FilledButton.tonalIcon(
                      key: const Key('shop-walk-aisles'),
                      style: FilledButton.styleFrom(
                        minimumSize: const Size(48, 48),
                      ),
                      onPressed: () => Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => ShopAislesScreen(
                            business: business,
                            businessProfileId: business.id,
                            businessName: business.businessName,
                            isTesting: business.isTesting,
                            retailOf: _retailOf,
                          ),
                        ),
                      ),
                      icon: const Icon(HugeIconsStroke.shoppingBag01, size: 18),
                      label: Text(
                        shelves.length == 1
                            ? 'Walk the shelves'
                            : 'Walk the ${shelves.length} aisles',
                      ),
                    ),
                  ),
                ),
                for (final shelf in shelves)
                  Padding(
                    padding: const EdgeInsets.only(bottom: AzSpace.lg),
                    child: RetailCollectionBox(
                      key: Key('shop-shelf-${shelf.wallKey}'),
                      inset: 16,
                      style: style,
                      featured: shelf.featured,
                      totalCount: shelf.productCount,
                      collection: RetailCollection(
                        id: 'shelf-${shelf.wallKey}',
                        title: shelf.name,
                        products: shelf.products
                            .map(_retailOf)
                            .toList(growable: false),
                      ),
                      onProductTap: (product) => _tapRetail(
                        context,
                        ref,
                        blueprint,
                        product,
                        source: sources[product.id],
                      ),
                      onProductLongPress: (product) => _openRetailProduct(
                        context,
                        blueprint,
                        product,
                        source: sources[product.id],
                      ),
                      onSeeAll: shelf.productCount > 6
                          ? () => Navigator.of(context).push(
                              MaterialPageRoute<void>(
                                builder: (_) => ShopShelfWallScreen(
                                  business: business,
                                  businessProfileId: business.id,
                                  businessName: business.businessName,
                                  isTesting: business.isTesting,
                                  shelfKey: shelf.wallKey,
                                  title: shelf.name,
                                  retailOf: _retailOf,
                                ),
                              ),
                            )
                          : null,
                    ),
                  ),
              ],
            );
          },
        ),
        // No second way to the catalogue here: the store page's own
        // "Open the full products" row below goes to the same screen.
      ],
    );
  }

  /// A store product as a shelf card shows it.
  static RetailProduct _retailOf(BusinessProduct product) {
    // The shelf SHOWS the server's figure, cedi first: the merchant's
    // exact GHS price when there is one, else the product's USDC
    // price. Neither (or zero) → "Price unavailable", never 0. The
    // tray is a USDC cart, so the USDC price travels separately and
    // is the only figure that ever enters it.
    final ghs = product.priceGhs;
    final ghsValue = ghs != null ? double.tryParse(ghs) : null;
    final hasGhs = ghsValue != null && ghsValue > 0;
    final usdc = product.knownPriceUsdc;
    return RetailProduct(
      id: product.id,
      name: product.name,
      description: product.description,
      price: hasGhs ? ghsValue : usdc,
      currency: hasGhs ? 'GHS' : (usdc != null ? 'USDC' : null),
      priceUsdc: usdc,
      priceGhs: hasGhs ? ghs : null,
      imageUrls: product.imageUrls,
      tags: product.tags,
      variants: retailSwatchVariants(product),
      available: product.isActive,
      // Sold out (shown, not addable) or low ("Only 2 left"), as the
      // shop's own stock setting decided on the server.
      stock: product.stock,
      cutoutUrl: product.cutoutUrl,
    );
  }

  /// The shelf on the store page's lower area: tiles a lifted tone of the
  /// lower fill (so products read as objects on the shelf in dark mode too),
  /// and a ledge under the row.
  static RetailShelfStyle _shelfStyle(ThemeProvider theme) {
    final dark = theme.colors.isDark;
    final fill = homeLowerFill(dark, theme.cardVariant);
    return dark
        ? RetailShelfStyle(
            tile: Color.alphaBlend(const Color(0x24FFFFFF), fill),
            imageWell: Color.alphaBlend(const Color(0x14FFFFFF), fill),
            ledge: Color.alphaBlend(const Color(0x38FFFFFF), fill),
          )
        : RetailShelfStyle(
            tile: Colors.white,
            imageWell: Color.alphaBlend(const Color(0x2EFFFFFF), fill),
            ledge: Color.alphaBlend(const Color(0x99FFFFFF), fill),
          );
  }

  BusinessProduct? _sourceOf(RetailProduct product) =>
      business.products.where((p) => p.id == product.id).firstOrNull;

  /// A product with choices the swatches cannot price (a size that costs
  /// more, a required add-on) opens the store's order sheet, which prices
  /// every option — never a bag line at the wrong price. Everything else
  /// opens its dossier.
  void _openRetailProduct(
    BuildContext context,
    MarketplaceExperienceBlueprint blueprint,
    RetailProduct product, {
    BusinessProduct? source,
  }) {
    source ??= _sourceOf(product);
    if (source != null && onOpenProduct != null) {
      AzamanHaptics.selection();
      onOpenProduct!(source);
      return;
    }
    if (source != null &&
        !retailSwatchesCoverOptions(source) &&
        onOrderProduct != null) {
      AzamanHaptics.selection();
      onOrderProduct!(source);
      return;
    }
    _openRetailDetail(context, blueprint, product);
  }

  /// Tap on a shelf card: a product with nothing to choose goes straight in
  /// the bag; one with colours, sizes or priced options opens the quick look
  /// to choose. A sold-out or unpriced product opens the quick look, which
  /// says why it cannot be added.
  Future<void> _tapRetail(
    BuildContext context,
    WidgetRef ref,
    MarketplaceExperienceBlueprint blueprint,
    RetailProduct product, {
    BusinessProduct? source,
  }) async {
    source ??= _sourceOf(product);
    final plain =
        product.variants.isEmpty &&
        (source == null ||
            (source.optionGroups.isEmpty &&
                retailSwatchesCoverOptions(source)));
    if (!plain || !product.canEnterTray) {
      _openRetailProduct(context, blueprint, product, source: source);
      return;
    }
    AzamanHaptics.selection();
    final added = await retailCommitToTray(
      context,
      ref,
      businessProfileId: business.id,
      businessName: business.businessName,
      isTesting: business.isTesting,
      product: product,
    );
    if (added && context.mounted) {
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        SnackBar(
          content: Text('${product.name} is in your bag'),
          duration: const Duration(seconds: 2),
        ),
      );
    }
  }

  /// `morph` keeps the shipped behaviour (tap -> full catalog). Every other
  /// presentation opens the shared dossier sheet, so a tap on a product now
  /// actually shows the product.
  void _openRetailDetail(
    BuildContext context,
    MarketplaceExperienceBlueprint blueprint,
    RetailProduct product,
  ) {
    AzamanHaptics.selection();
    if (blueprint.detailPresentation == MarketplaceDetailPresentation.morph) {
      onOpenCatalogView?.call();
      return;
    }
    showMarketplaceDossierSheet(
      context,
      presentation: blueprint.detailPresentation,
      title: product.name,
      colors: colors,
      tempo: blueprint.motionTempo,
      content: (_) => _productDossierContent(product),
      footer: SizedBox(
        width: double.infinity,
        child: FilledButton.icon(
          onPressed: onOpenCatalogView == null
              ? null
              : () {
                  Navigator.of(context).pop();
                  onOpenCatalogView!();
                },
          icon: const Icon(HugeIconsStroke.arrowRight02),
          label: const Text('Open full catalog'),
        ),
      ),
    );
  }

  /// The minimal `productDossier` body. TASK-012 upgrades this with swatch
  /// variants and a quantity row; the scaffold itself does not change.
  Widget _productDossierContent(RetailProduct product) {
    final price = product.price;
    final isGhs = (product.currency ?? '').toUpperCase() == 'GHS';
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (product.imageUrls.isNotEmpty) ...[
          ClipRRect(
            borderRadius: BorderRadius.circular(AzRadius.lg),
            child: AspectRatio(
              aspectRatio: 16 / 9,
              child: AzamanNetworkImage(
                imageUrl: product.imageUrls.first,
                fit: BoxFit.cover,
              ),
            ),
          ),
          const SizedBox(height: AzSpace.lg),
        ],
        if (price != null) ...[
          Text(
            isGhs ? AzMoney.ghs(price) : AzMoney.usdc(price),
            style: AzText.money(colors.textPrimary, size: AzText.sizeTitleXl),
          ),
          const SizedBox(height: AzSpace.sm),
        ] else ...[
          Text(
            'Price unavailable',
            style: AzText.body.copyWith(color: colors.textSecondary),
          ),
          const SizedBox(height: AzSpace.sm),
        ],
        if (product.description != null && product.description!.isNotEmpty)
          Text(
            product.description!,
            style: AzText.body.copyWith(color: colors.textSecondary),
          ),
        const SizedBox(height: AzSpace.md),
        Wrap(
          spacing: AzSpace.xs,
          runSpacing: AzSpace.xs,
          children: [
            _statusPill(product),
            for (final tag in product.tags.take(3)) _tagPill(tag),
          ],
        ),
        RetailDossierPicker(
          product: product,
          businessProfileId: business.id,
          businessName: business.businessName,
          isTesting: business.isTesting,
        ),
      ],
    );
  }

  Widget _statusPill(RetailProduct product) {
    // Stock first ("Only 2 left", "Sold out", "Back 20 Dec"); a product the
    // shop does not count says only whether it can be ordered.
    final note = product.stock.shelfNote;
    final available = product.available && !product.stock.soldOut;
    if (product.stock.state == StockState.low) {
      return StockNote(stock: product.stock, quietColor: colors.textSecondary);
    }
    return Container(
      padding: AzSpace.tag,
      decoration: BoxDecoration(
        color: available ? colors.accentSurface : colors.softSurface,
        borderRadius: AzRadius.brPill,
      ),
      child: Text(
        note ?? (available ? 'Available' : 'Unavailable'),
        style: AzText.label.copyWith(
          color: available ? colors.accent : colors.textTertiary,
        ),
      ),
    );
  }

  Widget _tagPill(String tag) {
    return Container(
      padding: AzSpace.tag,
      decoration: BoxDecoration(
        color: colors.softSurface,
        borderRadius: AzRadius.brPill,
      ),
      child: Text(
        tag,
        style: AzText.caption.copyWith(color: colors.textSecondary),
      ),
    );
  }

  Widget _hotelStage(MarketplaceExperienceBlueprint blueprint) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (blueprint.showNavigationContext)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 10),
            child: Text(
              blueprint.navigationLabel,
              style: TextStyle(
                color: colors.textTertiary,
                fontSize: 11,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        HotelFloorPlanPreview(
          bizId: business.bizId,
          colors: colors,
          onRoom: (room) => onNavigate?.call(
            Uri(
              path: '/business-market/${business.bizId}/hotel-booking',
              queryParameters: {'roomId': room.id},
            ).toString(),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
          child: SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              onPressed: onNavigate == null
                  ? null
                  : () => onNavigate!.call(
                      '/business-market/${business.bizId}/hotel-booking',
                    ),
              icon: const Icon(HugeIconsStroke.hotel01),
              label: const Text('Continue to rooms'),
            ),
          ),
        ),
      ],
    );
  }

  Widget _transitStage(MarketplaceExperienceBlueprint blueprint) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _stageHeader(blueprint, title: 'Choose your ride'),
        JourneyThread(
          model: JourneyThreadModel.searching(
            operatorName: business.businessName,
          ),
        ),
        TransitSeatPreview(
          businessProfileId: business.id,
          colors: colors,
          onOpenTrips: () =>
              // The trip list filters by businessProfileId (the UUID), not
              // the public BIZ code the hotel routes use.
              onNavigate?.call('/business-market/${business.id}/transit'),
        ),
      ],
    );
  }

  IconData _commitIcon(MarketplaceExperienceBlueprint blueprint) {
    switch (blueprint.commitStyle) {
      case MarketplaceCommitStyle.paperRip:
        return HugeIconsStroke.invoice01;
      case MarketplaceCommitStyle.liftIntoTray:
        return HugeIconsStroke.shoppingBag01;
      case MarketplaceCommitStyle.material:
        return HugeIconsStroke.arrowRight02;
    }
  }

  Widget _bookCtaCard({
    required IconData icon,
    required String title,
    required String subtitle,
    required String buttonLabel,
    required VoidCallback? onTap,
    required MarketplaceExperienceBlueprint blueprint,
  }) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              padding: const EdgeInsets.all(18),
              decoration: BoxDecoration(
                color: colors.accentSurface,
                shape: BoxShape.circle,
              ),
              child: Icon(icon, size: 40, color: colors.accent),
            ),
            const SizedBox(height: 18),
            Text(
              title,
              style: TextStyle(
                color: colors.textPrimary,
                fontSize: 17,
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              subtitle,
              textAlign: TextAlign.center,
              style: TextStyle(color: colors.textSecondary, fontSize: 13),
            ),
            const SizedBox(height: 20),
            ElevatedButton.icon(
              style: ElevatedButton.styleFrom(
                backgroundColor: colors.accent,
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
                padding: const EdgeInsets.symmetric(
                  horizontal: 24,
                  vertical: 14,
                ),
              ),
              onPressed: onTap,
              icon: Icon(_commitIcon(blueprint)),
              label: Text(
                buttonLabel,
                style: const TextStyle(
                  fontWeight: FontWeight.w700,
                  fontSize: 14,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The product's required, flat-priced variant groups as swatch groups
/// (`{Size: [S, M, L]}`) for the shelf's dossier. Groups whose options change
/// the price, and optional add-ons, are left out — see
/// [retailSwatchesCoverOptions].
Map<String, dynamic> retailSwatchVariants(BusinessProduct product) {
  final out = <String, dynamic>{};
  for (final group in product.optionGroups) {
    if (!group.isVariant || !group.required || group.options.isEmpty) continue;
    if (group.options.any(_changesPrice)) continue;
    out[group.name] = [for (final o in group.options) o.name];
  }
  return out;
}

/// Whether the shelf's swatches can take every choice this product needs at
/// its base price: each required group is a flat-priced variant group.
/// Optional add-ons are simply not offered on the shelf.
bool retailSwatchesCoverOptions(BusinessProduct product) {
  for (final group in product.optionGroups) {
    if (!group.required) continue;
    if (!group.isVariant) return false;
    if (group.options.any(_changesPrice)) return false;
  }
  return true;
}

/// An option that changes the price, in either currency.
bool _changesPrice(ProductOption o) =>
    o.priceDelta != 0 || (o.priceDeltaGhsPesewas ?? 0) != 0;

class _StoreRack extends StatefulWidget {
  const _StoreRack({
    super.key,
    required this.rows,
    required this.colors,
    required this.onOpen,
    required this.business,
    required this.onBrowse,
    required this.onWall,
  });
  final List<ShopShelf> rows;
  final AzamanColors colors;
  final BusinessProfile business;
  final ValueChanged<BusinessProduct> onOpen;
  final VoidCallback? onBrowse;
  final ValueChanged<ShopShelf>? onWall;
  @override
  State<_StoreRack> createState() => _StoreRackState();
}

class _StoreRackState extends State<_StoreRack> {
  String? selected;
  @override
  Widget build(BuildContext context) {
    final rows = widget.rows;
    final colors = widget.colors;
    final row =
        rows.where((r) => r.wallKey == selected).firstOrNull ?? rows.first;
    return Column(
      key: const Key('shop-shelves'),
      children: [
        ShopSizeMatches(
          business: widget.business,
          products: rows.expand((r) => r.products),
          onOpen: widget.onOpen,
        ),
        Row(
          children: [
            Expanded(
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Row(
                  children: [
                    for (final entry in rows)
                      Padding(
                        padding: const EdgeInsets.only(right: 6),
                        child: Semantics(
                          selected: entry == row,
                          child: TextButton(
                            style: TextButton.styleFrom(
                              minimumSize: const Size(48, 48),
                              backgroundColor: entry == row
                                  ? colors.textPrimary
                                  : Colors.transparent,
                              foregroundColor: entry == row
                                  ? colors.background
                                  : colors.textSecondary,
                            ),
                            onPressed: () =>
                                setState(() => selected = entry.wallKey),
                            child: Text(entry.name),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
            if (widget.onBrowse != null)
              IconButton(
                key: const Key('shop-walk-aisles'),
                constraints: const BoxConstraints.tightFor(
                  width: 48,
                  height: 48,
                ),
                tooltip: widget.onWall == null
                    ? 'Full catalogue'
                    : 'Walk the aisles',
                onPressed: widget.onBrowse,
                icon: Icon(HugeIconsStroke.store01, color: colors.textPrimary),
              ),
          ],
        ),
        const SizedBox(height: 8),
        RetailCollectionBox(
          key: Key('shop-shelf-${row.wallKey}'),
          showcase: true,
          shareButton: (p) => ShopShareButton(
            business: widget.business,
            product: row.products.firstWhere((item) => item.id == p.id),
          ),
          maxProducts: row.products.length,
          collection: RetailCollection(
            id: row.wallKey,
            title: row.name,
            products: row.products
                .map(MarketplaceVerticalExperienceStage._retailOf)
                .toList(),
          ),
          onProductTap: (p) =>
              widget.onOpen(row.products.firstWhere((item) => item.id == p.id)),
        ),
        if (widget.onWall != null && row.productCount > row.products.length)
          TextButton(
            style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
            onPressed: () => widget.onWall!(row),
            child: Text('See all ${row.productCount} in ${row.name}'),
          ),
      ],
    );
  }
}
