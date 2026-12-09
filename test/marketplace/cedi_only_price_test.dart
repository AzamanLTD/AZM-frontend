// =============================================================================
// A product with no USDC price is unknown, never 0.
//
// Since merchants price in cedis (backend #450) a product's `priceUsdc` can be
// null. The app read a missing priceUsdc as 0: the business card's
// "from …" line was gated on the cheapest USDC price (0 for a cedi-only
// store), the cart could take a line at 0, and the storefront order sheet
// showed "0.00 USDC". Now a missing or zero USDC price is null, the cedi price
// is shown where the server sent one, and a cedi-only product goes into the
// cart at its cedi price: the cart is then a cedi cart, which checkout asks
// the server to price and charge in cedis (currency GHS). Never at 0.
// =============================================================================

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:azaman/marketplace/experiences/restaurant/restaurant_experience.dart';
import 'package:azaman/marketplace/store_price.dart';
import 'package:azaman/models/business_models.dart';
import 'package:azaman/models/product_options.dart';
import 'package:azaman/providers/cart_provider.dart';
import 'package:azaman/utils/az_money.dart';
import 'package:azaman/widgets/business_card.dart';
import 'package:azaman/widgets/marketplace/store_cart_actions.dart';

Map<String, dynamic> _json({Object? priceUsdc, String? priceGhs}) => {
  'id': 'p-1',
  'businessProfileId': 'bp-1',
  'name': 'Waakye',
  'slug': 'waakye',
  'priceUsdc': priceUsdc,
  'priceGhs': priceGhs,
  'totalRevenue': 0,
  'imageUrls': <String>[],
  'isActive': true,
  'totalOrders': 0,
};

BusinessProfile _profile(List<BusinessProduct> products) => BusinessProfile(
  id: 'bp-1',
  bizId: 'BIZ-TEST-1',
  businessName: 'Auntie Ama Chop Bar',
  category: 'FOOD_BEVERAGE',
  isVerified: true,
  isSuspended: false,
  kybStatus: 'VERIFIED',
  totalEscrows: 0,
  completedEscrows: 0,
  userId: 1,
  totalVolume: 0,
  averageRating: 4.5,
  username: 'auntieama',
  products: products,
);

void main() {
  group('BusinessProduct.priceUsdc', () {
    test('missing, null, blank, zero or garbage is unknown (null), not 0', () {
      for (final raw in <Object?>[null, '', '  ', 0, '0', '0.00', 'abc', -1]) {
        final p = BusinessProduct.fromJson(_json(priceUsdc: raw));
        expect(p.priceUsdc, isNull, reason: 'priceUsdc $raw');
        expect(p.knownPriceUsdc, isNull, reason: 'priceUsdc $raw');
      }
      final missing = Map<String, dynamic>.from(_json())..remove('priceUsdc');
      expect(BusinessProduct.fromJson(missing).priceUsdc, isNull);
    });

    test('a real price is read from a number or a Decimal string', () {
      expect(BusinessProduct.fromJson(_json(priceUsdc: 3.1)).priceUsdc, 3.1);
      expect(
        BusinessProduct.fromJson(_json(priceUsdc: '12.50')).priceUsdc,
        12.5,
      );
    });

    test('a product built in code with 0 has no known price', () {
      const p = BusinessProduct(
        id: 'p',
        businessProfileId: 'bp',
        name: 'x',
        slug: 'x',
        priceUsdc: 0,
        totalRevenue: 0,
        imageUrls: [],
        isActive: true,
        totalOrders: 0,
      );
      expect(p.knownPriceUsdc, isNull);
    });

    test('a cedi-only product shows its cedi price; nothing shows 0', () {
      final cedi = BusinessProduct.fromJson(_json(priceGhs: '45.00'));
      expect(StorePrice.of(cedi).label(), AzMoney.ghsExact('45.00'));
      expect(StorePrice.of(cedi).usdc, isNull);
      final none = BusinessProduct.fromJson(_json());
      expect(StorePrice.of(none).label(), StorePrice.unavailable);
    });

    test('storeUsdcPriceOf reads a raw map value the same way', () {
      expect(storeUsdcPriceOf(null), isNull);
      expect(storeUsdcPriceOf(0), isNull);
      expect(storeUsdcPriceOf('0.00'), isNull);
      expect(storeUsdcPriceOf('x'), isNull);
      expect(storeUsdcPriceOf(2.5), 2.5);
      expect(storeUsdcPriceOf('7.25'), 7.25);
    });

    test('options alone are not a price when the product has none', () {
      const groups = <ProductOptionGroup>[];
      expect(configuredUnitPrice(null, groups, const {}), isNull);
      expect(configuredUnitPrice(0, groups, const {}), isNull);
      expect(configuredUnitPrice(4, groups, const {}), 4);
    });

    test('a dish with no price of its own and no USDC price is unknown', () {
      const dish = RestaurantDish(id: 'p-1', name: 'Waakye');
      expect(
        restaurantEffectiveUnitPrice(dish: dish, fallbackPrice: null),
        isNull,
      );
    });
  });

  group('business card', () {
    Future<void> pump(WidgetTester tester, BusinessProfile profile) async {
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            home: Scaffold(
              body: BusinessCard(business: profile, onTap: () {}),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    String allText(WidgetTester tester) => tester
        .widgetList<RichText>(find.byType(RichText))
        .map((r) => r.text.toPlainText())
        .join(' ');

    testWidgets('a cedi-only store shows its cedi "from" price, never 0', (
      tester,
    ) async {
      await pump(
        tester,
        _profile([
          BusinessProduct.fromJson(_json(priceGhs: '45.00')),
          BusinessProduct.fromJson({
            ..._json(priceGhs: '12.35'),
            'id': 'p-2',
            'slug': 'kelewele',
          }),
        ]),
      );
      expect(find.text('from GH₵12.35', findRichText: true), findsOneWidget);
      expect(allText(tester), isNot(contains('from 0')));
      expect(allText(tester), isNot(contains('0.00')));
    });

    testWidgets('a store with no price at all says so, without "from"', (
      tester,
    ) async {
      await pump(tester, _profile([BusinessProduct.fromJson(_json())]));
      expect(
        find.text('Price unavailable', findRichText: true),
        findsOneWidget,
      );
      expect(allText(tester), isNot(contains('from 0')));
    });
  });

  group('cart', () {
    setUp(() => SharedPreferences.setMockInitialValues({}));

    Future<(WidgetRef, BuildContext)> host(WidgetTester tester) async {
      late WidgetRef ref;
      late BuildContext ctx;
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            home: Scaffold(
              body: Consumer(
                builder: (c, r, _) {
                  ref = r;
                  ctx = c;
                  return const SizedBox.shrink();
                },
              ),
            ),
          ),
        ),
      );
      return (ref, ctx);
    }

    testWidgets('a cedi-only product is added and the cart pays in cedis', (
      tester,
    ) async {
      final (ref, context) = await host(tester);
      final added = await addStoreProductToCart(
        context,
        ref,
        business: _profile(const []),
        product: BusinessProduct.fromJson(_json(priceGhs: '45.00')),
      );
      await tester.pump();
      expect(added, isTrue);
      final cart = ref.read(cartProvider);
      expect(cart.items.single.unitPrice, isNull);
      expect(cart.items.single.unitPriceGhs, '45.00');
      expect(cart.paysInCedi, isTrue);
      expect(cart.checkoutCurrency, 'GHS');
    });

    testWidgets('a product with no price at all is not added', (tester) async {
      final (ref, context) = await host(tester);
      final added = await addStoreProductToCart(
        context,
        ref,
        business: _profile(const []),
        product: BusinessProduct.fromJson(_json()),
      );
      await tester.pump();
      expect(added, isFalse);
      expect(ref.read(cartProvider).items, isEmpty);
      expect(
        find.text('Waakye has no price yet, so it cannot be ordered.'),
        findsOneWidget,
      );
    });

    test('a saved line with neither price is dropped on restore', () {
      final state = CartState.fromPersistJson({
        'businessProfileId': 'bp-1',
        'businessName': 'Auntie Ama Chop Bar',
        'items': [
          {
            'productId': 'free',
            'name': 'Waakye',
            'unitPrice': 0,
            'unitPriceGhs': '45.00',
            'quantity': 1,
          },
          {'productId': 'missing', 'name': 'Banku', 'quantity': 1},
          {
            'productId': 'priced',
            'name': 'Kelewele',
            'unitPrice': 2.5,
            'quantity': 2,
          },
        ],
      });
      // The cedi-only line is kept (its USDC 0 read as no USDC price); the
      // line with no price at all is dropped.
      expect(state.items.map((i) => i.productId), ['free', 'priced']);
      expect(state.items.first.unitPrice, isNull);
      // Waakye has no USDC price and Kelewele no cedi price: not one order.
      expect(state.checkoutCurrency, isNull);
    });
  });
}
