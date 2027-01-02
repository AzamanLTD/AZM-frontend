// The customer's own order: paying the shop, cancelling while nobody took it
// on, and "Something is wrong" with the shop's answer.

import 'package:azaman/marketplace/shop/shop_order_screen.dart';
import 'package:flutter/material.dart';
import 'package:azaman/models/user_model.dart';
import 'package:azaman/providers/auth_provider.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:azaman/marketplace/shop/shop_fulfilment.dart'
    show myShopOrderProvider;
import 'package:flutter_test/flutter_test.dart';

import '../support/business_page_harness.dart';
import '../support/shop_server.dart';

Json _mine([Json more = const {}]) => orderJson('a', {
  'store': {'id': 'b1', 'name': 'Osu Shirts'},
  'pickupCode': null,
  ...more,
});

Future<ShopServer> _show(
  WidgetTester tester,
  Json order, {
  double text = 1,
  Size size = const Size(390, 1600),
}) async {
  final server = ShopServer(orders: [order]);
  await showPage(
    tester,
    server,
    const ShopOrderScreen(orderId: 'a'),
    text: text,
    size: size,
  );
  return server;
}

const _done = {'stage': 'HANDED_OVER', 'status': 'COMPLETED'};

class _DeniedOrder extends ShopServer {
  _DeniedOrder(Json order) : super(orders: [order]);
  bool denied = false;

  @override
  Answer read(String path, Map<String, String> query) {
    if (denied && path == '/me/shop-orders/a') {
      return (200, {'success': false, 'order': orders.single});
    }
    return super.read(path, query);
  }
}

class _Buyer extends AuthProvider {
  @override
  final user = User.fromJson({
    'id': 'buyer',
    'username': 'buyer',
    'token': 'test',
    'role': 'USER',
  });
}

class _Questions extends ShopServer {
  _Questions(Json order) : super(orders: [order]);

  @override
  Answer read(String path, Map<String, String> query) {
    if (path != '/direct-messages/my-thread') return super.read(path, query);
    expect(query, {'businessId': 'b1'});
    return (200, {'success': true, 'messages': <Json>[]});
  }

  @override
  Answer act(String method, String path, Json body) {
    if (path != '/direct-messages/my-thread') {
      return super.act(method, path, body);
    }
    return (
      200,
      {
        'success': true,
        'message': {
          'id': 'm${said.length}',
          'senderType': 'user',
          'text': body['text'],
          'createdAt': '2026-12-20T10:00:00Z',
        },
      },
    );
  }
}

void main() {
  testWidgets(
    'store chat shares only the reviewed public reference on the first send',
    (t) async {
      final server = _Questions(
        _mine({'stage': 'PACKED', 'pickupCode': '876543'}),
      );
      await showPage(t, server, const ShopOrderScreen(orderId: 'a'));
      await tapKey(t, 'my-order-message');
      expect(find.textContaining('ORD-a · Packed'), findsOneWidget);
      expect(find.text('Ask about your order'), findsOneWidget);
      expect(
        find.textContaining('order reference automatically'),
        findsOneWidget,
      );
      expect(server.said, isEmpty);
      for (final text in ['When is pickup?', 'Thanks']) {
        await t.enterText(find.byType(TextField), text);
        await t.pump();
        await t.tap(find.byTooltip('Send reply'));
        await settle(t);
      }
      expect(server.said.map((s) => s.body), [
        {'businessId': 'b1', 'text': 'Order ORD-a: When is pickup?'},
        {'businessId': 'b1', 'text': 'Thanks'},
      ]);
      server.orders = [
        _mine({'stage': 'READY'}),
      ];
      await t.tap(find.byTooltip('Refresh messages'));
      await settle(t);
      expect(find.textContaining('ORD-a · Ready for pickup'), findsOneWidget);
      server.orders = [
        _mine({
          'store': {'id': 'different', 'name': 'Elsewhere'},
        }),
      ];
      await t.tap(find.byTooltip('Refresh messages'));
      await settle(t);
      expect(find.textContaining('Order unavailable'), findsOneWidget);
      await t.enterText(find.byType(TextField), 'Message');
      await t.pump();
      await t.tap(find.byTooltip('Send reply'));
      await settle(t);
      expect(server.said, hasLength(2));
    },
  );

  testWidgets('no order support reference is built from a partial id', (
    t,
  ) async {
    await _show(t, _mine({'orderRef': null}));
    expect(byKey('my-order-message'), findsNothing);
  });

  for (final accept in [true, false]) {
    testWidgets(
      'delivery decision $accept binds the exact amount, rider and version',
      (tester) async {
        const courier = {'kind': 'COURIER', 'name': 'Rider One'};
        final fee = {
          'amountGhs': '8.50',
          'version': 3,
          'courier': courier,
          'status': 'PENDING',
          'expiresAt': '2040-12-30T10:00:00Z',
        };
        final server = await _show(
          tester,
          _mine({'fulfilment': 'DELIVERY', 'deliveryFee': fee}),
        );
        expect(
          find.textContaining('Review by 30 Dec, 10:00 GMT'),
          findsOneWidget,
        );
        await tapKey(
          tester,
          accept ? 'delivery-fee-accept' : 'delivery-fee-decline',
        );
        expect(server.said, isEmpty);
        final decision = accept ? 'ACCEPTED' : 'DECLINED';
        server.answer = {
          'orderId': 'a',
          'fee': {...fee, 'status': decision},
        };
        await tapKey(tester, 'delivery-fee-confirm');
        expect(server.said, hasLength(1));
        expect(server.last.path, '/me/shop-orders/a/delivery-fee');
        expect(server.last.body, {
          'courier': courier,
          'amountGhs': '8.50',
          'version': 3,
          'decision': decision,
        });
      },
    );
  }

  testWidgets(
    'a changed quote while the confirmation is open blocks the old approval',
    (t) async {
      Json offer(String status) => _mine({
        'fulfilment': 'DELIVERY',
        'deliveryFee': {
          'amountGhs': '0.00',
          'version': 1,
          'courier': {'kind': 'IN_HOUSE'},
          'status': status,
          'expiresAt': '2040-12-30T10:00:00Z',
        },
      });
      final server = await _show(t, offer('PENDING'));
      final scope = ProviderScope.containerOf(
        t.element(find.byType(ShopOrderScreen)),
        listen: false,
      );
      await tapKey(t, 'delivery-fee-accept');
      expect(
        find.textContaining('There is no rider fee to pay.'),
        findsOneWidget,
      );
      server.orders = [offer('REPLACED')];
      scope.invalidate(myShopOrderProvider('a'));
      await settle(t);
      await tapKey(t, 'delivery-fee-confirm');
      expect(server.said, isEmpty);
      expect(find.textContaining('Service changed'), findsOneWidget);
      expect(byKey('delivery-fee-accept'), findsNothing);
    },
  );

  const pendingOffer = {
    'amountGhs': '8.50',
    'version': 3,
    'courier': {'kind': 'IN_HOUSE'},
    'status': 'PENDING',
    'expiresAt': '2040-12-30T10:00:00Z',
  };
  Json delivery([Json more = const {}]) =>
      _mine({'fulfilment': 'DELIVERY', 'deliveryFee': pendingOffer, ...more});

  for (final change in <String, Json>{
    'the parcel was dispatched': {'stage': 'OUT_FOR_DELIVERY'},
    'the shop still has to accept': {'awaitingShop': true},
    'the payment mode changed': {'payment': 'WAITING'},
    'the assigned rider changed': {
      'courier': {'kind': 'COURIER', 'name': 'Rider Two'},
    },
  }.entries) {
    testWidgets('no fee decision when ${change.key}', (t) async {
      final server = await _show(t, delivery(change.value));
      expect(byKey('delivery-fee-accept'), findsNothing);
      expect(byKey('delivery-fee-decline'), findsNothing);
      expect(find.textContaining('Review by'), findsNothing);
      expect(server.said, isEmpty);
    });
  }

  for (final accept in [true, false]) {
    testWidgets('decision $accept checks for a missed rider change', (t) async {
      final server = await _show(t, delivery());
      await tapKey(t, accept ? 'delivery-fee-accept' : 'delivery-fee-decline');
      // The server changed the order without a socket event.
      const other = {'kind': 'COURIER', 'name': 'Rider Two'};
      server.orders = [
        delivery({
          'courier': other,
          'deliveryFee': {...pendingOffer, 'courier': other, 'version': 4},
        }),
      ];
      await tapKey(t, 'delivery-fee-confirm');
      expect(server.said, isEmpty);
      expect(find.textContaining('Rider Two'), findsOneWidget);
      expect(byKey('delivery-fee-accept'), findsOneWidget);
    });
  }

  for (final accept in [true, false]) {
    testWidgets('fee decision $accept stops when the same address ID moves', (
      t,
    ) async {
      const address = {'id': 'home', 'line1': '4 Ring Road', 'city': 'Accra'};
      final server = await _show(t, delivery({'deliveryAddress': address}));
      await tapKey(t, accept ? 'delivery-fee-accept' : 'delivery-fee-decline');
      expect(find.textContaining('to 4 Ring Road, Accra'), findsOneWidget);
      // Neither the quote identity nor the selected service changed.
      server.orders = [
        delivery({
          'deliveryAddress': {...address, 'line1': '9 Oxford Street'},
        }),
      ];
      await tapKey(t, 'delivery-fee-confirm');
      expect(server.said, isEmpty);
      expect(find.text('9 Oxford Street, Accra'), findsOneWidget);
      expect(byKey('delivery-fee-accept'), findsOneWidget);
    });
  }

  testWidgets(
    'a delivery without an address never instructs the buyer to collect',
    (t) async {
      await _show(t, delivery({'deliveryAddress': null, 'branch': null}));
      expect(find.text('Delivery address unavailable'), findsOneWidget);
      expect(find.text('You collect it at the shop'), findsNothing);
    },
  );

  testWidgets('a refused recheck cannot use an echoed order to approve a fee', (
    t,
  ) async {
    final server = _DeniedOrder(delivery());
    await showPage(t, server, const ShopOrderScreen(orderId: 'a'));
    await tapKey(t, 'delivery-fee-accept');
    server.denied = true;
    await tapKey(t, 'delivery-fee-confirm');
    expect(server.said, isEmpty);
    expect(byKey('delivery-fee-accept'), findsNothing);
  });

  testWidgets('an unavailable recheck cannot approve the cached fee', (
    t,
  ) async {
    final server = await _show(t, delivery());
    await tapKey(t, 'delivery-fee-accept');
    server.down = true;
    await tapKey(t, 'delivery-fee-confirm');
    expect(server.said, isEmpty);
    expect(find.text('Delivery fee accepted.'), findsNothing);
    expect(byKey('delivery-fee-accept'), findsNothing);
  });

  testWidgets(
    'store chat opens the latest fee without agreeing or losing the draft',
    (t) async {
      final server = _Questions(delivery());
      await showPage(
        t,
        server,
        const ShopOrderScreen(orderId: 'a'),
        more: [authProvider.overrideWith((_) => _Buyer())],
      );
      await tapKey(t, 'my-order-message');
      await t.enterText(find.byType(TextField), 'How soon can you deliver?');
      await t.pump();
      const other = {'kind': 'COURIER', 'name': 'Rider Two'};
      server.orders = [
        delivery({
          'courier': other,
          'deliveryFee': {...pendingOffer, 'courier': other, 'version': 4},
        }),
      ];
      await tapKey(t, 'question-review-delivery');
      expect(find.textContaining('Rider Two'), findsOneWidget);
      expect(byKey('delivery-fee-accept'), findsOneWidget);
      expect(server.said, isEmpty);
      await tapKey(t, 'my-order-message');
      expect(find.text('How soon can you deliver?'), findsOneWidget);
      expect(server.said, isEmpty);
    },
  );

  testWidgets('store chat does not prompt for a locally expired fee', (
    t,
  ) async {
    final server = _Questions(
      delivery({
        'deliveryFee': {...pendingOffer, 'expiresAt': '2020-12-30T10:00:00Z'},
      }),
    );
    await showPage(t, server, const ShopOrderScreen(orderId: 'a'));
    await tapKey(t, 'my-order-message');
    expect(find.textContaining('ORD-a · Delivery fee expired'), findsOneWidget);
    expect(find.textContaining('Review delivery fee'), findsNothing);
    expect(server.said, isEmpty);
  });

  testWidgets('an expired delivery offer cannot be accepted', (tester) async {
    await _show(
      tester,
      _mine({
        'fulfilment': 'DELIVERY',
        'deliveryFee': {
          'amountGhs': '8.50',
          'version': 3,
          'courier': {'kind': 'IN_HOUSE'},
          'status': 'PENDING',
          'expiresAt': '2020-12-30T10:00:00Z',
        },
      }),
    );
    expect(find.textContaining('Expired'), findsOneWidget);
    expect(byKey('delivery-fee-accept'), findsNothing);
  });

  testWidgets('an unanswered order has no payment action', (tester) async {
    await _show(tester, _mine({'awaitingShop': true}));
    expect(byKey('my-order-pay'), findsNothing);
    expect(find.text('Waiting for the shop'), findsOneWidget);
    expect(byKey('my-order-cancel'), findsOneWidget);
  });

  testWidgets('paying the shop stands first while it is owed', (tester) async {
    await _show(
      tester,
      _mine({
        'branch': {'id': 'osu', 'label': 'Osu', 'address': 'Oxford Street'},
        'discountGhs': '20.00',
      }),
    );
    expect(find.text('Pay the shop'), findsOneWidget);
    expect(
      tester.getTopLeft(byKey('my-order-pay')).dy,
      lessThan(tester.getTopLeft(byKey('shop-order-steps')).dy),
    );
    expect(find.text('2 × Kente shirt'), findsOneWidget);
    expect(find.text('Size M'), findsOneWidget);
    expect(find.textContaining('20.00 off'), findsOneWidget);
    expect(find.text('Oxford Street'), findsOneWidget);
    expect(byKey('my-order-problem'), findsNothing);
  });

  testWidgets('a sent proof is opened again; it is not called paid', (
    tester,
  ) async {
    await _show(tester, _mine({'paymentState': 'PROOF_TO_CHECK'}));
    expect(find.text('See your payment'), findsOneWidget);
    expect(find.text('The shop checks your payment'), findsOneWidget);
    expect(find.text('Paid'), findsNothing);
    expect(byKey('my-order-cancel'), findsNothing);
  });

  testWidgets('cancelled only after yes, once; a refusal is said', (
    tester,
  ) async {
    final server = await _show(tester, _mine());
    await tapKey(tester, 'my-order-cancel');
    expect(server.said, isEmpty);
    server.refuse = (409, 'ORDER_ACCEPTED', 'The shop already accepted this.');
    await tapKey(tester, 'my-order-cancel-yes');
    expect(server.said, hasLength(1));
    expect(server.last.path, '/me/shop-orders/a/cancel');
    expect(find.text('The shop already accepted this.'), findsOneWidget);
    expect(find.text('Your order is cancelled.'), findsNothing);
  });

  testWidgets('an accepted order cannot be cancelled alone', (tester) async {
    await _show(tester, _mine({'stage': 'ACCEPTED'}));
    expect(byKey('my-order-cancel'), findsNothing);
  });

  testWidgets('something is wrong: what, which, what they want, words', (
    tester,
  ) async {
    final server = await _show(
      tester,
      _mine({..._done, 'paymentState': 'CONFIRMED'}),
    );
    expect(byKey('my-order-pay'), findsNothing);
    await tapKey(tester, 'my-order-problem');
    await tapKey(tester, 'problem-damaged');
    await tapKey(tester, 'problem-next');
    expect(find.text('With which things?'), findsOneWidget);
    await tapKey(tester, 'more-i-a');
    await tapKey(tester, 'problem-next');
    await tapKey(tester, 'wish-another');
    await typeIn(tester, 'problem-note', 'A button is gone.');
    await tester.tap(byKey('problem-send'));
    await tester.tap(byKey('problem-send'), warnIfMissed: false);
    await settle(tester);
    expect(server.said, hasLength(1));
    expect(server.last.path, '/me/shop-orders/a/problem');
    expect(server.last.body, {
      'what': 'DAMAGED',
      'wants': 'EXCHANGE',
      'note': 'A button is gone.',
      'lines': [
        {'itemId': 'i-a', 'quantity': 1},
      ],
    });
  });

  testWidgets('something else needs words', (tester) async {
    final server = await _show(tester, _mine(_done));
    await tapKey(tester, 'my-order-problem');
    await tapKey(tester, 'problem-other');
    await tapKey(tester, 'more-i-a');
    await tapKey(tester, 'problem-next');
    await tapKey(tester, 'wish-money');
    await tapKey(tester, 'problem-send');
    expect(server.said, isEmpty);
  });

  testWidgets('a fresh report cannot be withdrawn with an old button', (
    tester,
  ) async {
    final server = await _show(
      tester,
      _mine({
        ..._done,
        'problems': [problemJson('p1')],
      }),
    );
    server.orders[0] = _mine({
      ..._done,
      'problems': [problemJson('replacement')],
    });
    await tapKey(tester, 'my-problem-take-back');
    expect(server.said, isEmpty);
    expect(find.text('Taken back.'), findsNothing);
    expect(
      find.byKey(const ValueKey('my-problem-replacement')),
      findsOneWidget,
    );
  });

  for (final status in ['OPEN', 'REFUSED', 'wrong-id']) {
    testWidgets(
      'withdrawal requires its own receipt with status WITHDRAWN ($status)',
      (tester) async {
        final server = await _show(
          tester,
          _mine({
            ..._done,
            'problems': [problemJson('p1')],
          }),
        );
        server.answer = {
          'already': true,
          'order': _mine({
            ..._done,
            'problems': [
              if (status == 'wrong-id')
                problemJson('other', {'status': 'WITHDRAWN'})
              else
                problemJson('p1', {'status': status}),
            ],
          }),
        };
        await tapKey(tester, 'my-problem-take-back');
        expect(server.lastWriteQuery, {'problemId': 'p1'});
        expect(find.text('Taken back.'), findsNothing);
      },
    );
  }

  testWidgets('an open request can be taken back', (tester) async {
    final server = await _show(
      tester,
      _mine({
        ..._done,
        'problems': [problemJson('p1')],
      }),
    );
    expect(find.text('The shop has to answer'), findsOneWidget);
    expect(byKey('my-order-problem'), findsNothing);
    server.answer = {
      'already': false,
      'order': _mine({
        ..._done,
        'problems': [
          problemJson('p1', {'status': 'WITHDRAWN'}),
        ],
      }),
    };
    await tapKey(tester, 'my-problem-take-back');
    expect(server.lastWriteQuery, {'problemId': 'p1'});
    expect(find.text('Taken back.'), findsOneWidget);
    expect(server.last.method, 'DELETE');
    expect(server.last.path, '/me/shop-orders/a/problem');
  });

  testWidgets('the shop’s answer is read with its words', (tester) async {
    await _show(
      tester,
      _mine({
        ..._done,
        'problems': [
          problemJson('p1', {
            'status': 'MONEY_BACK',
            'wants': 'MONEY_BACK',
            'answer': {'note': 'Sorry about that.', 'amountGhs': '50.00'},
          }),
        ],
      }),
    );
    expect(find.textContaining('50.00 back'), findsOneWidget);
    expect(find.text('Sorry about that.'), findsOneWidget);
    expect(find.text('Another request'), findsNothing);
  });

  testWidgets('a cancelled order says who and why, and where the money is', (
    tester,
  ) async {
    await _show(
      tester,
      _mine({
        'status': 'CANCELLED',
        'paymentState': 'CONFIRMED',
        'cancelled': {'by': 'SHOP', 'reason': 'We are closed'},
      }),
    );
    expect(find.text('Cancelled'), findsOneWidget);
    expect(find.text('The shop cancelled it: We are closed'), findsOneWidget);
    expect(byKey('my-order-money-back'), findsOneWidget);
    expect(byKey('my-order-pay'), findsNothing);
    expect(byKey('shop-order-steps'), findsNothing);
  });

  testWidgets('it fits a small phone with large text', (tester) async {
    await _show(
      tester,
      _mine({
        ..._done,
        'paymentState': 'CONFIRMED',
        'customerNotes': 'Ring twice.',
      }),
      text: 1.6,
      size: const Size(320, 700),
    );
    await tester.scrollUntilVisible(
      byKey('my-order-problem'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tapKey(tester, 'my-order-problem');
    await tapKey(tester, 'problem-wrongItem');
    await tapKey(tester, 'more-i-a');
    await tapKey(tester, 'problem-next');
    expect(tester.takeException(), isNull);
  });
}
