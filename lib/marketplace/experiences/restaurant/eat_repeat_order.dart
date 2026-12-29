import 'dart:convert';

import 'package:azaman/models/business_models.dart';
import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/providers/cart_provider.dart';
import 'package:azaman/router/route_registry.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/storefront/providers/storefront_provider.dart';
import 'package:azaman/widgets/azaman_confirm_sheet.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'eat_ordering.dart' show eatTrayPreset;
import 'restaurant_experience.dart';

/// Rebuild the entire meal from live dishes or refuse the repeat. Historical
/// prices, delivery details and kitchen requests never enter the new basket.
CartState? repeatMeal({
  required String orderId,
  required String storeId,
  required Map order,
  required Map menu,
}) {
  final store = menu['business'];
  final previous = order['store'];
  final rows = order['items'];
  if (storeId.isEmpty ||
      orderId.isEmpty ||
      order['id'] != orderId ||
      previous is! Map ||
      previous['id'] != storeId ||
      !(const ['COMPLETED', 'FULFILLED'].contains(order['status']) ||
          (order['status'] == 'DELIVERED' &&
              order['stage'] == 'HANDED_OVER')) ||
      store is! Map ||
      store['id'] != storeId ||
      store['category'] != 'FOOD_BEVERAGE' ||
      store['isPausedByOwner'] != false ||
      store['name'] is! String ||
      (store['name'] as String).trim().isEmpty ||
      rows is! List ||
      rows.isEmpty ||
      rows.length > 50 ||
      menu['products'] is! List) {
    return null;
  }
  final products = [
    ...menu['products'] as List,
    if (menu['collectionProducts'] is List)
      ...menu['collectionProducts'] as List,
  ];
  final items = <CartItem>[];
  final basket = CartState(
    businessProfileId: storeId,
    businessName: store['name'] as String,
    isTesting: store['isTesting'] == true,
    experiencePreset: eatTrayPreset,
    items: items,
  );
  for (final row in rows) {
    if (row is! Map) {
      return null;
    }
    final id = row['productId'],
        quantity = row['quantity'],
        options = row['options'];
    if (id is! String ||
        id.isEmpty ||
        quantity is! int ||
        quantity < 1 ||
        quantity > 99 ||
        options is! List) {
      return null;
    }
    final matching = products.whereType<Map>().where((p) => p['id'] == id);
    if (matching.length != 1) {
      return null;
    }
    final raw = Map<String, dynamic>.from(matching.single);
    if (raw['isAvailable'] != true ||
        (raw['businessProfileId'] != null &&
            raw['businessProfileId'] != storeId)) {
      return null;
    }
    final product = BusinessProduct.fromJson(raw);
    final dish = RestaurantDish.fromBusinessProductJson(raw);
    if (!product.orderable || !dish.available || product.name.trim().isEmpty) {
      return null;
    }
    final choices = <String, String>{};
    for (final option in options) {
      if (option is! Map) {
        return null;
      }
      final key = option['name'], value = option['value'];
      if (key is! String ||
          value is! String ||
          value.trim().isEmpty ||
          choices.containsKey(key)) {
        return null;
      }
      choices[key] = value;
    }
    final allowed = <String>{};
    if (dish.variants.isNotEmpty) {
      if (dish.variants.where((v) => v.name == choices['size']).length != 1) {
        return null;
      }
      allowed.add('size');
    }
    for (final group in dish.optionGroups) {
      if (!allowed.add(group.name)) {
        return null;
      }
      final selection = choices[group.name];
      if (selection == null) {
        if (group.required) {
          return null;
        }
        continue;
      }
      final names = selection.split(',').map((n) => n.trim()).toList();
      if (names.length > group.maxSelection ||
          names.toSet().length != names.length ||
          names.any(
            (n) =>
                n.isEmpty ||
                group.options.where((o) => o.name == n).length != 1,
          )) {
        return null;
      }
    }
    if (choices.keys.any((key) => !allowed.contains(key))) {
      return null;
    }
    final price = restaurantEffectiveUnitPriceGhs(
      dish: dish,
      productPriceGhs: product.priceNow,
      productPriceUsdc: product.priceUsdc,
      selections: choices,
    );
    final bySize = product.stock.choices;
    if (price == null ||
        (bySize != null && !bySize.limits.containsKey(choices[bySize.group]))) {
      return null;
    }
    final limit =
        product.stock.left ??
        (raw['stockQty'] is int ? raw['stockQty'] as int : null);
    final left = basket.remainingStock(storeId, id, limit, bySize, choices);
    if (left != null && quantity > left) {
      return null;
    }
    final item = CartItem(
      productId: id,
      name: product.name,
      unitPriceGhs: price,
      quantity: quantity,
      stockLimit: limit,
      stockChoices: bySize,
      imageUrl: product.primaryImage,
      variants: choices,
      category: product.category,
    );
    if (items.any((i) => i.lineKey == item.lineKey)) {
      return null;
    }
    items.add(item);
  }
  return basket;
}

class RepeatMealButton extends ConsumerStatefulWidget {
  const RepeatMealButton({
    super.key,
    required this.orderId,
    required this.storeId,
    required this.onMenu,
  });
  final String orderId;
  final String storeId;
  final VoidCallback onMenu;
  @override
  ConsumerState<RepeatMealButton> createState() => _RepeatMealButtonState();
}

class _RepeatMealButtonState extends ConsumerState<RepeatMealButton> {
  bool busy = false;
  String? error;

  Future<void> repeat() async {
    if (busy) {
      return;
    }
    final member = ref.read(authProvider).user;
    final original = ref.read(cartProvider);
    if (member == null) {
      return;
    }
    final orderId = widget.orderId, storeId = widget.storeId;
    bool current() =>
        mounted &&
        widget.orderId == orderId &&
        widget.storeId == storeId &&
        identical(member, ref.read(authProvider).user) &&
        ModalRoute.of(context)?.isCurrent == true;
    if (original.isCheckingOut || !original.isEmpty) {
      setState(
        () => error =
            'Your bag already has items. Review it before repeating this meal.',
      );
      return;
    }
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final api = ref.read(apiClientProvider);
      final response = await api.get(
        '/me/shop-orders/${Uri.encodeComponent(orderId)}',
      );
      if (!mounted || !current()) {
        return;
      }
      final result = jsonDecode(response.body);
      if (response.statusCode != 200 ||
          result is! Map ||
          result['success'] != true ||
          result['order'] is! Map) {
        throw const FormatException();
      }
      final menu = await ref
          .read(storefrontServiceProvider)
          .getStorefrontProducts(storeId);
      if (!mounted || !current()) {
        return;
      }
      final basket = repeatMeal(
        orderId: orderId,
        storeId: storeId,
        order: result['order'] as Map,
        menu: menu,
      );
      if (basket == null) {
        setState(
          () => error =
              'We couldn’t match the whole meal to the current menu. Nothing was added.',
        );
        return;
      }
      final add = await AzamanConfirmSheet.show(
        context,
        title: 'Order from ${basket.businessName} again?',
        message: [
          for (final item in basket.items)
            '${item.quantity} × ${item.name}${item.variants.isEmpty ? "" : " · ${item.variants.values.join(", ")}"} · GH₵${item.lineTotalGhs}',
          'Current subtotal · GH₵${basket.subtotalGhs}',
          '',
          'Choose pickup or delivery again. Add any allergy or kitchen instructions again before checkout.',
        ].join('\n'),
        confirmLabel: 'Add to bag',
        confirmKey: const ValueKey('meal-repeat-confirm'),
      );
      if (add != true || !mounted || !current()) {
        return;
      }
      if (!identical(original, ref.read(cartProvider))) {
        setState(() => error = 'Your bag changed. Review it first.');
        return;
      }
      final router = GoRouter.of(context);
      ref.read(cartProvider.notifier).restore(basket);
      Navigator.of(context).pop();
      router.push(AzRoutes.cart);
    } catch (failure) {
      if (failure is FlutterError) rethrow;
      if (mounted) {
        setState(
          () => error = 'Could not check the meal. Try again or open the menu.',
        );
      }
    } finally {
      if (mounted) {
        setState(() => busy = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      if (error != null) Text(error!),
      FilledButton(
        onPressed: busy ? null : repeat,
        child: Text(busy ? 'Checking menu…' : 'Order again'),
      ),
      TextButton(
        onPressed: busy ? null : widget.onMenu,
        child: const Text('Open menu'),
      ),
    ],
  );
}
