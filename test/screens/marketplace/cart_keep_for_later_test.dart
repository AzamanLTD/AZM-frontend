// =============================================================================
// CART — keeping a basket for later and bringing it back.
//
// The member can set the cart aside from the cart screen; it is kept on the
// device (one per store) and listed on the empty cart, where a tap brings it
// back. Nothing a member put in a basket is lost by switching stores.
// =============================================================================

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:azaman/providers/cart_provider.dart';
import 'package:azaman/providers/saved_carts_provider.dart';
import 'package:azaman/screens/marketplace/cart_screen.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  Future<ProviderContainer> pump(WidgetTester tester) async {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    container
        .read(cartProvider.notifier)
        .addItem(
          businessProfileId: 'biz-1',
          businessName: 'Kitchen',
          productId: 'p1',
          name: 'Jollof',
          unitPrice: 5,
          unitPriceGhs: '85.00',
          quantity: 2,
        );
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: Center(
                child: TextButton(
                  onPressed: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(builder: (_) => const CartScreen()),
                  ),
                  child: const Text('open cart'),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open cart'));
    await tester.pumpAndSettle();
    return container;
  }

  testWidgets('keeps the basket for later and leaves the cart', (tester) async {
    final container = await pump(tester);
    await tester.tap(find.byKey(const Key('cart-keep-for-later')));
    await tester.pumpAndSettle();

    expect(container.read(cartProvider).isEmpty, isTrue);
    final saved = container.read(savedBasketsProvider).single;
    expect(saved.businessProfileId, 'biz-1');
    expect(saved.cart.items.single.quantity, 2);
    expect(find.byType(CartScreen), findsNothing);
    expect(find.text('Your Kitchen basket is kept for later.'), findsOneWidget);
  });

  testWidgets('the empty cart brings a kept basket back with one tap', (
    tester,
  ) async {
    final container = await pump(tester);
    await tester.tap(find.byKey(const Key('cart-keep-for-later')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('open cart'));
    await tester.pumpAndSettle();

    expect(find.text('Kept for later'), findsOneWidget);
    await tester.tap(find.byKey(const Key('cart-saved-biz-1')));
    await tester.pumpAndSettle();

    final cart = container.read(cartProvider);
    expect(cart.businessProfileId, 'biz-1');
    expect(cart.items.single.name, 'Jollof');
    expect(container.read(savedBasketsProvider), isEmpty);
  });
}
