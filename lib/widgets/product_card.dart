// =============================================================================
// PRODUCT CARD — Flutter V3 Marketplace Sprint (2026-06-21)
//
// Two layouts:
//   • horizontal (160px wide) — used in the "Products & Services" carousel.
//   • full-width — used in the products grid (GridView, 2 columns).
//
// Photos load via CachedNetworkImage with a graceful grey placeholder /
// error fallback so scrolling a grid doesn't re-fetch Cloudinary URLs.
// =============================================================================

import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:azaman/marketplace/store_price.dart';
import 'package:azaman/models/business_models.dart';
import 'package:azaman/models/store_offer.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/utils/azaman_haptics.dart';
import 'package:azaman/widgets/image_lightbox.dart';
import 'package:azaman/widgets/azaman_network_image.dart';
import 'package:hugeicons_pro/hugeicons.dart';
import 'package:azaman/widgets/az_icon_tap.dart';
import 'package:azaman/widgets/az_fit_text.dart';

class ProductCard extends ConsumerWidget {
  final BusinessProduct product;
  final ValueChanged<BusinessProduct> onOrder;
  final bool isHorizontal;
  final String actionLabel;

  const ProductCard({
    super.key,
    required this.product,
    required this.onOrder,
    this.isHorizontal = false,
    this.actionLabel = 'Order',
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = ref.watch(themeProvider).colors;
    final onAccent = colors.isDark ? Colors.black : Colors.white;
    final price = StorePrice.of(product);

    final card = Container(
      width: isHorizontal ? 160 : null,
      decoration: BoxDecoration(
        color: colors.card,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: colors.divider, width: 1),
      ),
      clipBehavior: Clip.antiAlias,
      child: LayoutBuilder(
        builder: (context, bounds) {
          // Grid tiles and the featured carousel have fixed heights. Shrink
          // the photo first, keeping its full width. When extra lines still
          // do not fit, the details can scroll without moving the action.
          const actionHeight = 48.0;
          const actionPadding = EdgeInsets.fromLTRB(12, 8, 12, 10);
          final width = bounds.hasBoundedWidth ? bounds.maxWidth : 160.0;
          final photo = SizedBox(
            width: width,
            height: width / (isHorizontal ? 1.4 : 1.5),
            child: _image(context, colors),
          );
          final details = Padding(
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  product.name,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: colors.textPrimary,
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    height: 1.2,
                  ),
                ),
                const SizedBox(height: 6),
                // The price the server sent: cedi first, else USDC (the
                // popular-picks cards used to read only the cedi price and
                // said "Price unavailable" for stores priced in USDC). The
                // unpriced case is a status note, not a price: single line,
                // muted, ellipsized so a narrow card can never overflow.
                if (price.isKnown)
                  AzFitText(
                    price.label(),
                    largeLines: 1,
                    style: TextStyle(
                      color: colors.accent,
                      fontSize: 15,
                      fontWeight: FontWeight.w800,
                    ),
                  )
                else
                  Text(
                    StorePrice.unavailable,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: colors.textTertiary,
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                if (product.offerNow case final offer?)
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: OfferNote(offer, color: colors.textSecondary),
                  ),
                if (product.estimatedDelivery != null &&
                    product.estimatedDelivery!.isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Row(
                    children: [
                      Icon(
                        HugeIconsStroke.clock01,
                        size: 11,
                        color: colors.textTertiary,
                      ),
                      const SizedBox(width: 4),
                      Expanded(
                        child: Text(
                          product.estimatedDelivery!,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: colors.textTertiary,
                            fontSize: 11,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ],
            ),
          );
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              if (bounds.hasBoundedHeight) Flexible(child: photo) else photo,
              if (bounds.hasBoundedHeight)
                ConstrainedBox(
                  constraints: BoxConstraints(
                    maxHeight: math.max(
                      0.0,
                      bounds.maxHeight -
                          actionHeight -
                          actionPadding.vertical -
                          48,
                    ),
                  ),
                  child: SingleChildScrollView(primary: false, child: details),
                )
              else
                details,
              Padding(
                padding: actionPadding,
                child: SizedBox(
                  width: double.infinity,
                  height: actionHeight,
                  child: ElevatedButton(
                    onPressed: () {
                      AzamanHaptics.confirm();
                      onOrder(product);
                    },
                    style: ElevatedButton.styleFrom(
                      backgroundColor: colors.accent,
                      foregroundColor: onAccent,
                      elevation: 0,
                      padding: EdgeInsets.zero,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                    child: AzFitText(
                      actionLabel,
                      largeLines: 1,
                      style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );

    return card;
  }

  Widget _image(BuildContext context, AzamanColors colors) {
    final urls = product.imageUrls;
    if (urls.isEmpty) return _placeholder(colors);
    return AzIconTap(
      label: 'See pictures of ${product.name}',
      minSize: null,
      onTap: () => ImageLightbox.show(context, urls: urls, initialIndex: 0),
      child: Hero(
        tag: 'lightbox_${urls.first}',
        child: AzamanNetworkImage(
          imageUrl: urls.first,
          fit: BoxFit.cover,
          placeholder: (_, __) => _placeholder(colors),
          errorWidget: (_, __, ___) => _placeholder(colors),
        ),
      ),
    );
  }

  Widget _placeholder(AzamanColors colors) {
    return Container(
      color: colors.softSurface,
      alignment: Alignment.center,
      child: Icon(
        HugeIconsStroke.image01,
        color: colors.textTertiary,
        size: 28,
      ),
    );
  }
}
