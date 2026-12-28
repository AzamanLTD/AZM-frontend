// =============================================================================
// RETAIL TRAY COMMIT — one guarded way to put a retail product in the tray.
//
// The shared tray (cartProvider) owns cross-business scoping: a cart can
// only hold one business's items. Before TASK-012 the storefront collection
// box bypassed the tray entirely (its own local RetailCart), so one
// storefront could show two different bags. This helper is the single commit
// path for retail surfaces that are NOT the storefront screen itself:
//   - RetailCollectionBoxWidget (quick look + lift gesture)
//   - the stage's productDossier "Add to bag"
//
// It reproduces the storefront screen's cross-business dialog exactly, and
// deliberately fires NO haptic — the tray's own listener plays the catch
// haptic when the item lands (FloatingCartBar).
// =============================================================================

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:azaman/marketplace/experiences/retail/retail_experience.dart';
import 'package:azaman/providers/cart_provider.dart';
import 'package:azaman/widgets/az_message.dart';

/// Adds [product] to the shared tray. Shows the "Start new cart?" dialog when
/// the tray holds another business's items. Returns true when the item is in
/// the tray at the end.
///
/// A product with no price in either currency, or sold out, never enters the
/// tray: an unknown monetary value is not zero. The line carries the cedi
/// price and the USDC price apart (never one converted into the other); the
/// cart is checked out in cedis when every line has one.
Future<bool> retailCommitToTray(
  BuildContext context,
  WidgetRef ref, {
  required String businessProfileId,
  required String businessName,
  required RetailProduct product,
  Map<String, String> variants = const {},
  int quantity = 1,
  String? unitPriceGhs,
  bool? isTesting,
}) async {
  final unitPrice = product.trayUnitPriceUsdc;
  if (!product.canEnterTray || quantity <= 0) {
    return false;
  }

  final cart = ref.read(cartProvider);
  final counted = product.stock.choices;
  if (counted != null && !counted.limits.containsKey(variants[counted.group])) {
    ScaffoldMessenger.maybeOf(
      context,
    )?.showSnackBar(azMessage('This option is unavailable.'));
    return false;
  }
  final remaining = cart.remainingStock(
    businessProfileId,
    product.id,
    product.stock.left,
    product.stock.choices,
    variants,
  );
  if (remaining != null && quantity > remaining) {
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(
      azMessage(
        remaining == 0
            ? 'All available units are already in your bag.'
            : 'You can add $remaining more.',
      ),
    );
    return false;
  }
  final crossBusiness =
      cart.businessProfileId != null &&
      cart.businessProfileId != businessProfileId &&
      cart.items.isNotEmpty;

  if (crossBusiness) {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Start new cart?'),
        content: Text(
          'Your cart has items from ${cart.businessName ?? 'another business'}. '
          'Starting a new cart will remove those items.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Keep current cart'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Start new cart'),
          ),
        ],
      ),
    );
    if (confirmed != true) return false;
    if (!context.mounted) return false;
    ref
        .read(cartProvider.notifier)
        .startNewCart(
          businessProfileId: businessProfileId,
          businessName: businessName,
        );
  }

  final imageUrls = product.imageUrls;
  final tray = ref.read(cartProvider.notifier);
  final added = tray.addItem(
    businessProfileId: businessProfileId,
    businessName: businessName,
    productId: product.id,
    stockLimit: product.stock.left,
    stockChoices: product.stock.choices,
    name: product.name,
    unitPrice: unitPrice,
    unitPriceGhs: unitPriceGhs ?? product.priceGhs,
    imageUrl: imageUrls.isNotEmpty ? imageUrls.first : null,
    experiencePreset: 'SHOP_FLOOR',
    quantity: quantity,
    variants: variants,
  );
  if (added && isTesting != null) {
    tray.markTestingStore(businessProfileId, isTesting);
  }
  return added;
}
