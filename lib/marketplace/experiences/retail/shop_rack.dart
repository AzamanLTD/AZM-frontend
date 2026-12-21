part of 'retail_experience.dart';

/// The rack is for browsing. Only the product page can change a basket.
class ShopRack extends ConsumerStatefulWidget {
  const ShopRack({
    super.key,
    required this.products,
    this.shareButton,
    required this.onOpen,
  });
  final Widget Function(RetailProduct)? shareButton;
  final List<RetailProduct> products;
  final ValueChanged<RetailProduct> onOpen;

  @override
  ConsumerState<ShopRack> createState() => _ShopRackState();
}

class _ShopRackState extends ConsumerState<ShopRack> {
  final pages = PageController(viewportFraction: .55, keepPage: false);
  int current = 0;

  @override
  void dispose() {
    pages.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = ref.watch(themeProvider.select((t) => t.colors));
    final tier = azTierOf(context, ref);
    final items = widget.products;
    final product = items[current];
    final price = AzMoney.ghsExact(product.priceGhs) ?? '\u2014';
    final note = product.available ? product.stock.shelfNote : 'Unavailable';

    Widget step(int delta) {
      final next = current + delta;
      return IconButton(
        constraints: const BoxConstraints.tightFor(width: 48, height: 48),
        tooltip: delta < 0 ? 'Previous product' : 'Next product',
        color: colors.textPrimary,
        disabledColor: colors.textTertiary.withValues(alpha: .4),
        onPressed: next < 0 || next >= items.length
            ? null
            : () {
                if (tier == AzTier.still) {
                  pages.jumpToPage(next);
                } else {
                  pages.animateToPage(
                    next,
                    duration: const Duration(milliseconds: 260),
                    curve: Curves.easeOutCubic,
                  );
                }
              },
        icon: Icon(
          delta < 0
              ? HugeIconsStroke.arrowLeft01
              : HugeIconsStroke.arrowRight01,
        ),
      );
    }

    return Column(
      children: [
        SizedBox(
          height: 198,
          child: Stack(
            alignment: Alignment.bottomCenter,
            children: [
              Positioned(
                left: 12,
                right: 12,
                bottom: 6,
                child: DecoratedBox(
                  key: const Key('retail-shelf-ledge'),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(5),
                    color: colors.textPrimary.withValues(alpha: .11),
                    border: Border(
                      top: BorderSide(
                        color: colors.textPrimary.withValues(alpha: .21),
                        width: 3,
                      ),
                    ),
                  ),
                  child: const SizedBox(height: 9),
                ),
              ),
              PageView.builder(
                key: const Key('shop-product-rack'),
                controller: pages,
                allowImplicitScrolling: true,
                itemCount: items.length,
                onPageChanged: (index) => setState(() => current = index),
                itemBuilder: (context, i) {
                  final p = items[i];
                  final photo = p.imageUrls
                      .where((url) => url.trim().isNotEmpty)
                      .firstOrNull;
                  final cutout = p.cutoutUrl?.trim();
                  Widget imageFor(String? url, {bool fallback = false}) =>
                      AzamanNetworkImage(
                        imageUrl: url,
                        fit: BoxFit.contain,
                        width: 180,
                        height: 172,
                        errorWidget: (_, __, ___) => fallback
                            ? imageFor(photo)
                            : Icon(
                                HugeIconsStroke.shoppingBag01,
                                size: 52,
                                color: colors.textSecondary,
                              ),
                      );
                  return AnimatedBuilder(
                    animation: pages,
                    child: Semantics(
                      button: true,
                      label: p.name,
                      child: GestureDetector(
                        key: ValueKey('rack-item-${p.id}'),
                        behavior: HitTestBehavior.opaque,
                        onTap: () => widget.onOpen(p),
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(6, 6, 6, 14),
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(24),
                            child: cutout != null && cutout.isNotEmpty
                                ? imageFor(cutout, fallback: true)
                                : imageFor(photo),
                          ),
                        ),
                      ),
                    ),
                    builder: (context, child) {
                      if (tier == AzTier.still) return child!;
                      final page =
                          pages.hasClients &&
                              pages.position.hasContentDimensions
                          ? pages.page ?? current.toDouble()
                          : current.toDouble();
                      final offset = (i - page).clamp(-1.0, 1.0);
                      final focus = 1 - offset.abs();
                      return Transform.scale(
                        alignment: Alignment.bottomCenter,
                        scale: .81 + .19 * focus,
                        child: tier == AzTier.lite
                            ? child
                            : Transform.rotate(
                                alignment: Alignment.topCenter,
                                angle: offset * .055,
                                child: Transform.translate(
                                  offset: Offset(0, -6 * focus),
                                  child: child,
                                ),
                              ),
                      );
                    },
                  );
                },
              ),
              if (widget.shareButton != null)
                Positioned(
                  top: 0,
                  right: 0,
                  child: widget.shareButton!(product),
                ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8),
          child: Row(
            children: [
              if (items.length > 1) step(-1),
              Expanded(
                child: Semantics(
                  liveRegion: true,
                  button: true,
                  child: InkWell(
                    onTap: () => widget.onOpen(product),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      child: Column(
                        children: [
                          Text(
                            product.name,
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontSize: 17,
                              fontWeight: FontWeight.w700,
                              color: colors.textPrimary,
                            ),
                          ),
                          Text(
                            [price, ?note].join('  \u00b7  '),
                            textAlign: TextAlign.center,
                            style: TextStyle(color: colors.textSecondary),
                          ),
                          if (items.length > 1)
                            Text(
                              '${current + 1} / ${items.length}',
                              style: TextStyle(
                                fontSize: 12,
                                color: colors.textSecondary,
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              if (items.length > 1) step(1),
            ],
          ),
        ),
      ],
    );
  }
}
