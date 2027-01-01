// The basket asks the server what it costs: offers, a code, what is left and
// which branch. The order carries the total the customer saw, and a total
// that changed since is told, not charged.

import 'package:azaman/marketplace/shop/basket_price.dart';
import 'package:azaman/marketplace/shop/product_question_screen.dart';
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
  bool replayed = false;
  Json receipt = {};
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
          if (replayed) 'idempotent': true,
          'order': {
            'awaitingShop': awaitingShop,
            'id': 'ord-1',
            'orderRef': 'AZ-1',
            'currency': 'GHS',
            'amountGhs': body['expectedTotalGhs'],
            ...receipt,
          },
        },
      },
    );
  }
}

class _CartOfferShop extends _Shop {
  Json acceptedPatch = {};
  bool lost = false;
  bool stale = false;
  bool expired = false;
  String deadline = "2099-01-03T23:59:59Z";
  bool shown = true;

  @override
  Json _count(Json body) {
    final result = super._count(body);
    final chosen = body['cartOfferId'] == 'offer-1';
    result['quantityDeal'] = {'minQuantity': 3, 'percent': 10};
    if (shown &&
        !lost &&
        body['promotionCode'] == null &&
        result['subtotalGhs'] == '100.00') {
      result['cartOffer'] = {
        'id': 'offer-1',
        'offeredTotalGhs': '85.00',
        'expiresAt': expired ? '2000-01-03T00:00:00Z' : deadline,
        'accepted': chosen,
      };
      if (chosen) {
        result['totalGhs'] = stale ? '89.00' : '85.00';
        result['discountGhs'] = '15.00';
        result['offers'] = [];
        result['quantityDeal'] = null;
        result.addAll(acceptedPatch);
      }
    }
    return result;
  }

  @override
  Answer read(String path, Map<String, String> query) {
    if (path.endsWith('/my-thread')) {
      return (200, {'success': true, 'messages': []});
    }
    return super.read(path, query);
  }

  @override
  Answer act(String method, String path, Json body) {
    if (path.startsWith('/direct-messages/')) {
      shown = true;
      return (
        200,
        {
          'success': true,
          'message': {
            'id': path.endsWith('/cart-question') ? 'question-1' : 'reply-1',
            'senderType': 'user',
            'createdAt': '2026-12-20T10:00:00Z',
            'text': path.endsWith('/cart-question')
                ? 'About my cart (1 item, GH₵100.00)\n${body['text']}'
                : body['text'],
          },
        },
      );
    }
    return super.act(method, path, body);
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
      shopReplyEventsProvider.overrideWithValue(const Stream<void>.empty()),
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
  test('quantity hints respect fractional rates and valid item thresholds', () {
    BasketPrice priced(int n, num percent) => BasketPrice.fromJson({
      'quantityDeal': {'minQuantity': n, 'percent': percent},
    });
    expect(priced(3, 2.5).quantityDeal?.percent, 2.5);
    expect(priced(3, double.nan).quantityDeal, isNull);
    expect(priced(1, 10).quantityDeal, isNull);
    expect(priced(3, 100).quantityDeal, isNull);
  });

  testWidgets(
    'first question shares variants and quantity only when sent, returning gets the offer',
    (tester) async {
      final shop = _CartOfferShop()..shown = false;
      await _open(tester, shop);
      await tapKey(tester, 'cart-question');
      expect(find.textContaining('1 × Shirt'), findsOneWidget);
      expect(
        shop.said.where((s) => s.path.endsWith('/cart-question')),
        isEmpty,
      );
      await tester.enterText(
        find.byType(TextField).last,
        'Could you reduce the total?',
      );
      await tester.pump();
      await tester.tap(find.byTooltip('Send question'));
      await settle(tester);
      final message = shop.said
          .singleWhere((s) => s.path == '/direct-messages/cart-question')
          .body;
      expect(
        message.keys,
        unorderedEquals([
          'businessId',
          'items',
          'expectedTotalGhs',
          'localId',
          'text',
        ]),
      );
      expect(message['items'], shop.asked.first['items']);
      expect(message['businessId'], 'b1');
      expect(message['expectedTotalGhs'], '100.00');
      expect(message['localId'], isNotEmpty);
      expect(message['text'], 'Could you reduce the total?');
      expect(
        find.textContaining('About my cart (1 item, GH₵100.00)'),
        findsOneWidget,
      );
      await tester.enterText(find.byType(TextField).last, 'Thanks');
      await tester.pump();
      await tester.tap(find.byTooltip('Send reply'));
      await settle(tester);
      final reply = shop.said
          .firstWhere((s) => s.path.endsWith('/my-thread'))
          .body;
      expect(reply, {'businessId': 'b1', 'text': 'Thanks'});
      await tapKey(tester, 'question-return-cart');
      expect(byKey('cart-offer-accept'), findsOneWidget);
      expect(shop.orders, isEmpty);
    },
  );

  testWidgets('an uncertain first send can retry the same cart question', (
    tester,
  ) async {
    final shop = _CartOfferShop()..shown = false;
    await _open(tester, shop);
    await tapKey(tester, 'cart-question');
    await tester.enterText(find.byType(TextField).last, 'Is there a discount?');
    await tester.pump();
    shop.refuse = (503, 'UNAVAILABLE', 'Check the conversation.');
    await tester.tap(find.byTooltip('Send question'));
    await settle(tester);
    expect(find.textContaining('Delivery unknown'), findsOneWidget);
    await tester.tap(find.byTooltip('Refresh messages'));
    await settle(tester);
    await tester.tap(find.byTooltip('Send question'));
    await settle(tester);
    final questions = shop.said
        .where((s) => s.path.endsWith('/cart-question'))
        .toList();
    expect(questions, hasLength(2));
    expect(questions.first.body['localId'], isNotEmpty);
    expect(questions.first.body, questions.last.body);
    expect(shop.orders, isEmpty);
  });

  testWidgets('a cart changed behind the conversation cannot be shared', (
    tester,
  ) async {
    final shop = _CartOfferShop()..shown = false;
    final root = await _open(tester, shop);
    await tapKey(tester, 'cart-question');
    final line = root.read(cartProvider).items.single.lineKey;
    root.read(cartProvider.notifier).incrementLine(line);
    await settle(tester);
    await tester.enterText(find.byType(TextField).last, 'Would you take less?');
    await tester.pump();
    await tester.tap(find.byTooltip('Send question'));
    await settle(tester);
    expect(find.textContaining('Your cart changed'), findsOneWidget);
    expect(shop.said.where((s) => s.path.endsWith('/cart-question')), isEmpty);
    expect(shop.orders, isEmpty);
  });

  testWidgets('a promotion code and a private offer are separate choices', (
    tester,
  ) async {
    final shop = _CartOfferShop();
    await _open(tester, shop);
    expect(byKey('cart-offer-accept'), findsOneWidget);
    await tapKey(tester, 'basket-code-open');
    await typeIn(tester, 'basket-code', 'FIVE');
    await tapKey(tester, 'basket-code-use');
    expect(byKey('cart-offer-accept'), findsNothing);
    await _order(tester);
    expect(shop.orders.single['expectedTotalGhs'], '95.00');
    expect(shop.orders.single['promotionCode'], 'FIVE');
    expect(shop.orders.single, isNot(contains('cartOfferId')));
  });

  testWidgets(
    'a private offer needs a fresh count and direct checkout approval',
    (tester) async {
      final shop = _CartOfferShop();
      await _open(tester, shop);
      expect(find.textContaining('Buy 3 or more for 10% off'), findsOneWidget);
      expect(find.textContaining('· GH₵\u00A0100.00'), findsOneWidget);
      await tapKey(tester, 'cart-offer-accept');
      expect(byKey('cart-private-discount'), findsOneWidget);
      expect(find.text('− GH₵\u00A015.00'), findsOneWidget);
      expect(shop.asked.last['cartOfferId'], 'offer-1');
      expect(shop.orders, isEmpty);
      await _order(tester);
      expect(shop.orders.single, containsPair('cartOfferId', 'offer-1'));
      expect(shop.orders.single['expectedTotalGhs'], '85.00');
      expect(shop.orders.single['paymentMode'], 'DIRECT');
      expect(shop.orders.single['currency'], 'GHS');
      expect(shop.orders.single['idempotencyKey'], isNotEmpty);
      expect(shop.orders.single, isNot(contains('promotionCode')));
    },
  );

  for (final scenario in <(String, bool, Json)>[
    ('wrong total', false, {'amountGhs': '100.00'}),
    ('fractional pesewa', false, {'amountGhs': 85.001}),
    ('wrong currency', false, {'currency': 'USD'}),
    ('unexpected escrow', false, {'paymentMode': 'ESCROW'}),
    ('replayed regular price', true, {'amountGhs': '100'}),
    ('replayed without amount', true, {'amountGhs': null}),
    ('different store', true, {'businessProfileId': 'b2'}),
  ]) {
    testWidgets(
      'a saved cart with ${scenario.$1} cannot be paid or sent twice',
      (tester) async {
        final shop = _CartOfferShop()
          ..replayed = scenario.$2
          ..receipt = scenario.$3;
        final root = await _open(tester, shop);
        await tapKey(tester, 'cart-offer-accept');
        await _order(tester);

        expect(shop.orders.single['cartOfferId'], 'offer-1');
        expect(root.read(cartProvider).isEmpty, isTrue);
        expect(byKey('order-check-price'), findsOneWidget);
        expect(byKey('order-pay-shop'), findsNothing);
        expect(byKey('order-outcome-view'), findsNothing);
        expect(byKey('order-back-to-basket'), findsNothing);
        expect(byKey('cart-checkout'), findsNothing);
        expect(
          find.textContaining('We could not confirm your discount'),
          findsOneWidget,
        );
        if (scenario.$3.containsKey('businessProfileId')) {
          expect(find.text('Check My orders'), findsOneWidget);
          expect(find.text('AZ-1'), findsNothing);
        } else {
          expect(find.text('Check order'), findsOneWidget);
        }
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets('an exact replay accepts a decimal with omitted trailing zeros', (
    tester,
  ) async {
    final shop = _CartOfferShop()
      ..replayed = true
      ..receipt = {
        'amountGhs': '85',
        'businessProfileId': 'b1',
        'awaitingShop': true,
      };
    final root = await _open(tester, shop);
    await tapKey(tester, 'cart-offer-accept');
    await _order(tester);
    expect(shop.orders, hasLength(1));
    expect(root.read(cartProvider).isEmpty, isTrue);
    expect(byKey('order-check-price'), findsNothing);
    expect(find.text('Track order'), findsOneWidget);
  });

  testWidgets('a mismatched automatic discount also stops before payment', (
    tester,
  ) async {
    final shop = _Shop()
      ..percent = 20
      ..receipt = {'amountGhs': '100.00'};
    await _open(tester, shop);
    await _order(tester);
    expect(shop.orders.single['expectedTotalGhs'], '80.00');
    expect(byKey('order-check-price'), findsOneWidget);
    expect(byKey('order-pay-shop'), findsNothing);
  });

  for (final patch in <String, Json>{
    'incorrect saving': {'discountGhs': '14.99'},
    'changed subtotal': {'subtotalGhs': '110.00', 'discountGhs': '25.00'},
    'missing line': {'lines': []},
    'unrelated product': {
      'lines': [
        {'productId': 'other', 'quantity': 1, 'name': 'Shirt'},
      ],
    },
    'stacked promotion': {
      'offers': [
        {'name': 'Extra', 'discountGhs': '5.00'},
      ],
    },
  }.entries) {
    testWidgets('a private offer with ${patch.key} cannot be approved', (
      tester,
    ) async {
      final shop = _CartOfferShop()..acceptedPatch = patch.value;
      await _open(tester, shop);
      await tapKey(tester, 'cart-offer-accept');
      await tapKey(tester, 'cart-checkout');
      expect(byKey('cart-direct-review'), findsNothing);
      expect(find.textContaining('could not be confirmed'), findsOneWidget);
      expect(shop.orders, isEmpty);
    });
  }

  testWidgets('a deadline with no time zone cannot authorize a discount', (
    tester,
  ) async {
    final shop = _CartOfferShop()..deadline = '2099-01-03T23:59:59';
    await _open(tester, shop);
    expect(byKey('cart-offer-accept'), findsNothing);
    expect(shop.orders, isEmpty);
  });

  for (final sameInstant in [false, true]) {
    testWidgets(
      'a quoted deadline must still match the reviewed instant (same $sameInstant)',
      (tester) async {
        final shop = _CartOfferShop();
        await _open(tester, shop);
        shop.deadline = sameInstant
            ? '2099-01-04T00:59:59+01:00'
            : '2099-01-02T23:59:59Z';
        await tapKey(tester, 'cart-offer-accept');
        await tapKey(tester, 'cart-checkout');
        expect(
          byKey('cart-direct-review'),
          sameInstant ? findsOneWidget : findsNothing,
        );
        if (!sameInstant) {
          expect(find.textContaining('could not be confirmed'), findsOneWidget);
        }
        expect(shop.orders, isEmpty);
      },
    );
  }

  for (final lost in [false, true]) {
    testWidgets(
      'a changed or missing offer cannot fall back to standard checkout (lost $lost)',
      (tester) async {
        final shop = _CartOfferShop();
        await _open(tester, shop);
        shop.lost = lost;
        shop.stale = !lost;
        await tapKey(tester, 'cart-offer-accept');
        await tapKey(tester, 'cart-checkout');
        expect(byKey('cart-direct-review'), findsNothing);
        expect(find.textContaining('could not be confirmed'), findsOneWidget);
        expect(shop.orders, isEmpty);
        await tapKey(tester, 'cart-offer-clear');
        await _order(tester);
        expect(shop.orders.single, isNot(contains('cartOfferId')));
        expect(shop.orders.single['expectedTotalGhs'], '100.00');
      },
    );
  }

  testWidgets(
    'changing quantity dismisses the offer and any order confirmation',
    (tester) async {
      final shop = _CartOfferShop();
      final root = await _open(tester, shop);
      await tapKey(tester, 'cart-offer-accept');
      await tapKey(tester, 'cart-checkout');
      final line = root.read(cartProvider).items.single.lineKey;
      root.read(cartProvider.notifier).incrementLine(line);
      await settle(tester);
      expect(byKey('cart-direct-review'), findsNothing);
      expect(byKey('cart-offer-clear'), findsNothing);
      expect(shop.asked.last, isNot(contains('cartOfferId')));
      expect(shop.orders, isEmpty);
    },
  );

  testWidgets('an expired offer does not appear or change checkout', (
    tester,
  ) async {
    final shop = _CartOfferShop()..expired = true;
    await _open(tester, shop, size: const Size(320, 700), text: 2);
    expect(byKey('cart-offer-accept'), findsNothing);
    expect(shop.asked.last, isNot(contains('cartOfferId')));
    expect(tester.takeException(), isNull);
  });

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
