// =============================================================================
// STOREFRONT — GHS listing truth + explicit USDC payable truth
// (final acceptance follow-up, 2026-10-19).
//
// The customer journey traced: Marketplace listing / business card →
// StorefrontScreen catalogue (GET /api/storefront/:bizId/products, now
// carrying the authoritative priceGhs from backend #359) → Add → CartScreen
// (order/checkout confirmation) — plus StorefrontOrderSheet, the direct-order
// confirmation surface.
//
// Pinned contract:
//   • the storefront catalogue card (a browse LISTING) renders ONLY the
//     server-confirmed exact 2dp GHS string, or 'Price unavailable' — the
//     payable priceUsdc figure is never a substitute listing price;
//   • the order/payment confirmation carries the payable amount with its
//     EXPLICIT denomination — 'X USDC', never a bare '$';
//   • where both a GHS listing price and a USDC payable amount appear, they
//     are separate labelled facts — no conversion, no equivalence, no GHS
//     settlement implication.
// =============================================================================

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:azaman/providers/cart_provider.dart';
import 'package:azaman/widgets/floating_cart_bar.dart';
import 'package:azaman/widgets/marketplace/eat_order_bag.dart';
import 'package:azaman/screens/marketplace/cart_screen.dart' show CartScreen;
import 'package:azaman/screens/storefront_order_sheet.dart';
import 'package:azaman/screens/storefront_screen.dart';
import 'package:azaman/storefront/models/storefront_models.dart';
import 'package:azaman/storefront/providers/storefront_provider.dart';
import 'package:azaman/storefront/services/storefront_service.dart';

class _FakeStorefrontService extends StorefrontService {
  _FakeStorefrontService(this.productsPayload);
  final Map<String, dynamic> productsPayload;

  @override
  Future<StorefrontRenderResponse?> renderStorefront(
    String businessProfileId,
  ) async {
    return StorefrontRenderResponse.fromJson(<String, dynamic>{
      'business': productsPayload['business'],
      'theme': <String, dynamic>{},
      'layout': <String, dynamic>{'tiles': <dynamic>[]},
    });
  }

  @override
  Future<Map<String, dynamic>> getStorefrontProducts(
    String businessProfileId,
  ) async {
    return productsPayload;
  }
}

Map<String, dynamic> _product({String? priceGhs}) => {
  'id': 'p1',
  'name': 'Jollof Plate',
  'description': 'Fresh and hot',
  'priceUsdc': 4.2,
  'priceGhs': priceGhs,
  'imageUrls': <String>[],
  'tags': <String>[],
  'preparationMins': 15,
};

Map<String, dynamic> _productsPayload(Map<String, dynamic> product) => {
  'business': {'id': 'bp-1', 'name': 'Test Shop', 'category': 'RETAIL'},
  'hasStorefront': true,
  'products': [product],
};

Future<void> _pumpStorefront(
  WidgetTester tester,
  Map<String, dynamic> product, {
  List<Map<String, dynamic>>? extra,
  String category = 'RETAIL',
  bool external = false,
}) async {
  final fake = _FakeStorefrontService({
    ..._productsPayload(product),
    'business': {'id': 'bp-1', 'name': 'Test Shop', 'category': category},
    if (extra != null) 'collectionProducts': extra,
  });
  await tester.pumpWidget(
    ProviderScope(
      overrides: [storefrontServiceProvider.overrideWithValue(fake)],
      child: MaterialApp(
        home: StorefrontScreen(
          external: external,
          businessProfileId: 'bp-1',
          businessName: 'Test Shop',
        ),
      ),
    ),
  );
  for (var i = 0; i < 30; i++) {
    await tester.pump(const Duration(milliseconds: 16));
  }
  // The products section is a lazily-built sliver below the fold — drag the
  // screen's scroll view until it is built and visible.
  for (var i = 0; i < 10; i++) {
    if (tester.any(find.text('Jollof Plate'))) break;
    await tester.drag(
      find.byType(CustomScrollView).first,
      const Offset(0, -300),
    );
    await tester.pump(const Duration(milliseconds: 100));
  }
}

void main() {
  for (final category in ['FOOD_BEVERAGE', 'RESTAURANT', 'HOSPITALITY']) {
    testWidgets('shared $category never shows another store basket', (
      tester,
    ) async {
      await _pumpStorefront(
        tester,
        _product(priceGhs: '12.50'),
        category: category,
        external: true,
      );
      final scope = ProviderScope.containerOf(
        tester.element(find.byType(StorefrontScreen)),
        listen: false,
      );
      final cart = scope.read(cartProvider.notifier);
      cart.addItem(
        businessProfileId: 'another',
        businessName: 'Another store',
        productId: 'p1',
        name: 'Other product',
        unitPriceGhs: '25.00',
      );
      await tester.pumpAndSettle();
      expect(find.byType(FloatingCartBar), findsNothing);
      expect(find.byType(EatOrderBag), findsNothing);
      cart.clearCart();
      await tester.pump();
      await tester.ensureVisible(find.text('Add'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Add'));
      await tester.pumpAndSettle();
      expect(scope.read(cartProvider).businessProfileId, 'bp-1');
      if (category == 'HOSPITALITY') {
        expect(find.byType(FloatingCartBar), findsOneWidget);
        expect(find.byType(EatOrderBag), findsNothing);
      } else {
        expect(find.byType(FloatingCartBar), findsNothing);
        expect(
          tester.widget<EatOrderBag>(find.byType(EatOrderBag)).retail,
          isFalse,
        );
        expect(scope.read(cartProvider).experiencePreset, 'DINING_JOURNEY');
        await tester.tap(
          find.byKey(const ValueKey('restaurant-tray-rail-collapsed')),
        );
        await tester.pumpAndSettle();
        final screen = tester.widget<CartScreen>(find.byType(CartScreen));
        expect(screen.external, isTrue);
        expect(screen.fromFloatingBag, isTrue);
        expect(
          find.byKey(const ValueKey('bag-dismiss-handle')),
          findsOneWidget,
        );
        expect(find.text('Proceed to checkout'), findsOneWidget);
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        expect(find.byType(CartScreen), findsNothing);
      }
      cart.clearCart();
    });
  }

  testWidgets(
    'shared Shop links show a draggable bag only for the current store',
    (tester) async {
      await _pumpStorefront(tester, _product(priceGhs: '12.50'));
      final scope = ProviderScope.containerOf(
        tester.element(find.byType(StorefrontScreen)),
        listen: false,
      );
      final cart = scope.read(cartProvider.notifier);
      bool add(String store) => cart.addItem(
        businessProfileId: store,
        businessName: 'Test Shop',
        productId: 'p1',
        name: 'Jollof Plate',
        unitPriceGhs: '12.50',
        stockLimit: 1,
      );
      final bag = find.byKey(const ValueKey('restaurant-tray-rail-collapsed'));
      expect(add('other'), isTrue);
      await tester.pump();
      expect(bag, findsNothing);
      cart.clearCart();
      expect(add('bp-1'), isTrue);
      await tester.pump();
      expect(bag, findsOneWidget);
      final start = tester.getTopLeft(bag);
      final gesture = await tester.startGesture(tester.getCenter(bag));
      await gesture.moveBy(const Offset(-32, -32));
      await tester.pump();
      await gesture.moveBy(const Offset(-88, -88));
      await tester.pump();
      await gesture.up();
      await tester.pumpAndSettle();
      expect(tester.getTopLeft(bag), isNot(start));
      expect(add('bp-1'), isFalse);
      cart.clearCart();
      await tester.pump();
      expect(bag, findsNothing);
    },
  );

  testWidgets(
    'Browse and Order includes a pick outside the default page once',
    (tester) async {
      final late = {
        ..._product(priceGhs: '36.20'),
        'id': 'p73',
        'name': 'Later product',
      };
      await _pumpStorefront(
        tester,
        _product(priceGhs: '12.50'),
        extra: [late, late],
      );
      expect(find.text('Later product'), findsOneWidget);
      expect(find.text('GH₵36.20'), findsOneWidget);
      expect(find.text('2 items'), findsOneWidget);
    },
  );
  testWidgets(
    'storefront catalogue card: confirmed GHS price is displayed exactly — '
    'never the priceUsdc figure, never a bare \$',
    (tester) async {
      await _pumpStorefront(tester, _product(priceGhs: '25.50'));

      expect(
        find.text('GH₵25.50'),
        findsOneWidget,
        reason: 'exact server 2dp string verbatim',
      );
      expect(find.text('Price unavailable'), findsNothing);
      // The payable priceUsdc (4.2) never renders as the listing price.
      expect(find.text('\$4.20'), findsNothing);
      expect(
        find.text('4.20 USDC'),
        findsNothing,
        reason: 'browse listing is GHS-only',
      );
    },
  );

  testWidgets(
    'storefront catalogue card: missing GHS renders "Price unavailable" — no USDC substitute',
    (tester) async {
      await _pumpStorefront(tester, _product(priceGhs: null));

      expect(find.text('Price unavailable'), findsOneWidget);
      expect(find.text('GH₵'), findsNothing);
      expect(find.text('\$4.20'), findsNothing);
      expect(find.text('4.20'), findsNothing);
    },
  );

  testWidgets(
    'order sheet: payable amount carries the EXPLICIT USDC denomination; the '
    'GHS listing price is a separate labelled fact',
    (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            home: Scaffold(
              body: StorefrontOrderSheet(
                businessProfileId: 'bp-1',
                businessName: 'Test Shop',
                product: _product(priceGhs: '25.50'),
              ),
            ),
          ),
        ),
      );
      await tester.pump();

      // Payable rail truth: explicit denomination everywhere the order
      // amount appears — never a bare '$'. The exact payable string renders
      // on the header row AND the Total value.
      expect(
        find.text('4.20 USDC'),
        findsNWidgets(2),
        reason: 'header + total payable amounts',
      );
      expect(find.textContaining('\$'), findsNothing);
      // The GHS listing price: a SEPARATE labelled fact, never an
      // equivalence or conversion of the payable amount.
      expect(find.text('Listed: GH₵25.50'), findsOneWidget);
      expect(find.text('Place Order · 4.20 USDC'), findsOneWidget);
      expect(find.textContaining('Total:'), findsOneWidget);
    },
  );

  testWidgets(
    'order sheet: no GHS listing price → only the explicit USDC payable '
    'truth, no invented or converted GHS figure',
    (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            home: Scaffold(
              body: StorefrontOrderSheet(
                businessProfileId: 'bp-1',
                businessName: 'Test Shop',
                product: _product(priceGhs: null),
              ),
            ),
          ),
        ),
      );
      await tester.pump();

      expect(find.textContaining('4.20 USDC'), findsWidgets);
      expect(
        find.textContaining('GH₵'),
        findsNothing,
        reason: 'absent listing price is never invented',
      );
      expect(find.textContaining('\$'), findsNothing);
    },
  );

  testWidgets(
    'listing-to-order journey: Add puts the USDC rail amount in the cart; the '
    'cart confirmation labels every amount USDC explicitly',
    (tester) async {
      final showCart = ValueNotifier<bool>(false);
      addTearDown(showCart.dispose);
      final fake = _FakeStorefrontService(
        _productsPayload(_product(priceGhs: '25.50')),
      );

      // ONE scope across the whole journey: the cart the Add button fills
      // is the same cart the checkout confirmation reads.
      await tester.pumpWidget(
        ProviderScope(
          overrides: [storefrontServiceProvider.overrideWithValue(fake)],
          child: ValueListenableBuilder<bool>(
            valueListenable: showCart,
            builder: (context, cart, _) => MaterialApp(
              home: cart
                  ? const CartScreen()
                  : const StorefrontScreen(
                      businessProfileId: 'bp-1',
                      businessName: 'Test Shop',
                    ),
            ),
          ),
        ),
      );
      for (var i = 0; i < 30; i++) {
        await tester.pump(const Duration(milliseconds: 16));
      }

      // The journey starts at the listing: authoritative GHS, not USDC.
      for (var i = 0; i < 10; i++) {
        if (tester.any(find.text('GH₵25.50'))) break;
        await tester.drag(
          find.byType(CustomScrollView).first,
          const Offset(0, -300),
        );
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(find.text('GH₵25.50'), findsOneWidget);

      // Tap Add on the listing card (drag once more so the card's bottom
      // row — price + Add button — is fully within the viewport).
      for (var i = 0; i < 6; i++) {
        final rect = tester.getRect(find.text('Add'));
        final size = tester.view.physicalSize / tester.view.devicePixelRatio;
        if (rect.bottom < size.height && rect.top > 0) break;
        await tester.drag(
          find.byType(CustomScrollView).first,
          const Offset(0, -200),
        );
        await tester.pump(const Duration(milliseconds: 100));
      }
      await tester.tap(find.text('Add'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.text('Jollof Plate added to cart'), findsOneWidget);

      // The cart carries the payable rail amount (priceUsdc) — financial
      // semantics unchanged.
      final container = ProviderScope.containerOf(
        tester.element(find.text('Jollof Plate added to cart')),
      );
      final cartState = container.read(cartProvider);
      expect(cartState.items, hasLength(1));
      expect(cartState.items.single.unitPrice, 4.2);

      // The order/checkout confirmation (CartScreen) labels the payable
      // amounts with their explicit denomination — never a bare '$'.
      showCart.value = true;
      await tester.pumpAndSettle();
      expect(find.textContaining('4.20 USDC'), findsWidgets);
      expect(find.textContaining('\$'), findsNothing);
    },
  );
}
