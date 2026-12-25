// =============================================================================
// One shop shelf as a full wall: every product of the section, with search,
// colour and size filters (only the values the section has), in-stock only,
// and price order. Tap a product: in the bag when there is nothing to choose,
// else its quick look. The server filters and sorts
// (GET /storefront/:id/shelves/:sectionId); cedi prices are the shop's own.
// =============================================================================

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hugeicons_pro/hugeicons.dart';

import '../../models/business_models.dart';
import '../share/shop_share_button.dart';
import '../../providers/theme_provider.dart';
import '../../theme/az_space.dart';
import '../../theme/az_text.dart';
import '../../utils/azaman_haptics.dart';
import '../../widgets/az_scroll_tilt.dart';
import '../../widgets/marketplace/retail_dossier_picker.dart';
import '../../widgets/marketplace/retail_tray_commit.dart';
import '../experiences/retail/retail_experience.dart';
import 'product_stock.dart';
import 'shop_shelves.dart';

class ShopShelfWallScreen extends ConsumerStatefulWidget {
  final String businessProfileId;
  final String businessName;

  /// The shop is one of Azaman's own testing businesses.
  final bool isTesting;

  /// The section id, or "more".
  final String shelfKey;
  final String title;
  final RetailProduct Function(BusinessProduct product) retailOf;

  final BusinessProfile? business;
  const ShopShelfWallScreen({
    this.business,
    super.key,
    required this.businessProfileId,
    required this.businessName,
    this.isTesting = false,
    required this.shelfKey,
    required this.title,
    required this.retailOf,
  });

  @override
  ConsumerState<ShopShelfWallScreen> createState() =>
      _ShopShelfWallScreenState();
}

class _ShopShelfWallScreenState extends ConsumerState<ShopShelfWallScreen> {
  ShopWallFilters _filters = const ShopWallFilters();
  final _search = TextEditingController();
  Timer? _debounce;
  // The filter values the section has, kept from the first answer so a
  // filter never removes its own chips.
  List<String> _colours = const [];
  List<String> _sizes = const [];

  @override
  void dispose() {
    _debounce?.cancel();
    _search.dispose();
    super.dispose();
  }

  ShopWallKey get _key => (
    businessProfileId: widget.businessProfileId,
    shelf: widget.shelfKey,
    filters: _filters,
  );

  void _onSearch(String text) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 300), () {
      if (mounted) setState(() => _filters = _filters.copyWith(query: text));
    });
  }

  Set<String> _toggle(Set<String> set, String value) =>
      set.contains(value) ? ({...set}..remove(value)) : {...set, value};

  Future<void> _tap(RetailProduct product, BusinessProduct source) async {
    if (product.variants.isEmpty &&
        source.optionGroups.isEmpty &&
        product.canEnterTray) {
      AzamanHaptics.selection();
      final added = await retailCommitToTray(
        context,
        ref,
        businessProfileId: widget.businessProfileId,
        businessName: widget.businessName,
        isTesting: widget.isTesting,
        product: product,
      );
      if (added && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('${product.name} is in your bag'),
            duration: const Duration(seconds: 2),
          ),
        );
      }
      return;
    }
    _quickLook(product);
  }

  void _quickLook(RetailProduct product) {
    final colors = ref.read(themeProvider).colors;
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: colors.surface,
      showDragHandle: true,
      builder: (_) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                product.name,
                style: AzText.titleL.copyWith(color: colors.textPrimary),
              ),
              const SizedBox(height: AzSpace.xs),
              Text(
                product.formattedPrice,
                style: AzText.bodyL.copyWith(
                  color: colors.textPrimary,
                  fontWeight: FontWeight.w700,
                ),
              ),
              if (product.stock.shelfNote != null) ...[
                const SizedBox(height: AzSpace.xxs),
                StockNote(
                  stock: product.stock,
                  quietColor: colors.textSecondary,
                ),
              ],
              RetailDossierPicker(
                product: product,
                businessProfileId: widget.businessProfileId,
                businessName: widget.businessName,
                isTesting: widget.isTesting,
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = ref.watch(themeProvider.select((t) => t.colors));
    final wall = ref.watch(shopWallProvider(_key));
    final data = wall.valueOrNull;
    if (data != null && _colours.isEmpty && _sizes.isEmpty) {
      _colours = data.colours;
      _sizes = data.sizes;
    }
    Widget chip(String label, bool on, VoidCallback onTap, {Key? key}) =>
        Padding(
          padding: const EdgeInsets.only(right: AzSpace.xs),
          child: FilterChip(
            key: key,
            label: Text(label),
            selected: on,
            onSelected: (_) => onTap(),
            showCheckmark: false,
            backgroundColor: colors.softSurface,
            selectedColor: colors.accent.withValues(alpha: 0.18),
            side: BorderSide.none,
            shape: const StadiumBorder(),
            labelStyle: AzText.label.copyWith(
              color: on ? colors.accent : colors.textPrimary,
              fontWeight: on ? FontWeight.w700 : FontWeight.w500,
            ),
          ),
        );
    return Scaffold(
      backgroundColor: colors.background,
      appBar: AppBar(
        backgroundColor: colors.background,
        foregroundColor: colors.textPrimary,
        surfaceTintColor: Colors.transparent,
        title: Text(
          widget.title,
          style: AzText.titleL.copyWith(color: colors.textPrimary),
        ),
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
            child: TextField(
              key: const Key('shop-wall-search'),
              controller: _search,
              onChanged: _onSearch,
              style: AzText.body.copyWith(color: colors.textPrimary),
              textInputAction: TextInputAction.search,
              decoration: InputDecoration(
                hintText: 'Search ${widget.title}',
                hintStyle: AzText.body.copyWith(color: colors.textTertiary),
                prefixIcon: const Icon(HugeIconsStroke.search01, size: 20),
                filled: true,
                fillColor: colors.softSurface,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(16),
                  borderSide: BorderSide.none,
                ),
              ),
            ),
          ),
          SizedBox(
            height: 44,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 16),
              children: [
                chip(
                  'In stock',
                  _filters.inStockOnly,
                  () => setState(
                    () => _filters = _filters.copyWith(
                      inStockOnly: !_filters.inStockOnly,
                    ),
                  ),
                  key: const Key('shop-wall-in-stock'),
                ),
                chip(
                  _filters.sort == 'price_asc'
                      ? 'Price: low to high'
                      : _filters.sort == 'price_desc'
                      ? 'Price: high to low'
                      : 'Popular',
                  _filters.sort != 'popular',
                  () => setState(
                    () => _filters = _filters.copyWith(
                      sort: switch (_filters.sort) {
                        'popular' => 'price_asc',
                        'price_asc' => 'price_desc',
                        _ => 'popular',
                      },
                    ),
                  ),
                  key: const Key('shop-wall-sort'),
                ),
                for (final c in _colours)
                  chip(
                    c,
                    _filters.colours.contains(c.toLowerCase()),
                    () => setState(
                      () => _filters = _filters.copyWith(
                        colours: _toggle(_filters.colours, c.toLowerCase()),
                      ),
                    ),
                    key: Key('shop-wall-colour-$c'),
                  ),
                for (final s in _sizes)
                  chip(
                    s,
                    _filters.sizes.contains(s.toLowerCase()),
                    () => setState(
                      () => _filters = _filters.copyWith(
                        sizes: _toggle(_filters.sizes, s.toLowerCase()),
                      ),
                    ),
                    key: Key('shop-wall-size-$s'),
                  ),
              ],
            ),
          ),
          Expanded(
            child: wall.when(
              loading: () => const Center(
                child: SizedBox(
                  width: 24,
                  height: 24,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
              ),
              error: (_, __) => Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      'This shelf did not load.',
                      key: const Key('shop-wall-failed'),
                      style: AzText.body.copyWith(color: colors.textSecondary),
                    ),
                    TextButton(
                      onPressed: () => ref.invalidate(shopWallProvider(_key)),
                      child: const Text('Try again'),
                    ),
                  ],
                ),
              ),
              data: (wall) => wall.products.isEmpty
                  ? Center(
                      child: Text(
                        'Nothing here matches.',
                        key: const Key('shop-wall-empty'),
                        style: AzText.body.copyWith(
                          color: colors.textSecondary,
                        ),
                      ),
                    )
                  // The goods lean with the speed of the scroll and settle
                  // when it stops (flat under reduced motion).
                  : AzScrollTilt(
                      child: GridView.builder(
                        key: const Key('shop-wall-grid'),
                        padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
                        gridDelegate:
                            const SliverGridDelegateWithFixedCrossAxisCount(
                              crossAxisCount: 2,
                              mainAxisSpacing: 12,
                              crossAxisSpacing: 12,
                              childAspectRatio: 0.66,
                            ),
                        itemCount: wall.products.length,
                        itemBuilder: (context, i) {
                          final source = wall.products[i];
                          final product = widget.retailOf(source);
                          return AzScrollTiltItem(
                            child: Stack(
                              fit: StackFit.expand,
                              children: [
                                RetailProductCard(
                                  key: Key('shop-wall-card-${product.id}'),
                                  product: product,
                                  onTap: () => _tap(product, source),
                                  onLongPress: () => _quickLook(product),
                                ),
                                if (widget.business != null)
                                  Positioned(
                                    top: 0,
                                    right: 0,
                                    child: ShopShareButton(
                                      business: widget.business!,
                                      product: source,
                                    ),
                                  ),
                              ],
                            ),
                          );
                        },
                      ),
                    ),
            ),
          ),
        ],
      ),
    );
  }
}
