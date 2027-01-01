// =============================================================================
// EAT ORDERING — what a tap on a dish does.
//
// One tap adds the dish to the basket. A dish that needs a choice first (a
// size, a required side) opens its options instead, and adds once they're
// picked. At a table, the dish goes to the table's bill after one confirm,
// because that sends it to the kitchen.
//
// Prices come from the same helpers the menu book uses
// (restaurantEffectiveUnitPrice / …Ghs), and an unknown price never makes a
// basket line. A basket from another store is never thrown away: the member
// can keep it for later and start here.
// =============================================================================

import 'package:azaman/widgets/az_message.dart';
import 'dart:async';

import 'package:flutter/foundation.dart' show kReleaseMode;
import 'package:azaman/storefront/providers/storefront_provider.dart';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:azaman/marketplace/experiences/restaurant/eat_item_sheet.dart';
import 'package:azaman/marketplace/experiences/restaurant/restaurant_experience.dart';
import 'package:azaman/marketplace/experiences/restaurant/restaurant_order_mode.dart';
import 'package:azaman/marketplace/shop/confirmed_fulfilment.dart';
import 'package:azaman/models/business_models.dart';
import 'package:azaman/models/marketplace_extensions_models.dart';
import 'package:azaman/providers/cart_provider.dart';
import 'package:azaman/providers/marketplace_extensions_provider.dart';
import 'package:azaman/providers/saved_carts_provider.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/utils/azaman_haptics.dart';
import 'package:azaman/widgets/azaman_sheet.dart';
import 'package:hugeicons_pro/hugeicons.dart';

/// The cart preset the restaurant tray uses.
const String eatTrayPreset = 'DINING_JOURNEY';

class EatOrdering {
  EatOrdering({
    required this.ref,
    required this.business,
    required this.dishes,
    required this.mode,
    required this.colors,
    this.tab,
    this.checkServices = false,
  });

  final WidgetRef ref;
  final BusinessProfile business;

  /// The restaurant's dish configuration (sizes, option groups), by product
  /// id. A product without one is ordered at its catalogue price.
  final Map<String, RestaurantDish> dishes;
  final RestaurantOrderMode mode;
  final AzamanColors colors;

  /// The customer's open table bill here, when there is one.
  final DineInTab? tab;

  bool get atTable => mode == RestaurantOrderMode.dineIn && tab != null;

  /// A dish sheet can outlive the menu's original service selection.
  /// A confirmed table bill never needs pickup or delivery.
  final bool checkServices;
  String? get serviceIssue {
    if (!checkServices || atTable) return null;
    final state = ref.read(eatOptionsFor(business));
    if (state.isLoading) return 'Checking availability…';
    final options = state.asData?.value;
    if (options == null) return 'Availability could not be confirmed';
    if (!options.pickup && !options.delivery) {
      return business.selfServiceDineIn
          ? 'Scan your table code to order'
          : 'Pickup and delivery unavailable';
    }
    if (mode == RestaurantOrderMode.delivery && !options.delivery ||
        mode == RestaurantOrderMode.takeaway && !options.pickup) {
      return 'Choose an available service on the menu';
    }
    return null;
  }

  bool _blocked(BuildContext context) {
    final issue = serviceIssue;
    if (issue == null) return false;
    _say(context, issue);
    return true;
  }

  /// Whether a tap must open the dish's options before it can be added.
  bool needsChoice(BusinessProduct product) {
    final dish = dishes[product.id];
    if (dish == null) return false;
    return dish.variants.isNotEmpty || dish.optionGroups.any((g) => g.required);
  }

  bool hasOptions(BusinessProduct product) {
    final dish = dishes[product.id];
    return dish != null &&
        (dish.variants.isNotEmpty || dish.optionGroups.isNotEmpty);
  }

  /// How many of [product] are in this store's basket.
  int countInBasket(CartState cart, String productId) {
    if (cart.businessProfileId != business.id) return 0;
    var n = 0;
    for (final item in cart.items) {
      if (item.productId == productId) n += item.quantity;
    }
    return n;
  }

  bool _missingChoices(BuildContext context, BusinessProduct product) {
    if (!product.hasOptions || hasOptions(product)) return false;
    final source = storefrontProductsProvider(business.id);
    if (!ref.read(source).isLoading) ref.invalidate(source);
    _say(context, 'Checking the available choices. Please try again.');
    return true;
  }

  /// A single tap on a dish.
  Future<void> tap(BuildContext context, BusinessProduct product) async {
    if (!product.orderable) {
      AzamanHaptics.warn();
      return;
    }
    if (_blocked(context) || _missingChoices(context, product)) return;
    if (needsChoice(product)) {
      chooseOptions(context, product);
      return;
    }
    await add(context, product, const {}, 1);
  }

  /// Opens the dish's item sheet (choices and quantity); adds it once the
  /// customer presses Add.
  void chooseOptions(
    BuildContext context,
    BusinessProduct product, {
    IconData icon = HugeIconsStroke.restaurant01,
    String? unavailableReason,
    String? unavailableTag,
    String? detailStyle,
    bool showCalories = false,
  }) {
    AzamanHaptics.nav();
    AzamanSheet.showPanel<void>(
      context,
      builder: (sheetContext, scrollController) => EatItemSheet(
        detailStyle: detailStyle,
        showCalories: showCalories,
        product: product,
        dish: dishes[product.id],
        icon: icon,
        colors: colors,
        scrollController: scrollController,
        unavailableReason: unavailableReason ?? serviceIssue,
        unavailableTag: unavailableTag,
        atTable: atTable,
        onAdd: (selections, quantity, note) {
          // The sheet closes itself after onAdd; add on the next frame so
          // the confirm (at a table) opens over the page, not the sheet.
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (context.mounted) {
              add(context, product, selections, quantity, note: note);
            }
          });
        },
      ),
    );
  }

  Future<void> add(
    BuildContext context,
    BusinessProduct product,
    Map<String, String> selections,
    int quantity, {
    String? note,
    VoidCallback? onAdded,
  }) async {
    if (!product.orderable ||
        _blocked(context) ||
        _missingChoices(context, product)) {
      return;
    }
    final dish = dishes[product.id];
    final unitPrice = dish == null
        ? product.knownPriceUsdc
        : restaurantEffectiveUnitPrice(
            dish: dish,
            fallbackPrice: product.priceUsdc,
            selections: selections,
          );
    final unitPriceGhs = dish == null
        ? product.priceGhs
        : restaurantEffectiveUnitPriceGhs(
            dish: dish,
            productPriceGhs: product.priceGhs,
            productPriceUsdc: product.priceUsdc,
            selections: selections,
          );
    if (kReleaseMode && unitPriceGhs == null) {
      _say(context, 'No cedi price is available for these choices.');
      return;
    }
    if (atTable) {
      await _sendToTable(context, product, selections, quantity, note);
      return;
    }
    // Cedi is the restaurant's own price: a dish priced in cedis only goes
    // in at its cedi price, and the basket is then paid in cedis. Only a
    // dish with no price at all is refused.
    final basket = ref.read(cartProvider);
    final probe = basket.businessProfileId == business.id
        ? basket
        : CartState.empty;
    final refusal = probe.refusalFor(
      unitPrice: unitPrice,
      unitPriceGhs: unitPriceGhs,
    );
    if (refusal == 'no price') {
      AzamanHaptics.warn();
      _say(context, 'No price for ${product.name} yet, so it was not added.');
      return;
    }
    if (refusal != null) {
      AzamanHaptics.warn();
      _say(
        context,
        '${product.name} cannot share this basket: one of them is priced in '
        'cedis only. Check out first, then add it.',
      );
      return;
    }

    final tray = ref.read(cartProvider.notifier);
    bool put() {
      final added = tray.addItem(
        businessProfileId: business.id,
        businessName: business.businessName,
        productId: product.id,
        name: product.name,
        unitPrice: unitPrice,
        unitPriceGhs: unitPriceGhs,
        imageUrl: product.primaryImage,
        category: product.category,
        experiencePreset: eatTrayPreset,
        quantity: quantity,
        variants: selections,
        notes: mode.cartNote,
        request: note,
      );
      if (added) tray.markTestingStore(business.id, business.isTesting);
      return added;
    }

    if (put()) {
      onAdded?.call();
      AzamanHaptics.selection();
      return;
    }
    // The basket holds another store's order: keep it, don't lose it.
    final other = ref.read(cartProvider).businessName ?? 'another store';
    AzamanHaptics.warn();
    final choice = await showModalBottomSheet<_Conflict>(
      context: context,
      backgroundColor: colors.surface,
      showDragHandle: true,
      builder: (sheetContext) => _ConflictSheet(other: other, colors: colors),
    );
    if (choice == null || !context.mounted || _blocked(context)) return;
    final cart = ref.read(cartProvider.notifier);
    if (choice == _Conflict.saveAndStart) {
      saveCartForLater(ref);
    } else {
      cart.clearCart();
    }
    if (put()) {
      onAdded?.call();
      AzamanHaptics.selection();
    }
  }

  Future<void> _sendToTable(
    BuildContext context,
    BusinessProduct product,
    Map<String, String> selections,
    int quantity,
    String? note,
  ) async {
    final t = tab!;
    final where = t.tableLabel == null || t.tableLabel!.isEmpty
        ? 'your table'
        : 'table ${t.tableLabel}';
    final ok = await showModalBottomSheet<bool>(
      context: context,
      backgroundColor: colors.surface,
      showDragHandle: true,
      builder: (sheetContext) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Send ${product.name} to $where?',
                style: TextStyle(
                  color: colors.textPrimary,
                  fontSize: 17,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                'It goes on your bill.',
                style: TextStyle(color: colors.textSecondary, fontSize: 13),
              ),
              const SizedBox(height: 16),
              FilledButton(
                key: const Key('eat-send-to-table'),
                onPressed: () => Navigator.pop(sheetContext, true),
                child: const Text('Send it'),
              ),
            ],
          ),
        ),
      ),
    );
    if (ok != true || !context.mounted) return;
    final item = await ref
        .read(dineInTabProvider(t.id).notifier)
        .addItem(
          t.id,
          productId: product.id,
          selection: selections,
          quantity: quantity,
          note: note,
        );
    if (!context.mounted) return;
    if (item == null) {
      AzamanHaptics.warn();
      _say(
        context,
        'Could not send ${product.name}. Please ask your waiter.',
        kind: AzMessageKind.problem,
      );
      return;
    }
    AzamanHaptics.confirm();
    ref.invalidate(myDineInTabsProvider);
    // Some restaurants let a waiter look first; the bill shows which it is.
    _say(
      context,
      '${product.name} is sent. Your bill shows how far it is.',
      kind: AzMessageKind.done,
    );
  }

  void _say(
    BuildContext context,
    String text, {
    AzMessageKind kind = AzMessageKind.care,
  }) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(azMessage(text, kind: kind));
  }
}

enum _Conflict { saveAndStart, replace }

class _ConflictSheet extends StatelessWidget {
  const _ConflictSheet({required this.other, required this.colors});

  final String other;
  final AzamanColors colors;

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Your basket is from $other',
              style: TextStyle(
                color: colors.textPrimary,
                fontSize: 17,
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              'Keep it for later and start a basket here. You can bring it '
              'back from that store any time.',
              style: TextStyle(color: colors.textSecondary, fontSize: 13),
            ),
            const SizedBox(height: 16),
            FilledButton(
              key: const Key('eat-basket-save-and-start'),
              onPressed: () => Navigator.pop(context, _Conflict.saveAndStart),
              child: const Text('Keep it for later'),
            ),
            const SizedBox(height: 8),
            TextButton(
              key: const Key('eat-basket-replace'),
              onPressed: () => Navigator.pop(context, _Conflict.replace),
              child: Text(
                'Empty it and start here',
                style: TextStyle(color: colors.textSecondary),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Fire-and-forget form for gesture callbacks.
void eatTap(EatOrdering ordering, BuildContext context, BusinessProduct p) =>
    unawaited(ordering.tap(context, p));

/// The restaurant's dish configuration (sizes, option groups) by product id,
/// from the storefront product read; products it can't read are left out.
Map<String, RestaurantDish> eatDishesFrom(Map<String, dynamic>? raw) {
  final list = raw?['products'];
  if (list is! List) return const {};
  final out = <String, RestaurantDish>{};
  for (final value in list) {
    if (value is! Map) continue;
    final json = Map<String, dynamic>.from(value);
    final id = json['id']?.toString();
    if (id == null || id.isEmpty) continue;
    out[id] = RestaurantDish.fromBusinessProductJson(json);
  }
  return out;
}

/// The customer's open (or ready-to-pay) bill at [business], if any.
DineInTab? eatTabAt(BusinessProfile business, List<DineInTab> tabs) {
  for (final t in tabs) {
    if (t.businessProfileId == business.id ||
        (t.businessBizId != null && t.businessBizId == business.bizId)) {
      return t;
    }
  }
  return null;
}
