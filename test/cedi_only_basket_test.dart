// A dish priced in cedis only goes into the basket at its cedi price, and
// the basket is then priced and paid in cedis. It used to be refused with
// "No price … so it was not added" because the basket needed a USDC price.
//
//   • Eat: one tap adds a cedi-only dish; the basket reads GH₵.
//   • A cedi-only dish and a dish with no cedi price cannot share a basket
//     (one order is paid in one currency); the basket is left as it was.
//   • The cart keeps a cedi-only line across restarts; a line with no price
//     at all is still dropped.
//   • Checkout asks the server for a cedi order (currency GHS).
//   • A cedi order's payment shows its cedi amount and fee, never USDC.
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:azaman/marketplace/experiences/restaurant/eat_menu.dart';
import 'package:azaman/marketplace/experiences/restaurant/eat_ordering.dart';
import 'package:azaman/marketplace/experiences/restaurant/eat_serving_state.dart';
import 'package:azaman/marketplace/experiences/restaurant/restaurant_order_mode.dart';
import 'package:azaman/marketplace/menu/menu_document.dart';
import 'package:azaman/models/business_models.dart';
import 'package:azaman/providers/cart_provider.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/storefront/services/storefront_service.dart';
import 'package:azaman/utils/az_money.dart';
import 'package:azaman/widgets/marketplace/store_order_pay.dart';

import 'support/money_access_test_support.dart';

final _noon = DateTime(2026, 12, 8, 12);

BusinessProduct _dish(String id, {double? usdc, String? ghs}) =>
    BusinessProduct.fromJson({
      'id': id,
      'businessProfileId': 'biz-1',
      'name': 'Dish $id',
      'slug': id,
      if (usdc != null) 'priceUsdc': usdc,
      if (ghs != null) 'priceGhs': ghs,
      'isActive': true,
    });

final _business = BusinessProfile.fromJson({
  'id': 'biz-1',
  'bizId': 'BIZ-1',
  'businessName': 'Kitchen',
  'category': 'FOOD_BEVERAGE',
});

Future<ProviderContainer> _pump(
  WidgetTester tester,
  List<BusinessProduct> dishes,
) async {
  final container = ProviderContainer();
  addTearDown(container.dispose);
  final colors = ThemeProvider.getColors(AzamanTheme.dark);
  final data = EatMenuData.of(
    MenuDocument.build(
      sections: [
        CatalogSection(
          id: 'l',
          businessProfileId: 'biz-1',
          name: 'Lunch',
          displayOrder: 0,
          isActive: true,
          products: dishes,
        ),
      ],
      uncategorised: const [],
      dishesById: const {},
      now: _noon,
    ),
  );
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        home: Scaffold(
          body: Consumer(
            builder: (context, ref, _) {
              final config = EatPageConfig(
                business: _business,
                data: data,
                serving: EatServingState.of(
                  menu: MenuDocument.build(
                    sections: const [],
                    uncategorised: const [],
                    dishesById: const {},
                    now: _noon,
                  ),
                  location: null,
                  now: _noon,
                ),
                ordering: EatOrdering(
                  ref: ref,
                  business: _business,
                  dishes: const {},
                  mode: RestaurantOrderMode.takeaway,
                  colors: colors,
                ),
                mode: RestaurantOrderMode.takeaway,
                onMode: (_) {},
              );
              return SingleChildScrollView(
                child: EatSectionBlock(
                  section: data.sections.single,
                  config: config,
                  colors: colors,
                ),
              );
            },
          ),
        ),
      ),
    ),
  );
  return container;
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('Eat basket', () {
    testWidgets('a dish priced in cedis only goes in at its cedi price', (
      tester,
    ) async {
      final container = await _pump(tester, [_dish('w', ghs: '45.50')]);
      await tester.tap(find.byKey(const Key('eat-dish-w')));
      await tester.pump();
      await tester.tap(find.byKey(const Key('eat-dish-w')));
      await tester.pump();

      final cart = container.read(cartProvider);
      expect(cart.items.single.quantity, 2);
      expect(cart.items.single.unitPrice, isNull);
      expect(cart.items.single.unitPriceGhs, '45.50');
      expect(cart.paysInCedi, isTrue);
      expect(cart.checkoutCurrency, 'GHS');
      expect(cart.subtotalGhs, '91.00');
      expect(cart.totalLabel, AzMoney.ghsExact('91.00'));
      expect(find.textContaining('not added'), findsNothing);
    });

    testWidgets('a dish with no price at all is still refused', (tester) async {
      final container = await _pump(tester, [_dish('n')]);
      await tester.tap(find.byKey(const Key('eat-dish-n')));
      await tester.pump();
      expect(container.read(cartProvider).items, isEmpty);
      expect(
        find.text('No price for Dish n yet, so it was not added.'),
        findsOneWidget,
      );
    });

    testWidgets(
      'a cedi-only dish cannot share a basket with a dish that has no cedi '
      'price; the basket is kept as it was',
      (tester) async {
        final container = await _pump(tester, [
          _dish('u', usdc: 3.25),
          _dish('c', ghs: '20.00'),
        ]);
        await tester.tap(find.byKey(const Key('eat-dish-u')));
        await tester.pump();
        await tester.tap(find.byKey(const Key('eat-dish-c')));
        await tester.pump();

        final cart = container.read(cartProvider);
        expect(cart.items.map((i) => i.productId), ['u']);
        expect(cart.paysInCedi, isFalse);
        expect(find.textContaining('cannot share this basket'), findsOneWidget);
      },
    );

    testWidgets('dishes with both prices join a cedi basket', (tester) async {
      final container = await _pump(tester, [
        _dish('c', ghs: '20.00'),
        _dish('b', usdc: 3.25, ghs: '50.00'),
      ]);
      await tester.tap(find.byKey(const Key('eat-dish-c')));
      await tester.pump();
      await tester.tap(find.byKey(const Key('eat-dish-b')));
      await tester.pump();
      final cart = container.read(cartProvider);
      expect(cart.items, hasLength(2));
      expect(cart.paysInCedi, isTrue);
      expect(cart.subtotalGhs, '70.00');
    });
  });

  group('the cart', () {
    test(
      'keeps a cedi-only line across a restart; drops one with no price',
      () {
        final restored = CartState.fromPersistJson({
          'businessProfileId': 'biz-1',
          'businessName': 'Kitchen',
          'items': [
            {
              'productId': 'c',
              'name': 'Waakye',
              'unitPriceGhs': '45.50',
              'quantity': 1,
            },
            {
              'productId': 'z',
              'name': 'Old line',
              'unitPrice': 0,
              'quantity': 1,
            },
            {'productId': 'n', 'name': 'No price', 'quantity': 1},
          ],
        });
        expect(restored.items.map((i) => i.productId), ['c']);
        expect(restored.paysInCedi, isTrue);
        final again = CartState.fromPersistJson(
          jsonDecode(jsonEncode(restored.toPersistJson()))
              as Map<String, dynamic>,
        );
        expect(again.items.single.unitPriceGhs, '45.50');
        expect(again.items.single.unitPrice, isNull);
      },
    );

    test('a line priced both ways is paid in cedis: cedis come first', () {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      container
          .read(cartProvider.notifier)
          .addItem(
            businessProfileId: 'biz-1',
            businessName: 'Kitchen',
            productId: 'u',
            name: 'Jollof',
            unitPrice: 3.25,
            unitPriceGhs: '50.00',
          );
      final cart = container.read(cartProvider);
      expect(cart.paysInCedi, isTrue);
      expect(cart.checkoutCurrency, 'GHS');
      expect(cart.totalLabel, AzMoney.ghsExact('50.00'));
    });

    test('the notifier itself never takes a line with no price', () {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      final added = container
          .read(cartProvider.notifier)
          .addItem(
            businessProfileId: 'biz-1',
            businessName: 'Kitchen',
            productId: 'n',
            name: 'Nothing',
            unitPrice: null,
          );
      expect(added, isFalse);
      expect(container.read(cartProvider).items, isEmpty);
    });
  });

  group('checkout and payment', () {
    const secure = MethodChannel(
      'plugins.it_nomads.com/flutter_secure_storage',
    );
    setUp(() {
      TestWidgetsFlutterBinding.ensureInitialized();
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(secure, (call) async => null);
    });
    tearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(secure, null);
    });

    test('a cedi cart asks the server for a cedi order', () async {
      final sent = <Map<String, dynamic>>[];
      final client = MockClient((request) async {
        sent.add(jsonDecode(request.body) as Map<String, dynamic>);
        return http.Response(
          jsonEncode({
            'success': true,
            'data': {
              'order': {'id': 'o1', 'orderRef': 'R-1'},
            },
          }),
          200,
          headers: {'content-type': 'application/json'},
        );
      });
      await StorefrontService(
        apiClient: ApiClient(client: client),
      ).checkoutCart(
        businessProfileId: 'biz-1',
        items: const [
          {'productId': 'c', 'quantity': 2},
        ],
        currency: 'GHS',
      );
      expect(sent.single['currency'], 'GHS');
      expect(sent.single['items'], [
        {'productId': 'c', 'quantity': 2},
      ]);
    });

    test('a cedi order is paid in cedis: amount, fee and total', () {
      final payment = StoreOrderPayment.fromOrder({
        'status': 'AWAITING_PAYMENT',
        'currency': 'GHS',
        'amountGhs': '91.00',
        'orderRef': 'R-1',
        'items': [{}],
        'escrow': {
          'id': 'e1',
          'status': 'DRAFT',
          'currency': 'GHS',
          'amountGhs': '91.00',
          'feeGhs': '0.46',
        },
      }, storeName: 'Kitchen')!;
      expect(payment.inCedi, isTrue);
      expect(payment.totalGhs, '91.46');
      expect(payment.totalLabel, AzMoney.ghsExact('91.46'));
      expect(payment.amountLabel, AzMoney.ghsExact('91.00'));
      expect(payment.feeLabel, AzMoney.ghsExact('0.46'));
    });

    test('a cedi order whose payload has no feeGhs: the fee and total are '
        'unknown, never 0, and it cannot be paid', () {
      final payment = StoreOrderPayment.fromOrder({
        'status': 'AWAITING_PAYMENT',
        'currency': 'GHS',
        'escrow': {
          'id': 'e1',
          'status': 'DRAFT',
          'currency': 'GHS',
          'amountGhs': '91.00',
        },
      })!;
      expect(payment.inCedi, isTrue);
      expect(payment.feeGhs, isNull);
      expect(payment.totalGhs, isNull);
      expect(payment.amountLabel, AzMoney.ghsExact('91.00'));
      expect(payment.feeLabel, StoreOrderPayment.unknown);
      expect(payment.totalLabel, StoreOrderPayment.unknown);
      expect(payment.canPay, isFalse);
      for (final label in [payment.feeLabel, payment.totalLabel]) {
        expect(label, isNot(contains('0.00')));
      }
    });

    test('an unreadable cedi fee is unknown too', () {
      final payment = StoreOrderPayment.fromOrder({
        'status': 'AWAITING_PAYMENT',
        'escrow': {
          'id': 'e1',
          'status': 'DRAFT',
          'currency': 'GHS',
          'amountGhs': '91.00',
          'feeGhs': 'abc',
        },
      })!;
      expect(payment.feeLabel, StoreOrderPayment.unknown);
      expect(payment.totalLabel, StoreOrderPayment.unknown);
      expect(payment.canPay, isFalse);
    });

    testWidgets('the pay sheet shows the unknown fee and total and offers no '
        'Pay button', (tester) async {
      final payment = StoreOrderPayment.fromOrder({
        'status': 'AWAITING_PAYMENT',
        'escrow': {
          'id': 'e1',
          'status': 'DRAFT',
          'currency': 'GHS',
          'amountGhs': '91.00',
        },
      }, storeName: 'Kitchen')!;
      await tester.pumpWidget(
        ProviderScope(
          overrides: [unlockedMoneyAccess()],
          child: MaterialApp(
            home: Scaffold(body: StoreOrderPaySummary(payment: payment)),
          ),
        ),
      );
      await tester.pump();
      expect(find.text('Total not available yet'), findsOneWidget);
      expect(find.textContaining('0.00'), findsNothing);
      expect(find.text(StoreOrderPayment.unknown), findsNWidgets(2));
      final button = tester.widget<FilledButton>(
        find.byKey(const ValueKey('store-pay-confirm')),
      );
      expect(button.onPressed, isNull);
    });

    test('a cedi order with no readable cedi amount is not offered', () {
      expect(
        StoreOrderPayment.fromOrder({
          'status': 'AWAITING_PAYMENT',
          'currency': 'GHS',
          'escrow': {'id': 'e1', 'status': 'DRAFT', 'currency': 'GHS'},
        }),
        isNull,
      );
    });

    test('a USDC order reads as before', () {
      final payment = StoreOrderPayment.fromOrder({
        'status': 'AWAITING_PAYMENT',
        'escrow': {
          'id': 'e1',
          'status': 'DRAFT',
          'amountUsdc': 12.5,
          'feeUsdc': 0.0625,
        },
      })!;
      expect(payment.inCedi, isFalse);
      expect(payment.totalLabel, storeUsdcLabel(12.5625));
    });
  });
}
