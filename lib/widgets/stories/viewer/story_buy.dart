// =============================================================================
// AZAMAN — STORY VIEWER: BUY WHAT THE STORY SHOWS
//
// A short sheet over the paused story (size, extras, how many), then the normal
// checkout, which asks for pickup or delivery and creates the order. Nothing is
// ordered, held or paid here.
//
// The item and its price are read again when the button is pressed. If it was
// sold, or taken away, while the story was open, that is said and nothing goes
// into the cart. A room or a trip needs dates or a seat, so it opens its own
// booking page (storyShopPage).
// =============================================================================

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:azaman/models/business_models.dart';
import 'package:azaman/models/story_shop.dart';
import 'package:azaman/screens/marketplace/cart_screen.dart';
import 'package:azaman/services/business_service.dart';
import 'package:azaman/services/story_actions.dart';
import 'package:azaman/widgets/az_message.dart';
import 'package:azaman/widgets/marketplace/product_options_sheet.dart';
import 'package:azaman/widgets/marketplace/store_cart_actions.dart';

/// The business as the cart and the question page need it.
BusinessProfile storyShopBusiness(StoryShop shop) => BusinessProfile.fromJson({
  'id': shop.id,
  'bizId': shop.bizId,
  'businessName': shop.name,
  'logoUrl': shop.logoUrl,
  'category': shop.vertical,
});

/// Why [item] cannot be bought any more, in words, or null when it can.
/// [now] is the story as the server tells it at this moment.
String? storyItemLost(StoryShop? now, StoryShopItem item) {
  if (now == null) return 'This story is no longer available.';
  final present = now.items
      .where((i) => i.kind == item.kind && i.id == item.id)
      .firstOrNull;
  if (present == null) return '${item.name} is no longer on offer.';
  if (present.state == StoryShopState.ready) return null;
  if (present.state == StoryShopState.soldOut) {
    return '${item.name} has just sold out.';
  }
  return now.noticeFor(present) ?? '${item.name} cannot be bought right now.';
}

/// Takes [item] from the story to the checkout. Completes when everything it
/// opened has closed again.
Future<void> buyFromStory(
  BuildContext context,
  WidgetRef ref, {
  required String storyId,
  required StoryShop shop,
  required StoryShopItem item,
}) async {
  final messenger = ScaffoldMessenger.maybeOf(context);
  void say(String text) {
    if (messenger == null || !messenger.mounted) return;
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(azMessage(text));
  }

  final StoryShop? now;
  final BusinessProduct? product;
  try {
    (now, product) = await (
      ref.read(storyActionsProvider).shop(storyId),
      ref.read(businessServiceProvider).getProductById(item.id),
    ).wait;
  } catch (_) {
    say('We could not check this item. Try again.');
    return;
  }
  final lost =
      storyItemLost(now, item) ??
      (product == null ? '${item.name} is no longer on offer.' : null);
  if (lost != null) return say(lost);
  if (!context.mounted) return;

  final choice = await ProductOptionsSheet.show(
    context,
    product: product!,
    actionLabel: shop.vertical == 'FOOD_BEVERAGE' ? 'Order' : 'Buy',
  );
  if (choice == null || !context.mounted) return;
  final added = await addStoreProductToCart(
    context,
    ref,
    business: storyShopBusiness(shop),
    product: product,
    quantity: choice.quantity,
    choice: choice,
    // The checkout opens at once, and says what is in the cart.
    announce: false,
  );
  if (!added || !context.mounted) return;
  await Navigator.of(
    context,
  ).push<void>(MaterialPageRoute(builder: (_) => const CartScreen.external()));
}
