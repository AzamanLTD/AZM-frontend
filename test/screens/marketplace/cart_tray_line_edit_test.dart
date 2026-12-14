// The order tray: change a line's quantity or take it off before sending.
// Everything is local until the order is sent; a removed line can be put back.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:azaman/providers/cart_provider.dart';
import 'package:azaman/screens/marketplace/cart_screen.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  Future<ProviderContainer> pump(WidgetTester tester) async {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final cart = container.read(cartProvider.notifier);
    for (final (id, name, price) in [
      ('p1', 'Jollof', '85.00'),
      ('p2', 'Kelewele', '25.00'),
    ]) {
      cart.addItem(
        businessProfileId: 'biz-1',
        businessName: 'Kitchen',
        experiencePreset: 'DINING_JOURNEY',
        productId: id,
        name: name,
        unitPrice: 5,
        unitPriceGhs: price,
        quantity: 2,
      );
    }
    tester.view
      ..physicalSize = const Size(420, 2400)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(home: CartScreen()),
      ),
    );
    await tester.pumpAndSettle();
    return container;
  }

  testWidgets('a line shows its cedi total and has 48dp controls', (
    tester,
  ) async {
    await pump(tester);
    expect(
      tester.widget<Text>(find.byKey(const Key('cart-line-total-p1'))).data,
      contains('170.00'),
    );
    for (final key in ['cart-inc-p1', 'cart-dec-p1', 'cart-remove-p1']) {
      final size = tester.getSize(find.byKey(Key(key)));
      expect(size.width, greaterThanOrEqualTo(48), reason: key);
      expect(size.height, greaterThanOrEqualTo(48), reason: key);
    }
  });

  testWidgets('quantity changes and removal are local; Undo puts it back', (
    tester,
  ) async {
    final container = await pump(tester);
    await tester.tap(find.byKey(const Key('cart-inc-p1')));
    await tester.pumpAndSettle();
    expect(container.read(cartProvider).items.first.quantity, 3);
    await tester.tap(find.byKey(const Key('cart-dec-p1')));
    await tester.pumpAndSettle();
    expect(container.read(cartProvider).items.first.quantity, 2);

    await tester.tap(find.byKey(const Key('cart-remove-p1')));
    await tester.pumpAndSettle();
    expect(container.read(cartProvider).items.map((i) => i.productId), ['p2']);
    expect(find.text('Removed Jollof'), findsOneWidget);

    await tester.tap(find.text('Undo'));
    await tester.pumpAndSettle();
    final items = container.read(cartProvider).items;
    expect(items.map((i) => i.productId), ['p1', 'p2']);
    expect(items.first.quantity, 2);
  });

  testWidgets('Undo after removing the last line restores the store too', (
    tester,
  ) async {
    final container = await pump(tester);
    container.read(cartProvider.notifier).removeLine('p2');
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('cart-remove-p1')));
    await tester.pumpAndSettle();
    expect(container.read(cartProvider).isEmpty, isTrue);
    expect(container.read(cartProvider).businessProfileId, isNull);
    await tester.tap(find.text('Undo'));
    await tester.pumpAndSettle();
    final cart = container.read(cartProvider);
    expect(cart.items.single.productId, 'p1');
    expect(cart.businessProfileId, 'biz-1');
    expect(cart.experiencePreset, 'DINING_JOURNEY');
  });
}
