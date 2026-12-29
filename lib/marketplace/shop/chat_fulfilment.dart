import 'package:azaman/providers/cart_provider.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/router/route_registry.dart';
import 'package:go_router/go_router.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'shop_fulfilment.dart';

// An unavailable store must never advertise a delivery option in chat.
final _chatOptions = FutureProvider.autoDispose
    .family<ShopFulfilmentOptions, String>(
      (ref, store) => ref.watch(shopFulfilmentApiProvider).storeOptions(store),
    );

/// Update a matching basket without sending an address or placing an order.
class ChatFulfilment extends ConsumerWidget {
  const ChatFulfilment({super.key, required this.businessId});
  final String businessId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cart = ref.watch(cartProvider);
    if (cart.isEmpty ||
        cart.businessProfileId != businessId ||
        cart.isCheckingOut) {
      return const SizedBox.shrink();
    }
    final options = ref.watch(_chatOptions(businessId)).asData?.value;
    if (options == null || (!options.delivery && !options.pickup)) {
      return const SizedBox.shrink();
    }
    final colors = ref.watch(themeProvider).colors;
    Widget choice(String mode, String label) {
      final selected = cart.fulfilment == mode;
      return ChoiceChip(
        key: ValueKey('chat-fulfilment-$mode'),
        selected: selected,
        label: Text(label),
        materialTapTargetSize: MaterialTapTargetSize.padded,
        backgroundColor: colors.background,
        selectedColor: colors.textPrimary,
        labelStyle: TextStyle(
          color: selected ? colors.background : colors.textPrimary,
        ),
        showCheckmark: false,
        onSelected: (_) =>
            ref.read(cartProvider.notifier).chooseFulfilment(businessId, mode),
      );
    }

    return Semantics(
      container: true,
      label: 'How to receive this basket',
      child: Wrap(
        crossAxisAlignment: WrapCrossAlignment.center,
        alignment: WrapAlignment.center,
        spacing: 8,
        children: [
          TextButton(
            key: const ValueKey('chat-review-basket'),
            style: TextButton.styleFrom(
              minimumSize: const Size(48, 48),
              foregroundColor: colors.textPrimary,
            ),
            onPressed: () async {
              // A tap can land between a basket switch and the next frame.
              final current = ref.read(cartProvider);
              if (current.businessProfileId != businessId ||
                  current.isEmpty ||
                  current.isCheckingOut) {
                return;
              }
              await context.push<void>(AzRoutes.cart);
              if (context.mounted) ref.invalidate(_chatOptions(businessId));
            },
            child: Text('Basket (${cart.itemCount})'),
          ),
          if (options.pickup && options.delivery) ...[
            choice('PICKUP', 'Pickup'),
            choice('DELIVERY', 'Delivery'),
          ] else
            Text(
              options.pickup ? 'Pickup only' : 'Delivery only',
              style: TextStyle(color: colors.textSecondary),
            ),
        ],
      ),
    );
  }
}
