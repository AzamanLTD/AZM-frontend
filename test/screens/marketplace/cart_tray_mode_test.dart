// The restaurant tray follows the way of ordering the member chose on the
// menu, and lets them change it: a pickup order does not ask where it should
// arrive, and a delivery goes to one of their saved addresses, never without.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:azaman/marketplace/shop/shop_fulfilment.dart';
import 'package:azaman/providers/cart_provider.dart';
import 'package:azaman/screens/marketplace/cart_screen.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  Future<void> pump(WidgetTester tester, {String? note}) async {
    final container = ProviderContainer(
      // Somebody with no address kept yet.
      overrides: [
        savedAddressesProvider.overrideWith((ref) async => const []),
      ],
    );
    addTearDown(container.dispose);
    container
        .read(cartProvider.notifier)
        .addItem(
          businessProfileId: 'biz-1',
          businessName: 'Kitchen',
          experiencePreset: 'DINING_JOURNEY',
          productId: 'p1',
          name: 'Jollof',
          unitPrice: 5,
          unitPriceGhs: '85.00',
          quantity: 1,
          notes: note,
        );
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
  }

  testWidgets('a pickup tray says pickup and asks for no address', (
    tester,
  ) async {
    await pump(tester);
    expect(find.textContaining('Pickup order'), findsOneWidget);
    expect(find.textContaining('table order'), findsNothing);
    expect(find.text('Pickup or delivery'), findsOneWidget);
    expect(find.byKey(const ValueKey('cart-directions')), findsNothing);
  });

  testWidgets('a delivery tray says delivery and asks where it should go', (
    tester,
  ) async {
    await pump(tester, note: 'Delivery');
    expect(find.textContaining('Delivery order'), findsOneWidget);
    expect(find.byKey(const ValueKey('cart-directions')), findsOneWidget);
    expect(find.text('Directions for the rider (optional)'), findsOneWidget);
  });

  testWidgets('a delivery tray will not send without an address', (
    tester,
  ) async {
    await pump(tester, note: 'Delivery');
    await tester.tap(find.textContaining('Send order'));
    await tester.pump();
    expect(find.text('Choose where to deliver.'), findsOneWidget);
  });
}
