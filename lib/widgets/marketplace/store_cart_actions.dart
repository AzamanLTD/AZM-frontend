// lib/widgets/marketplace/store_cart_actions.dart
// =============================================================================
// Adding a store's product to the cart, from the store page, its catalog and
// its menu. Every order button on a store page used to open the friend-chat
// deal form, which fails without a chat ("No chat context found"). A store
// purchase goes into the cart and is paid from there (store_order_pay.dart).
//
// One cart holds one store's items; adding from another store asks first.
// =============================================================================

import 'package:azaman/widgets/az_message.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:azaman/models/business_models.dart';
import 'package:azaman/widgets/marketplace/product_options_sheet.dart';
import 'package:azaman/providers/cart_provider.dart';
import 'package:azaman/router/route_registry.dart';
import 'package:azaman/utils/azaman_haptics.dart';

/// Adds one [product] of [business] to the cart. Returns true when added.
Future<bool> addStoreProductToCart(
  BuildContext context,
  WidgetRef ref, {
  required BusinessProfile business,
  required BusinessProduct product,
  int quantity = 1,
  ProductChoice? choice,
  bool announce = true,
}) async {
  final messenger = ScaffoldMessenger.maybeOf(context);
  // The cart is checked out in cedis when every line has a cedi price, else
  // in USDC (POST /storefront/:id/checkout prices each line again on the
  // server). A product with no price in either is not added: never at 0,
  // never at a converted figure. A sold-out product is not added either: the
  // shop's stock says no (the server would refuse it with INSUFFICIENT_STOCK).
  if (product.soldOut || product.stock.soldOut) {
    messenger?.showSnackBar(
      azMessage('${product.name} is sold out.', kind: AzMessageKind.care),
    );
    return false;
  }
  final usdcPrice = product.knownPriceUsdc;
  final current = ref.read(cartProvider);
  final probe = current.businessProfileId == business.id
      ? current
      : CartState.empty;
  final refusal = probe.refusalFor(
    unitPrice: usdcPrice,
    unitPriceGhs: product.priceGhs,
  );
  if (refusal != null) {
    messenger?.showSnackBar(
      azMessage(
        refusal == 'no price'
            ? '${product.name} has no price yet, so it cannot be ordered.'
            : '${product.name} cannot share this cart: one order is paid in one currency. Check out first, then add it.',
        kind: AzMessageKind.care,
      ),
    );
    return false;
  }
  // A product with options (size, add-ons) is configured first; the cart
  // line carries the choice and its price, and checkout sends the choice
  // (the server validates and prices it the same way).
  double? unitPrice = usdcPrice;
  var unitPriceGhs = product.priceGhs;
  var variants = const <String, String>{};
  if (product.hasOptions) {
    // A page that already collected the choice (the Shop product page) hands
    // it in; otherwise the options sheet asks.
    final picked =
        choice ?? await ProductOptionsSheet.show(context, product: product);
    if (picked == null) return false;
    unitPrice = picked.unitPrice;
    unitPriceGhs = picked.unitPriceGhs;
    variants = picked.variants;
    quantity = picked.quantity;
  }
  if (!context.mounted) return false;
  final counted = product.stock.choices;
  if (counted != null && !counted.limits.containsKey(variants[counted.group])) {
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(
      azMessage('This option is unavailable.', kind: AzMessageKind.care),
    );
    return false;
  }
  final remaining = ref
      .read(cartProvider)
      .remainingStock(
        business.id,
        product.id,
        product.stock.left,
        product.stock.choices,
        variants,
      );
  if (remaining != null && quantity > remaining) {
    messenger?.showSnackBar(
      azMessage(
        remaining == 0
            ? 'All available units are already in your bag.'
            : 'You can add $remaining more.',
        kind: AzMessageKind.care,
      ),
    );
    return false;
  }
  final cart = ref.read(cartProvider.notifier);
  bool add() => cart.addItem(
    businessProfileId: business.id,
    businessName: business.businessName,
    productId: product.id,
    stockLimit: product.stock.left,
    stockChoices: product.stock.choices,
    name: product.name,
    unitPrice: unitPrice,
    unitPriceGhs: unitPriceGhs,
    imageUrl: product.imageUrls.isNotEmpty ? product.imageUrls.first : null,
    category: product.category,
    quantity: quantity,
    variants: variants,
  );

  var added = add();
  if (!added) {
    final previous = ref.read(cartProvider);
    if (previous.items.isEmpty || previous.businessProfileId == business.id) {
      messenger?.showSnackBar(
        azMessage(
          'This item could not be added. Please refresh the shop.',
          kind: AzMessageKind.problem,
        ),
      );
      return false;
    }
    final other = previous.businessName ?? 'another store';
    final fresh = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Start a new cart?'),
        content: Text(
          'Your cart has items from $other. A cart holds one store\'s items at a time.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Keep my cart'),
          ),
          FilledButton(
            key: const ValueKey('cart-start-new'),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Start new cart'),
          ),
        ],
      ),
    );
    if (fresh != true || !context.mounted) return false;
    // Consent covers only the basket named when the question appeared.
    // A checkout, another add or an account switch can replace it meanwhile.
    if (!identical(ref.read(cartProvider.notifier), cart) ||
        !identical(ref.read(cartProvider), previous) ||
        previous.isCheckingOut) {
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        azMessage(
          'Review your current cart before starting a new one.',
          kind: AzMessageKind.care,
        ),
      );
      return false;
    }
    cart.startNewCart(
      businessProfileId: business.id,
      businessName: business.businessName,
    );
    added = add();
  }
  if (added) cart.markTestingStore(business.id, business.isTesting);
  if (added && context.mounted) {
    AzamanHaptics.confirm();
    if (!announce) return true;
    // The product page can close before the action is tapped. Keep only
    // the app router in that callback, never the disposed product context.
    final router = GoRouter.maybeOf(context);
    messenger
      ?..hideCurrentSnackBar()
      ..showSnackBar(
        azMessage(
          '${product.name} added to your cart',
          persist: false,
          action: router == null
              ? null
              : SnackBarAction(
                  label: 'View cart',
                  onPressed: () => router.push<void>(AzRoutes.cart),
                ),
        ),
      );
  }
  return added;
}
