import 'package:flutter_test/flutter_test.dart';

import 'package:azaman/providers/cart_provider.dart';

void main() {
  test('stock is shared by all options, survives saving, and stays local', () {
    final cart = CartNotifier();
    bool add(String size, int units, [int? limit]) => cart.addItem(
      businessProfileId: 'shop',
      businessName: 'Shop',
      productId: 'shirt',
      name: 'Shirt',
      unitPriceGhs: '12.00',
      quantity: units,
      stockLimit: limit,
      variants: {'Size': size},
    );
    expect(add('M', 3, 2), isFalse);
    expect(add('M', 1, 2), isTrue);
    expect(add('S', 1), isTrue);
    expect(add('L', 1), isFalse);
    expect(add('M', 1, 2), isFalse);
    cart.restore(CartState.fromPersistJson(cart.state.toPersistJson()));
    final first = cart.state.items.first;
    cart.incrementLine(first.lineKey);
    cart.updateLineQuantity(first.lineKey, 5);
    expect(cart.state.itemCount, 2);
    expect(cart.state.canIncrease(first), isFalse);
    expect(
      cart.state.toCheckoutItems().first.containsKey('stockLimit'),
      isFalse,
    );
    cart.removeLine(first.lineKey);
    cart.incrementLine(cart.state.items.single.lineKey);
    expect(cart.state.itemCount, 2);
    expect(
      cart.restoreLine(
        first,
        0,
        businessProfileId: 'shop',
        businessName: 'Shop',
        experiencePreset: null,
      ),
      isFalse,
    );
    expect(cart.state.remainingStock('another', 'shirt', 1), 1);
  });

  test('different selections remain separate cart lines', () {
    final cart = CartNotifier();
    cart.clearCart();

    expect(
      cart.addItem(
        businessProfileId: 'bp-1',
        businessName: 'Restaurant',
        productId: 'dish-1',
        name: 'Jollof Rice',
        unitPrice: 12,
        variants: const {'size': 'Large', 'Sauce': 'Pepper'},
      ),
      isTrue,
    );
    expect(
      cart.addItem(
        businessProfileId: 'bp-1',
        businessName: 'Restaurant',
        productId: 'dish-1',
        name: 'Jollof Rice',
        unitPrice: 10,
        variants: const {'size': 'Regular', 'Sauce': 'Pepper'},
      ),
      isTrue,
    );

    expect(cart.state.items, hasLength(2));
    expect(cart.state.items[0].lineKey, isNot(cart.state.items[1].lineKey));
  });

  test('same selections increment the existing cart line', () {
    final cart = CartNotifier();
    cart.clearCart();

    cart.addItem(
      businessProfileId: 'bp-1',
      businessName: 'Restaurant',
      productId: 'dish-1',
      name: 'Jollof Rice',
      unitPrice: 12,
      variants: const {'Sauce': 'Pepper'},
    );
    cart.addItem(
      businessProfileId: 'bp-1',
      businessName: 'Restaurant',
      productId: 'dish-1',
      name: 'Jollof Rice',
      unitPrice: 12,
      quantity: 2,
      variants: const {'Sauce': 'Pepper'},
    );

    expect(cart.state.items, hasLength(1));
    expect(cart.state.items.single.quantity, 3);
  });

  test('line quantity and removal can target one configured line', () {
    final cart = CartNotifier();
    cart.clearCart();
    cart.addItem(
      businessProfileId: 'bp-1',
      businessName: 'Restaurant',
      productId: 'dish-1',
      name: 'Jollof Rice',
      unitPrice: 12,
      variants: const {'size': 'Large'},
    );
    cart.addItem(
      businessProfileId: 'bp-1',
      businessName: 'Restaurant',
      productId: 'dish-1',
      name: 'Jollof Rice',
      unitPrice: 10,
      variants: const {'size': 'Regular'},
    );
    final regularKey = cart.state.items.last.lineKey;

    cart.updateLineQuantity(regularKey, 4);
    expect(cart.state.items.last.quantity, 4);
    cart.removeLine(regularKey);
    expect(cart.state.items, hasLength(1));
    expect(cart.state.items.single.variants['size'], 'Large');
  });

  test('checkout serialization preserves configured selections', () {
    final cart = CartNotifier();
    cart.clearCart();
    cart.addItem(
      businessProfileId: 'bp-1',
      businessName: 'Restaurant',
      productId: 'dish-1',
      name: 'Jollof Rice',
      unitPrice: 18.5,
      quantity: 2,
      variants: const {'size': 'Large', 'Extras': 'Egg, Plantain'},
    );

    expect(cart.state.toCheckoutItems(), [
      {
        'productId': 'dish-1',
        'quantity': 2,
        'variants': {'size': 'Large', 'Extras': 'Egg, Plantain'},
      },
    ]);
  });
}
