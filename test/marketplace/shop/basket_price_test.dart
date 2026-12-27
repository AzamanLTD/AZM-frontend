// The basket asks the server what it costs: offers, a code, what is left and
// which branch. The order carries the total the customer saw, and a total
// that changed since is told, not charged.

import 'package:azaman/marketplace/shop/basket_price.dart';
import 'package:azaman/providers/cart_provider.dart';
import 'package:azaman/screens/marketplace/cart_screen.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/storefront/providers/storefront_provider.dart';
import 'package:azaman/storefront/services/storefront_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/business_page_harness.dart';

const _basket = '/storefront/b1/basket';
const _checkout = '/storefront/b1/checkout';

class _Shop extends BusinessServer {
  @override
  String get kind => 'RETAIL';

  bool awaitingShop = false;
  int percent = 0;
  int left = 99;
  bool down = false;
  List<Json> branches = [];

  /// Codes that take five cedis off.
  final codes = {'FIVE'};

  List<Json> get asked => [
    for (final s in said)
      if (s.path == _basket) s.body,
  ];
  List<Json> get orders => [
    for (final s in said)
      if (s.path == _checkout) s.body,
  ];

  @override
  Answer read(String path, Map<String, String> query) {
    if (path.endsWith('/fulfilment-options')) {
      return (
        200,
        {
          'success': true,
          'options': {'pickup': true, 'delivery': true},
          'askBranch': branches.length > 1,
          'branches': branches,
        },
      );
    }
    return (404, {'success': false, 'message': 'Not found'});
  }

  Json _count(Json body) {
    final items = (body['items'] as List).cast<Json>();
    var was = 0;
    var now = 0;
    var short = false;
    final lines = <Json>[];
    for (final i in items) {
      final n = i['quantity'] as int;
      final one = 100 - percent;
      was += 100 * n;
      now += one * n;
      final bad = n > left;
      short |= bad;
      lines.add({
        'productId': i['productId'],
        'name': 'Shirt',
        'quantity': n,
        'unitGhs': '100.00',
        'nowGhs': percent == 0 ? null : '$one.00',
        'lineGhs': '${one * n}.00',
        'offer': percent == 0
            ? null
            : {
                'id': 'o1',
                'name': 'Christmas',
                'endsAt': '2099-01-03T23:59:59Z',
              },
        'problem': bad
            ? {
                'code': 'INSUFFICIENT_STOCK',
                'message': 'Only $left left of Shirt.',
                'available': left,
              }
            : null,
      });
    }
    final typed = body['promotionCode'];
    final used = codes.contains(typed);
    if (used) now -= 5;
    return {
      'lines': lines,
      'subtotalGhs': short ? null : '$was.00',
      'discountGhs': short ? null : '${was - now}.00',
      'totalGhs': short ? null : '$now.00',
      'offers': [
        if (percent > 0 && !short)
          {'id': 'o1', 'name': 'Christmas', 'discountGhs': '${was - now}.00'},
        if (used) {'id': 'o2', 'name': 'Five off', 'discountGhs': '5.00'},
      ],
      'code': typed == null
          ? null
          : {
              'code': typed,
              'applied': used,
              'message': used ? null : 'This promotion code is not valid.',
            },
      'canOrder': !short,
    };
  }

  @override
  Answer act(String method, String path, Json body) {
    if (path == _basket) {
      return down
          ? (500, {'success': false, 'message': 'Later'})
          : (200, {'success': true, 'basket': _count(body)});
    }
    return (
      200,
      {
        'success': true,
        'data': {
          'order': {
            'awaitingShop': awaitingShop,
            'id': 'ord-1',
            'orderRef': 'AZ-1',
            'currency': 'GHS',
            'amountGhs': body['expectedTotalGhs'],
          },
        },
      },
    );
  }
}

Future<ProviderContainer> _open(
  WidgetTester tester,
  _Shop shop, {
  bool signedIn = true,
  int quantity = 1,
  double text = 1,
  Size size = const Size(430, 1600),
}) async {
  ApiClient.operationAccountOverride = () async => 'u1';
  addTearDown(() => ApiClient.operationAccountOverride = null);
  await showPage(
    tester,
    shop,
    const CartScreen.external(),
    text: text,
    size: size,
    more: [
      basketOwnerProvider.overrideWithValue(signedIn),
      storefrontServiceProvider.overrideWithValue(
        StorefrontService(apiClient: shop.client),
      ),
    ],
  );
  final container = ProviderScope.containerOf(
    tester.element(find.byType(CartScreen)),
  );
  container
      .read(cartProvider.notifier)
      .addItem(
        businessProfileId: 'b1',
        businessName: 'Osu Shirts',
        productId: 'p1',
        name: 'Shirt',
        unitPriceGhs: '100.00',
        quantity: quantity,
        variants: const {'Size': 'M'},
      );
  await settle(tester);
  return container;
}

Future<void> _order(WidgetTester tester) async {
  await tapKey(tester, 'cart-checkout');
  await tapKey(tester, 'cart-send-direct');
}

void main() {
  testWidgets('a pending shop request offers tracking instead of payment', (
    tester,
  ) async {
    final shop = _Shop()..awaitingShop = true;
    await _open(tester, shop);
    await _order(tester);
    expect(shop.orders, hasLength(1));
    expect(byKey('order-pay-shop'), findsNothing);
    expect(find.text('Track order'), findsOneWidget);
    expect(find.textContaining('before paying'), findsOneWidget);
  });

  testWidgets('an offer shows was, now and until when, and the order carries '
      'the total', (tester) async {
    final shop = _Shop()..percent = 20;
    await _open(tester, shop);
    expect(shop.asked.single, {
      'items': [
        {
          'productId': 'p1',
          'quantity': 1,
          'variants': {'Size': 'M'},
        },
      ],
    });
    expect(find.textContaining('GH₵\u00A080.00 each'), findsOneWidget);
    expect(find.textContaining('until 3 Jan 2099'), findsOneWidget);
    expect(find.text('Christmas'), findsOneWidget);
    expect(find.text('− GH₵\u00A020.00'), findsOneWidget);
    expect(find.textContaining('· GH₵\u00A080.00'), findsOneWidget);

    await _order(tester);
    expect(shop.orders.single['expectedTotalGhs'], '80.00');
    expect(shop.orders.single.containsKey('promotionCode'), isFalse);
    expect(shop.orders.single.containsKey('locationId'), isFalse);
    expect(byKey('order-pay-shop'), findsOneWidget);
    expect(find.textContaining('Your order is unpaid'), findsOneWidget);
  });

  testWidgets('a line that cannot be had says so, and stops the order', (
    tester,
  ) async {
    final shop = _Shop()..left = 2;
    final container = await _open(tester, shop, quantity: 5);
    expect(find.text('Only 2 left of Shirt.'), findsOneWidget);
    expect(byKey('cart-put-right'), findsOneWidget);
    await tapKey(tester, 'cart-checkout');
    expect(byKey('cart-direct-review'), findsNothing);
    await tester.tap(find.text('Take 2'));
    await settle(tester);
    expect(container.read(cartProvider).items.single.quantity, 2);
    expect(find.text('Only 2 left of Shirt.'), findsNothing);
    expect(find.textContaining('· GH₵\u00A0200.00'), findsOneWidget);
  });

  testWidgets('a changed total is told, and the next order is a new one', (
    tester,
  ) async {
    final shop = _Shop();
    await _open(tester, shop);
    await tapKey(tester, 'cart-checkout');
    shop
      ..percent = 10
      ..refuse = (
        409,
        'TOTAL_CHANGED',
        'The total is now GHS 90.00. Look at your basket again before you '
            'order.',
      );
    await tapKey(tester, 'cart-send-direct');
    expect(find.text('The total has changed'), findsOneWidget);
    expect(find.textContaining('now GHS 90.00'), findsOneWidget);
    await tapKey(tester, 'order-back-to-basket');
    expect(find.textContaining('· GH₵\u00A090.00'), findsOneWidget);
    await _order(tester);
    expect(shop.orders, hasLength(2));
    expect(shop.orders.last['expectedTotalGhs'], '90.00');
    expect(
      shop.orders.last['idempotencyKey'],
      isNot(shop.orders.first['idempotencyKey']),
    );
  });

  testWidgets('a code is folded away; a wrong one says why, a right one goes '
      'with the order', (tester) async {
    final shop = _Shop();
    await _open(tester, shop);
    expect(byKey('basket-code'), findsNothing);
    await tapKey(tester, 'basket-code-open');
    await typeIn(tester, 'basket-code', 'NOPE');
    await tapKey(tester, 'basket-code-use');
    expect(find.text('This promotion code is not valid.'), findsOneWidget);
    expect(find.textContaining('· GH₵\u00A0100.00'), findsOneWidget);
    await typeIn(tester, 'basket-code', 'FIVE');
    await tapKey(tester, 'basket-code-use');
    expect(byKey('basket-code-used'), findsOneWidget);
    expect(find.textContaining('· GH₵\u00A095.00'), findsOneWidget);
    await _order(tester);
    expect(shop.orders.single['promotionCode'], 'FIVE');
    expect(shop.orders.single['expectedTotalGhs'], '95.00');
  });

  testWidgets('a refused code does not go with the order', (tester) async {
    final shop = _Shop();
    await _open(tester, shop);
    await tapKey(tester, 'basket-code-open');
    await typeIn(tester, 'basket-code', 'NOPE');
    await tapKey(tester, 'basket-code-use');
    await _order(tester);
    expect(shop.orders.single.containsKey('promotionCode'), isFalse);
  });

  testWidgets('with several branches the customer chooses one first', (
    tester,
  ) async {
    final shop = _Shop()
      ..branches = [
        {'id': 'l1', 'label': 'Osu', 'address': 'Oxford St'},
        {'id': 'l2', 'label': 'Tema', 'address': 'Main Rd'},
      ];
    await _open(tester, shop);
    expect(find.text('Which branch do you go to?'), findsOneWidget);
    await tapKey(tester, 'cart-checkout');
    expect(find.text('Choose a branch.'), findsOneWidget);
    expect(byKey('cart-direct-review'), findsNothing);
    await tapKey(tester, 'cart-branch-l2');
    await _order(tester);
    expect(shop.orders.single['locationId'], 'l2');
  });

  testWidgets(
    'a basket that was not counted says so and can still be ordered',
    (tester) async {
      final shop = _Shop()..down = true;
      await _open(tester, shop);
      expect(byKey('cart-not-counted'), findsOneWidget);
      expect(find.textContaining('· GH₵\u00A0100.00'), findsOneWidget);
      await _order(tester);
      expect(shop.orders.single.containsKey('expectedTotalGhs'), isFalse);
    },
  );

  testWidgets('a press before the count waits for it', (tester) async {
    final shop = _Shop()..percent = 20;
    final container = await _open(tester, shop);
    container
        .read(cartProvider.notifier)
        .incrementLine(container.read(cartProvider).items.single.lineKey);
    await tester.pump();
    expect(find.text('Counting…'), findsOneWidget);
    expect(find.textContaining('· GH₵\u00A0200.00'), findsNothing);
    expect(find.textContaining('GH₵\u00A080.00 each'), findsOneWidget);
    await tester.tap(byKey('cart-checkout'));
    await settle(tester);
    expect(find.textContaining('· GH₵\u00A0160.00'), findsOneWidget);
    expect(shop.orders, isEmpty);
  });

  testWidgets('somebody not signed in is asked nothing', (tester) async {
    final shop = _Shop();
    await _open(tester, shop, signedIn: false);
    expect(shop.asked, isEmpty);
    expect(byKey('basket-code-open'), findsNothing);
  });

  testWidgets('it fits a small phone with large text', (tester) async {
    final shop = _Shop()
      ..percent = 20
      ..branches = [
        {'id': 'l1', 'label': 'Osu', 'address': 'Oxford St'},
        {'id': 'l2', 'label': 'Tema', 'address': 'Main Rd'},
      ];
    await _open(tester, shop, text: 1.6, size: const Size(320, 640));
    expect(tester.takeException(), isNull);
  });
}
