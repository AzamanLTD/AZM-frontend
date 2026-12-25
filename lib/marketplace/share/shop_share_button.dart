import 'package:flutter/material.dart';
import 'package:hugeicons_pro/hugeicons.dart';
import '../../models/business_models.dart';
import 'marketplace_share.dart';
import 'marketplace_share_sheet.dart';

class ShopShareButton extends StatelessWidget {
  const ShopShareButton({
    super.key,
    required this.business,
    required this.product,
  });
  final BusinessProfile business;
  final BusinessProduct product;
  @override
  Widget build(BuildContext context) {
    final share = MarketplaceShare.product(business, product);
    if (share == null) return const SizedBox.shrink();
    final scheme = Theme.of(context).colorScheme;
    return IconButton(
      key: ValueKey('share-product-${product.id}'),
      tooltip: 'Share ${product.name}',
      style: IconButton.styleFrom(minimumSize: const Size.square(48)),
      icon: Container(
        width: 34,
        height: 34,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: scheme.surface,
          shape: BoxShape.circle,
        ),
        child: Icon(HugeIconsStroke.share01, size: 18, color: scheme.onSurface),
      ),
      onPressed: () => showMarketplaceShareSheet(context, share),
    );
  }
}
