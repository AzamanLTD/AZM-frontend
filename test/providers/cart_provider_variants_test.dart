import 'package:flutter_test/flutter_test.dart';

import 'package:azaman/providers/cart_provider.dart';
import 'package:azaman/marketplace/shop/product_stock.dart';

void main() {
  const rows = [
    {'name': 'M', 'left': 1},
    {'name': 'L', 'left': 2},
    {'name': 'S', 'soldOut': true},
  ];
  test('older listings identify the counted group only when unambiguous', () {
    const names = ['M', 'L', 'S'];
    expect(
      CountedChoices.read({
        'variants': {'Size': names},
        'stockBySize': rows,
      })?.group,
      'Size',
    );
    expect(
      CountedChoices.read({
        'variants': {'Size': names, 'Fit': names},
        'stockBySize': rows,
      }),
      isNull,
    );
  });

  test(
    'a size shares stock across colours and keeps its limit after restore',
    () {
      final cart = CartNotifier();
      final choices = CountedChoices.read({
        'countedGroup': 'Size',
        'stockBySize': rows,
      });
      bool add(String size, String colour) => cart.addItem(
        businessProfileId: 'shop',
        businessName: 'Shop',
        productId: 'shirt',
        name: 'Shirt',
        unitPriceGhs: '45.00',
        stockLimit: 3,
        stockChoices: choices,
        variants: {'Size': size, 'Colour': colour},
      );
      expect(add('M', 'Blue'), isTrue);
      expect(add('M', 'Red'), isFalse);
      expect(add('S', 'Red'), isFalse);
      expect(add('L', 'Red'), isTrue);
      cart.restore(CartState.fromPersistJson(cart.state.toPersistJson()));
      cart.incrementLine(cart.state.items.first.lineKey);
      expect(cart.state.items.first.quantity, 1);
      cart.incrementLine(cart.state.items.last.lineKey);
      expect(cart.state.items.last.quantity, 2);
      expect(add('L', 'Blue'), isFalse);
      expect(
        cart.state.toCheckoutItems().first.containsKey('countedGroup'),
        isFalse,
      );
      expect(
        cart.state.toCheckoutItems().first.containsKey('stockBySize'),
        isFalse,
      );
    },
  );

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

  test('undo cannot reinstate the old stock count after a lower reading', () {
    final cart = CartNotifier();
    bool add(String size, int limit) => cart.addItem(
      businessProfileId: 'shop',
      businessName: 'Shop',
      productId: 'shirt',
      name: 'Shirt',
      unitPriceGhs: '12.00',
      stockLimit: limit,
      variants: {'Size': size},
    );
    expect(add('M', 4), isTrue);
    final removed = cart.state.items.single;
    cart.removeLine(removed.lineKey);
    expect(add('S', 2), isTrue);
    final newer = cart.state.items.single;
    expect(
      cart.restoreLine(
        removed,
        0,
        businessProfileId: 'shop',
        businessName: 'Shop',
        experiencePreset: null,
      ),
      isTrue,
    );
    cart.incrementLine(removed.lineKey);
    expect(cart.state.itemCount, 2);
    cart.removeLine(newer.lineKey);
    cart.restore(CartState.fromPersistJson(cart.state.toPersistJson()));
    cart.updateLineQuantity(removed.lineKey, 3);
    expect(cart.state.itemCount, 1);
    cart.incrementLine(removed.lineKey);
    expect(cart.state.itemCount, 2);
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
