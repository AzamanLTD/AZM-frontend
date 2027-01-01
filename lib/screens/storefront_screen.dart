// =============================================================================
// Storefront Screen — Customer-facing
//
// Displays a business's published storefront to customers using the SDUI
// renderer. Fires storefront_view on load and wraps all widgets with
// visibility + interaction tracking.
//
// Phase 4: Now includes a "Browse & Order" section below the SDUI storefront
// that shows the business's product catalog with direct ordering via the
// existing TicketCreateSheet escrow flow.
//
// Used from:
//   - Marketplace search results → tap business → storefront tab
//   - Deep links → /storefront/:businessProfileId
//   - QR code scan → storefront
//   - Storefront Discovery screen → tap a card
// =============================================================================

import 'package:azaman/storefront/widgets/store_entry.dart';
import 'package:azaman/storefront/widgets/business_welcome.dart'
    show OpeningStore;
import 'package:azaman/widgets/marketplace/store_bag_route.dart';
import 'package:azaman/marketplace/shop/product_stock.dart';
import 'package:azaman/models/business_models.dart' show BusinessProduct;
import 'package:azaman/widgets/marketplace/product_options_sheet.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:share_plus/share_plus.dart';

import '../storefront/providers/storefront_provider.dart';
import 'marketplace/business_profile_screen.dart';
import '../storefront/core/storefront_renderer.dart';
import '../storefront/services/storefront_tracking_service.dart';
import '../storefront/core/collection_products.dart';
import '../storefront/core/scroll_to_products_notification.dart';
import '../storefront/widgets/storefront_skeleton.dart';
import '../providers/theme_provider.dart';
import '../utils/azaman_haptics.dart';
import '../providers/cart_provider.dart';
import '../widgets/floating_cart_bar.dart';
import '../widgets/marketplace/restaurant_tray_rail.dart';
import '../widgets/marketplace/testing_tag.dart';
import 'marketplace/cart_screen.dart';

import 'package:azaman/utils/plain_error.dart';
import 'package:azaman/marketplace/store_price.dart'
    show cediPesewas, storeUsdcPriceOf;
import 'package:azaman/widgets/nav_transitions.dart';
import 'package:azaman/widgets/azaman_network_image.dart';
import 'package:azaman/widgets/az_pull_to_refresh.dart';
import 'package:azaman/router/pending_deep_link.dart';
import 'package:hugeicons_pro/hugeicons.dart';

String? _cartPreset(String? category) =>
    switch (category?.trim().toUpperCase()) {
      'RETAIL' || 'TECHNOLOGY' => 'SHOP_FLOOR',
      'FOOD_BEVERAGE' || 'RESTAURANT' => 'DINING_JOURNEY',
      _ => null,
    };

class StorefrontScreen extends ConsumerStatefulWidget {
  final String businessProfileId;
  final String? businessName;

  final bool external;
  final bool sectionsOnly;
  const StorefrontScreen({
    this.external = false,
    this.sectionsOnly = false,
    super.key,
    required this.businessProfileId,
    this.businessName,
  });

  @override
  ConsumerState<StorefrontScreen> createState() => _StorefrontScreenState();
}

class _StorefrontScreenState extends ConsumerState<StorefrontScreen> {
  bool _viewTracked = false;
  final ScrollController _scrollCtrl = ScrollController();
  final GlobalKey _productsKey = GlobalKey();

  @override
  void initState() {
    super.initState();
    // Fire storefront_view event on screen load (fire-and-forget)
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_viewTracked) {
        StorefrontTrackingService.instance.trackEvent(
          widget.businessProfileId,
          'storefront_view',
          {'source': 'flutter_app'},
        );
        _viewTracked = true;
      }
    });
  }

  @override
  void dispose() {
    _scrollCtrl.dispose();
    super.dispose();
  }

  void _shareStorefront() {
    StorefrontTrackingService.instance.trackEvent(
      widget.businessProfileId,
      'share_click',
      {'widgetType': 'app_bar'},
    );
    final shareUrl = '$kAzamanLinkBase/storefront/${widget.businessProfileId}';
    SharePlus.instance.share(
      ShareParams(
        text:
            'Check out ${widget.businessName ?? 'this business'} on AZAMAN! $shareUrl',
        subject: '${widget.businessName ?? 'Storefront'} on AZAMAN',
      ),
    );
  }

  Future<void> _addToCart(Map<String, dynamic> product) async {
    StorefrontTrackingService.instance.trackEvent(
      widget.businessProfileId,
      'cta_click',
      {'ctaType': 'add_to_cart', 'productId': product['id']},
    );

    final price = _parsePriceGhs(product['priceGhs']);
    final legacy = storeUsdcPriceOf(product['priceUsdc']);
    if (widget.external ? (cediPesewas(price) ?? 0) <= 0 : legacy == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            !widget.external
                ? 'Price unavailable'
                : 'This item needs a confirmed cedi price before you can order.',
          ),
        ),
      );
      return;
    }
    final bizName = widget.businessName ?? 'Business';
    final bizId = widget.businessProfileId;
    final stock = ProductStock.fromJson(product);
    ProductChoice? choice;
    final counted = stock.choices;
    if (counted != null && !stock.soldOut) {
      final item = BusinessProduct.fromJson({
        ...product,
        'businessProfileId': bizId,
      });
      if (!item.hasOptions) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Options unavailable. Please refresh the shop.'),
          ),
        );
        return;
      }
      choice = await ProductOptionsSheet.show(context, product: item);
      if (!mounted || choice == null || bizId != widget.businessProfileId) {
        return;
      }
      if (!counted.limits.containsKey(choice.variants[counted.group]) ||
          (widget.external
              ? (cediPesewas(choice.unitPriceGhs) ?? 0) <= 0
              : choice.unitPrice == null)) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('This option is unavailable.')),
        );
        return;
      }
    }
    final cart = ref.read(cartProvider);
    final left = cart.remainingStock(
      bizId,
      product['id'] as String,
      stock.left,
      counted,
      choice?.variants ?? const {},
    );
    if (stock.soldOut || (left != null && left < (choice?.quantity ?? 1))) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            stock.soldOut
                ? 'Sold out'
                : 'All available units are already in your bag.',
          ),
        ),
      );
      return;
    }

    if (cart.businessProfileId != null &&
        cart.businessProfileId != bizId &&
        cart.items.isNotEmpty) {
      showDialog(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Start new cart?'),
          content: Text(
            'Your cart has items from ${cart.businessName ?? 'another business'}. '
            'Starting a new cart will remove those items.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Keep current cart'),
            ),
            FilledButton(
              onPressed: () {
                Navigator.pop(ctx);
                ref
                    .read(cartProvider.notifier)
                    .startNewCart(
                      businessProfileId: bizId,
                      businessName: bizName,
                    );
                _doAddToCart(product, choice);
              },
              child: const Text('Start new cart'),
            ),
          ],
        ),
      );
      return;
    }

    _doAddToCart(product, choice);
  }

  void _doAddToCart(Map<String, dynamic> product, ProductChoice? choice) {
    final bizName = widget.businessName ?? 'Business';
    final bizId = widget.businessProfileId;
    final imageUrls = (product['imageUrls'] as List?)?.cast<String>() ?? [];

    final store = ref.read(storefrontRenderProvider(bizId)).valueOrNull;
    final added = ref
        .read(cartProvider.notifier)
        .addItem(
          businessProfileId: bizId,
          businessName: bizName,
          productId: product['id'] as String,
          experiencePreset: _cartPreset(store?.business.category),
          stockLimit: ProductStock.fromJson(product).left,
          stockChoices: ProductStock.fromJson(product).choices,
          variants: choice?.variants ?? const {},
          quantity: choice?.quantity ?? 1,
          name: product['name'] as String? ?? 'Product',
          unitPrice: widget.external
              ? null
              : choice?.unitPrice ?? storeUsdcPriceOf(product['priceUsdc']),
          unitPriceGhs: widget.external
              ? choice?.unitPriceGhs ?? _parsePriceGhs(product['priceGhs'])
              : null,
          imageUrl: imageUrls.isNotEmpty ? imageUrls.first : null,
          category: product['category'] as String?,
        );

    if (!mounted) return;

    if (added) {
      ref
          .read(cartProvider.notifier)
          .markTestingStore(bizId, store?.business.isTesting == true);
      AzamanHaptics.confirm();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('${product['name'] ?? 'Item'} added to cart'),
          duration: const Duration(seconds: 1),
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  void _openCart() {
    pushWithVerticalTransition(
      context,
      widget.external ? const CartScreen.external() : const CartScreen(),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = ref.watch(themeProvider).colors;
    final renderAsync = ref.watch(
      storefrontRenderProvider(widget.businessProfileId),
    );
    // The marketplace page opens AzRoutes.cart, which is wired to
    // CartScreen.external. Shared stores keep their unpaid checkout.
    if (StoreEntrySurface.of(context) &&
        !widget.sectionsOnly &&
        renderAsync.isLoading &&
        !renderAsync.hasValue) {
      return const OpeningStore();
    }
    final rendered = renderAsync.asData?.value;
    final code = rendered?.business.bizId;
    if (!widget.sectionsOnly &&
        rendered != null &&
        code != null &&
        code.trim().isNotEmpty) {
      return BusinessProfileScreen(
        key: ValueKey(code),
        bizId: code,
        publishedDesign: rendered.presentation,
        publishedWelcome: rendered.welcome,
        onOpenSections: rendered.layout.tiles.isEmpty
            ? null
            : () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => StorefrontScreen(
                    businessProfileId: widget.businessProfileId,
                    businessName: rendered.business.name,
                    external: widget.external,
                    sectionsOnly: true,
                  ),
                ),
              ),
      );
    }
    final productsAsync = ref.watch(
      storefrontProductsProvider(widget.businessProfileId),
    );

    final preset = _cartPreset(rendered?.business.category);
    final eat = preset == 'DINING_JOURNEY';
    final hasBasket = ref.watch(
      cartProvider.select(
        (cart) =>
            !cart.isEmpty && cart.businessProfileId == widget.businessProfileId,
      ),
    );
    final showBag = preset != null && hasBasket;
    return Scaffold(
      backgroundColor: colors.background,
      appBar: AppBar(
        title: NameWithTestingTag(
          isTesting: rendered?.business.isTesting == true,
          ink: colors.textPrimary,
          name: Text(
            widget.businessName ?? 'Storefront',
            style: TextStyle(
              color: colors.textPrimary,
              fontSize: 16,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
        backgroundColor: colors.surface,
        foregroundColor: colors.textPrimary,
        elevation: 0,
        actions: [
          IconButton(
            tooltip: 'Share this store',
            icon: Icon(HugeIconsStroke.share01, color: colors.textSecondary),
            onPressed: _shareStorefront,
          ),
        ],
      ),
      body: Stack(
        fit: StackFit.expand,
        children: [
          renderAsync.when(
            loading: () => const StorefrontSkeleton(),
            error: (err, stack) => _ErrorState(
              error: plainError(err),
              onRetry: () => ref.invalidate(
                storefrontRenderProvider(widget.businessProfileId),
              ),
              colors: colors,
            ),
            data: (response) {
              if (response == null) {
                return _NoStorefrontState(colors: colors);
              }

              // Build the SDUI storefront + products section
              return AzPullToRefresh(
                color: colors.accent,
                onRefresh: () async {
                  ref.invalidate(
                    storefrontRenderProvider(widget.businessProfileId),
                  );
                  ref.invalidate(
                    storefrontProductsProvider(widget.businessProfileId),
                  );
                  await ref.read(
                    storefrontRenderProvider(widget.businessProfileId).future,
                  );
                },
                child: NotificationListener<ScrollToProductsNotification>(
                  onNotification: (_) {
                    final ctx = _productsKey.currentContext;
                    if (ctx != null) {
                      Scrollable.ensureVisible(
                        ctx,
                        duration: const Duration(milliseconds: 400),
                        curve: Curves.easeOutCubic,
                        alignment: 0.0,
                      );
                    }
                    return true;
                  },
                  child: CustomScrollView(
                    controller: _scrollCtrl,
                    slivers: [
                      // SDUI Storefront widgets
                      SliverToBoxAdapter(
                        child: StorefrontRenderer(
                          response: response,
                          businessProfileId: widget.businessProfileId,
                        ),
                      ),

                      // "Browse & Order" section (Phase 4)
                      SliverToBoxAdapter(
                        key: _productsKey,
                        child: _ProductsSection(
                          productsAsync: productsAsync,
                          colors: colors,
                          onOrder: (product) {
                            _addToCart(product);
                          },
                          onTrackProductTap: (productId) {
                            StorefrontTrackingService.instance.trackEvent(
                              widget.businessProfileId,
                              'product_tap',
                              {'productId': productId},
                            );
                          },
                        ),
                      ),
                      if (showBag)
                        SliverToBoxAdapter(
                          child: SizedBox(
                            height: 114 + MediaQuery.paddingOf(context).bottom,
                          ),
                        ),
                    ],
                  ),
                ),
              );
            },
          ),
          if (showBag)
            Positioned.fill(
              child: SafeArea(
                top: false,
                minimum: const EdgeInsets.all(12),
                child: RestaurantTrayRail(
                  key: const Key('storefront-tray'),
                  label: eat ? 'Order tray' : 'Bag',
                  floating: true,
                  compact: true,
                  icon: eat
                      ? HugeIconsStroke.restaurant01
                      : HugeIconsStroke.shoppingBag01,
                  onOpen: () =>
                      openStoreBag(context, external: widget.external),
                ),
              ),
            ),
        ],
      ),
      bottomNavigationBar: rendered == null || showBag || !hasBasket
          ? null
          : FloatingCartBar(onTap: _openCart),
    );
  }
}

// ── Products Section (Phase 4) ────────────────────────────────────────────────

class _ProductsSection extends StatelessWidget {
  final AsyncValue<Map<String, dynamic>> productsAsync;
  final AzamanColors colors;
  final void Function(Map<String, dynamic> product) onOrder;
  final void Function(String productId) onTrackProductTap;

  const _ProductsSection({
    required this.productsAsync,
    required this.colors,
    required this.onOrder,
    required this.onTrackProductTap,
  });

  @override
  Widget build(BuildContext context) {
    return productsAsync.when(
      loading: () => Padding(
        padding: const EdgeInsets.all(32),
        child: Center(
          child: CircularProgressIndicator(
            color: colors.accent,
            strokeWidth: 2,
          ),
        ),
      ),
      error: (_, __) =>
          const SizedBox.shrink(), // Silently hide on error — storefront still works
      data: (data) {
        final products = collectionProducts(data);
        if (products.isEmpty) return const SizedBox.shrink();

        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Section divider
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 24, 16, 8),
              child: Row(
                children: [
                  Icon(
                    HugeIconsStroke.shoppingBag01,
                    size: 20,
                    color: colors.accent,
                  ),
                  const SizedBox(width: 8),
                  Text(
                    'Browse & Order',
                    style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w700,
                      color: colors.textPrimary,
                    ),
                  ),
                  const Spacer(),
                  Text(
                    '${products.length} items',
                    style: TextStyle(fontSize: 12, color: colors.textSecondary),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Text(
                'Add items to your cart, then checkout when ready',
                style: TextStyle(fontSize: 13, color: colors.textSecondary),
              ),
            ),
            const SizedBox(height: 12),

            // Product grid
            GridView.builder(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 2,
                mainAxisSpacing: 12,
                crossAxisSpacing: 12,
                childAspectRatio: 0.72,
              ),
              itemCount: products.length,
              itemBuilder: (ctx, i) {
                final p = products[i];
                return _ProductCard(
                  data: p,
                  colors: colors,
                  onTap: () {
                    onTrackProductTap(p['id'] as String);
                    onOrder(p);
                  },
                );
              },
            ),
          ],
        );
      },
    );
  }
}

/// Strict exact-2dp GHS listing price parse (same canonical contract as
/// BusinessProduct._parsePriceGhs): only a non-empty String matching
/// ^\d+\.\d{2}$ is accepted — numbers, malformed and blank values are
/// treated as absent (null), never stringified, never converted from
/// priceUsdc.
String? _parsePriceGhs(dynamic v) {
  if (v is! String) return null;
  final t = v.trim();
  if (t.isEmpty) return null;
  return RegExp(r'^\d+\.\d{2}$').hasMatch(t) ? t : null;
}

class _ProductCard extends StatelessWidget {
  final Map<String, dynamic> data;
  final AzamanColors colors;
  final VoidCallback onTap;

  const _ProductCard({
    required this.data,
    required this.colors,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final name = data['name'] as String? ?? 'Product';
    final description = data['description'] as String?;
    // GHS availability truth (final acceptance follow-up 2026-10-19): the
    // storefront catalogue card is a browse LISTING — only the authoritative
    // server-confirmed GHS price renders; the payable priceUsdc rail amount
    // is never a substitute listing price. Strict exact-2dp string parse,
    // fail closed to null.
    final priceGhs = _parsePriceGhs(data['priceGhs']);
    final imageUrls = (data['imageUrls'] as List?)?.cast<String>() ?? [];
    final tags = (data['tags'] as List?)?.cast<String>() ?? [];
    final prepMins = data['preparationMins'] as int?;
    final imageUrl = imageUrls.isNotEmpty ? imageUrls.first : null;

    return GestureDetector(
      onTap: onTap,
      child: Container(
        decoration: BoxDecoration(
          color: colors.surface,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: colors.divider),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.04),
              blurRadius: 6,
              offset: const Offset(0, 2),
            ),
          ],
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Product image. FLEXIBLE, not fixed-aspect: at phone widths
            // (320-390dp) a 1.2-aspect image plus the intrinsic info block
            // (name + description + tags + exact price) exceeds the
            // childAspectRatio-0.72 grid cell. The image shrinks to give
            // the info block its full intrinsic height — the exact GHS
            // price is never ellipsized and the card never overflows.
            Flexible(
              child: ClipRRect(
                borderRadius: const BorderRadius.vertical(
                  top: Radius.circular(14),
                ),
                child: AspectRatio(
                  aspectRatio: 1.2,
                  child: imageUrl != null
                      ? AzamanNetworkImage(
                          imageUrl: imageUrl,
                          fit: BoxFit.cover,
                          errorWidget: (_, __, ___) =>
                              _ProductImageFallback(colors: colors),
                        )
                      : _ProductImageFallback(colors: colors),
                ),
              ),
            ),

            // Product info: intrinsic height — the image above absorbs
            // whatever the cell has left.
            Padding(
              padding: const EdgeInsets.fromLTRB(10, 8, 10, 10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    name,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: colors.textPrimary,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  if (description != null && description.isNotEmpty) ...[
                    const SizedBox(height: 2),
                    Text(
                      description,
                      style: TextStyle(
                        fontSize: 11,
                        color: colors.textSecondary,
                      ),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                  // Tags row
                  if (tags.isNotEmpty)
                    Wrap(
                      spacing: 4,
                      runSpacing: 2,
                      children: tags
                          .take(2)
                          .map((tag) => _TagChip(tag: tag, colors: colors))
                          .toList(),
                    ),
                  const SizedBox(height: 4),
                  // Price + Order button. A Wrap, not a Row: at phone
                  // widths (320-390dp) the exact GHS price text plus the
                  // prep time plus the Add chip cannot share one line in
                  // a 2-column grid card. The price string is NEVER
                  // ellipsized (exact-2dp truth) — the Add chip flows to
                  // a second line instead of overflowing off-card.
                  Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: 6,
                    runSpacing: 4,
                    children: [
                      Text(
                        priceGhs == null ? 'Price unavailable' : 'GH₵$priceGhs',
                        style: priceGhs == null
                            ? TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w600,
                                color: colors.textTertiary,
                              )
                            : TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w700,
                                color: colors.accent,
                              ),
                      ),
                      if (prepMins != null)
                        Text(
                          '~${prepMins}min',
                          style: TextStyle(
                            fontSize: 10,
                            color: colors.textSecondary,
                          ),
                        ),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 5,
                        ),
                        decoration: BoxDecoration(
                          color: colors.accent,
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: const Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              HugeIconsStroke.add01,
                              size: 14,
                              color: Colors.white,
                            ),
                            SizedBox(width: 2),
                            Text(
                              'Add',
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w600,
                                color: Colors.white,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _TagChip extends StatelessWidget {
  final String tag;
  final AzamanColors colors;

  const _TagChip({required this.tag, required this.colors});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: colors.accent.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        tag,
        style: TextStyle(
          fontSize: 9,
          fontWeight: FontWeight.w600,
          color: colors.accent,
        ),
      ),
    );
  }
}

class _ProductImageFallback extends StatelessWidget {
  final AzamanColors colors;
  const _ProductImageFallback({required this.colors});

  @override
  Widget build(BuildContext context) {
    return Container(
      color: colors.background,
      child: Center(
        child: Icon(
          HugeIconsStroke.package,
          size: 32,
          color: colors.textSecondary,
        ),
      ),
    );
  }
}

// ── Error / Empty States ───────────────────────────────────────────────────────

class _ErrorState extends StatelessWidget {
  final String error;
  final VoidCallback onRetry;
  final AzamanColors colors;

  const _ErrorState({
    required this.error,
    required this.onRetry,
    required this.colors,
  });

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              HugeIconsStroke.wifiOff01,
              size: 48,
              color: colors.textSecondary,
            ),
            const SizedBox(height: 16),
            Text(
              'Could not load storefront',
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w600,
                color: colors.textPrimary,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              error,
              style: TextStyle(fontSize: 13, color: colors.textSecondary),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 24),
            ElevatedButton(
              onPressed: onRetry,
              style: ElevatedButton.styleFrom(
                backgroundColor: colors.accent,
                foregroundColor: Colors.white,
              ),
              child: const Text('Retry'),
            ),
          ],
        ),
      ),
    );
  }
}

class _NoStorefrontState extends StatelessWidget {
  final AzamanColors colors;

  const _NoStorefrontState({required this.colors});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              HugeIconsStroke.store01,
              size: 48,
              color: colors.textSecondary,
            ),
            const SizedBox(height: 16),
            Text(
              'No storefront published yet',
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w600,
                color: colors.textPrimary,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              'This business hasn\'t published their storefront. Check back later!',
              style: TextStyle(fontSize: 13, color: colors.textSecondary),
              textAlign: TextAlign.center,
            ),
          ],
        ),
      ),
    );
  }
}
