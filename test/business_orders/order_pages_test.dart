// The orders of a shop: what waits first, one order with everything in it, a
// step taken back, a branch chosen, one or several cancelled, and a customer
// who says something is wrong answered.

import 'package:azaman/business_orders/order_screen.dart';
import 'package:azaman/business_orders/orders_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/business_page_harness.dart';
import '../support/shop_server.dart';
import '../support/unlock_test_support.dart';

Future<FakePhone> _show(
  WidgetTester tester,
  ShopServer server, {
  String? order,
  bool sure = true,
  double text = 1,
  Size size = const Size(390, 1500),
}) async {
  final phone = FakePhone(answer: sure);
  await showPage(
    tester,
    server,
    BusinessOrdersPage(businessId: 'b1', orderId: order),
    text: text,
    size: size,
    more: unlockedBy(phone),
  );
  return phone;
}

double _top(WidgetTester tester, String key) =>
    tester.getTopLeft(byKey(key)).dy;

void main() {
  for (final stage in ['PACKED', 'READY']) {
    testWidgets('a locked $stage order cannot be handed over from details', (
      tester,
    ) async {
      final server = ShopServer(
        orders: [
          orderJson('a', {
            'stage': stage,
            'nextStages': stage == 'READY' ? [] : ['READY'],
            'pickupLocked': true,
            'canHandOver': true,
          }),
        ],
      );
      await _show(tester, server, order: 'a');
      expect(find.textContaining('get a new code'), findsOneWidget);
      expect(byKey('order-handover'), findsNothing);
      expect(byKey('order-handover-now'), findsNothing);
      expect(server.said, isEmpty);
    });
  }

  testWidgets(
    'the reviewed rider fee names the current service and never dispatches',
    (tester) async {
      const courier = {'kind': 'COURIER', 'name': 'East'};
      final order = orderJson('a', {
        'fulfilment': 'DELIVERY',
        'courier': courier,
        'courierOptions': [courier],
        'canOfferDeliveryFee': true,
      });
      final server = ShopServer(orders: [order]);
      await _show(tester, server, order: 'a');
      await typeIn(tester, 'offer-fee-amount', '8.199');
      await tapKey(tester, 'offer-fee');
      expect(server.said, isEmpty);
      await typeIn(tester, 'offer-fee-amount', '8.1');
      await tapKey(tester, 'offer-fee');
      expect(find.textContaining('East ·'), findsOneWidget);
      expect(server.said, isEmpty);
      server.answer = {
        'orderId': 'a',
        'fee': {
          'version': 1,
          'amountGhs': '8.10',
          'courier': courier,
          'status': 'PENDING',
          'expiresAt': '2040-12-30T10:00:00Z',
        },
      };
      await tapKey(tester, 'offer-fee-confirm');
      expect(server.said, hasLength(1));
      expect(server.last.path, '/shop/orders/a/delivery-fee');
      expect(server.last.body, {
        'amountGhs': '8.10',
        'version': 0,
        'courier': courier,
      });
    },
  );

  testWidgets(
    'pending delivery fee stops dispatch even with an assigned rider',
    (tester) async {
      const own = {'kind': 'IN_HOUSE'};
      final server = ShopServer(
        orders: [
          orderJson('a', {
            'fulfilment': 'DELIVERY',
            'stage': 'PACKED',
            'nextStages': ['OUT_FOR_DELIVERY'],
            'courier': own,
            'courierOptions': [own],
            'deliveryFee': {
              'version': 1,
              'amountGhs': '6.00',
              'courier': own,
              'status': 'PENDING',
              'expiresAt': '2040-12-30T10:00:00Z',
            },
          }),
        ],
      );
      await _show(tester, server, order: 'a');
      expect(find.textContaining('Awaiting approval'), findsOneWidget);
      expect(byKey('order-next'), findsNothing);
      expect(byKey('order-handover'), findsNothing);
    },
  );

  testWidgets(
    'a configured delivery cannot use early handover instead of dispatch',
    (tester) async {
      const own = {'kind': 'IN_HOUSE'};
      const other = {'kind': 'COURIER', 'name': 'Parcel Desk'};
      final server = ShopServer(
        orders: [
          orderJson('a', {
            'fulfilment': 'DELIVERY',
            'canHandOver': true,
            'dispatchRequired': true,
            'courier': own,
            'courierOptions': [own, other],
          }),
        ],
      );
      await _show(tester, server, order: 'a');
      expect(byKey('order-handover-now'), findsNothing);
      expect(byKey('order-handover'), findsNothing);
      expect(byKey('order-courier-COURIER-Parcel Desk'), findsOneWidget);
      expect(server.said, isEmpty);
    },
  );

  testWidgets('delivery can switch to an approved backup without dispatching', (
    tester,
  ) async {
    const own = {'kind': 'IN_HOUSE'};
    const other = {'kind': 'COURIER', 'name': 'Parcel Desk'};
    final order = orderJson('a', {
      'fulfilment': 'DELIVERY',
      'courier': own,
      'courierOptions': [own, other],
    });
    final server = ShopServer(orders: [order]);
    await _show(tester, server, order: 'a');
    expect(find.text('Store rider'), findsOneWidget);
    expect(find.text('Use a store rider'), findsNothing);
    server.answer = {
      'order': {...order, 'courier': other},
    };
    await tapKey(tester, 'order-courier-COURIER-Parcel Desk');
    expect(server.said, hasLength(1));
    expect(server.last.path, '/shop/orders/a/courier');
    expect(server.last.body, {
      'courier': other,
      'previous': own,
      'expectedDeliveryFeeVersion': null,
    });
  });

  for (final retired in [false, true]) {
    testWidgets(
      'a delivery needs an available service before sending (retired $retired)',
      (tester) async {
        final server = ShopServer(
          orders: [
            orderJson('a', {
              'fulfilment': 'DELIVERY',
              'stage': 'PACKED',
              'nextStages': ['OUT_FOR_DELIVERY'],
              if (retired)
                'courier': {'kind': 'COURIER', 'name': 'Old service'},
              'courierOptions': [
                {'kind': 'IN_HOUSE'},
              ],
            }),
          ],
        );
        await _show(tester, server, order: 'a');
        expect(byKey('order-next'), findsNothing);
        expect(find.text('Use a store rider'), findsOneWidget);
        expect(server.said, isEmpty);
      },
    );
  }

  testWidgets('staff send the fee version reviewed for this rider', (
    tester,
  ) async {
    const own = {'kind': 'IN_HOUSE'};
    final order = orderJson('a', {
      'fulfilment': 'DELIVERY',
      'stage': 'PACKED',
      'nextStages': ['OUT_FOR_DELIVERY'],
      'courier': own,
      'courierOptions': [own],
      'deliveryFee': {
        'version': 7,
        'amountGhs': '15.00',
        'courier': own,
        'status': 'ACCEPTED',
        'expiresAt': '2040-12-30T10:00:00Z',
      },
    });
    final server = ShopServer(orders: [order]);
    await _show(tester, server, order: 'a');
    server.answer = {
      'order': {...order, 'stage': 'OUT_FOR_DELIVERY'},
    };
    await tapKey(tester, 'order-next');
    expect(server.said, hasLength(1));
    expect(server.last.body, {
      'stage': 'OUT_FOR_DELIVERY',
      'expectedCourier': own,
      'expectedDeliveryFeeVersion': 7,
    });
  });

  for (final courier in [
    null,
    {'kind': 'IN_HOUSE'},
    {'kind': 'COURIER', 'name': 'East Express'},
  ]) {
    testWidgets('sending checks the service seen by staff ($courier)', (
      tester,
    ) async {
      final order = orderJson('a', {
        'fulfilment': 'DELIVERY',
        'stage': 'PACKED',
        'nextStages': ['OUT_FOR_DELIVERY'],
        'courier': courier,
        'courierOptions': [?courier],
      });
      final server = ShopServer(orders: [order]);
      await _show(tester, server, order: 'a');
      server.answer = {
        'order': {...order, 'stage': 'OUT_FOR_DELIVERY'},
      };
      await tapKey(tester, 'order-next');
      expect(server.said, hasLength(1));
      expect(server.last.path, '/shop/orders/a/stage');
      expect(server.last.body, {
        'stage': 'OUT_FOR_DELIVERY',
        'expectedCourier': courier,
        'expectedDeliveryFeeVersion': null,
      });
    });
  }

  testWidgets(
    'a redispatch keeps the former courier in its own history entry',
    (tester) async {
      final server = ShopServer(
        orders: [
          orderJson('a', {
            'fulfilment': 'DELIVERY',
            'stage': 'OUT_FOR_DELIVERY',
            'nextStages': [],
            'courier': {'kind': 'IN_HOUSE'},
            'history': [
              {
                'step': 'OUT_FOR_DELIVERY',
                'courier': {'kind': 'COURIER', 'name': 'First Courier'},
              },
              {'step': 'TAKEN_BACK', 'backTo': 'PACKED'},
              {
                'step': 'OUT_FOR_DELIVERY',
                'courier': {'kind': 'IN_HOUSE'},
              },
            ],
          }),
        ],
      );
      await _show(tester, server, order: 'a');
      expect(find.text('First Courier'), findsNothing);
      await tapKey(tester, 'order-past');
      expect(find.text('First Courier'), findsOneWidget);
      expect(find.text('Store rider'), findsNWidgets(2));
    },
  );

  testWidgets('pickup cannot choose a delivery service', (tester) async {
    final server = ShopServer(
      orders: [
        orderJson('a', {
          'courierOptions': [
            {'kind': 'IN_HOUSE'},
          ],
        }),
      ],
    );
    await _show(tester, server, order: 'a');
    expect(find.text('Use a store rider'), findsNothing);
  });

  testWidgets('the list: what is wrong first, then new, no codes or USDC', (
    tester,
  ) async {
    final server =
        ShopServer(
            orders: [
              orderJson('a', {'paymentState': 'PROOF_TO_CHECK'}),
              orderJson('b', {
                'stage': 'PACKED',
                'nextStages': ['READY'],
                'paymentState': 'CONFIRMED',
                'branchNeeded': true,
                'customer': {'displayName': 'Kojo'},
              }),
            ],
          )
          ..problems = [
            problemJson('p1', {
              'order': {'id': 'z', 'orderRef': 'ORD-z'},
              'customer': {'displayName': 'Yaw'},
            }),
          ];
    await _show(tester, server);
    expect(find.text('It is damaged'), findsOneWidget);
    expect(find.textContaining('Yaw'), findsOneWidget);
    expect(
      _top(tester, 'shop-problem-p1'),
      lessThan(_top(tester, 'shop-order-a')),
    );
    expect(find.textContaining('No branch yet'), findsOneWidget);
    expect(find.textContaining('USDC'), findsNothing);
    expect(find.textContaining('AWAITING'), findsNothing);
  });

  testWidgets(
    'a new shop request can be accepted or cancelled before payment',
    (tester) async {
      final server = ShopServer(
        orders: [
          orderJson('a', {'awaitingShop': true, 'canHandOver': false}),
        ],
      );
      await _show(tester, server, order: 'a');
      expect(find.text('Accept before payment'), findsOneWidget);
      expect(byKey('order-handover-now'), findsNothing);
      expect(byKey('order-cancel'), findsOneWidget);
      await tapKey(tester, 'order-next');
      expect(server.last.body, {'stage': 'ACCEPTED'});
    },
  );

  testWidgets('the next step is one tap and is sent once', (tester) async {
    final server = ShopServer();
    await _show(tester, server, order: 'a');
    expect(find.text('Kente shirt'), findsOneWidget);
    expect(find.textContaining('M'), findsWidgets);
    expect(find.text('× 2'), findsOneWidget);
    await tester.tap(byKey('order-next'));
    await tester.tap(byKey('order-next'));
    await settle(tester);
    expect(server.said, hasLength(1));
    expect(server.last.path, '/shop/orders/a/stage');
    expect(server.last.body, {'stage': 'ACCEPTED'});
  });

  testWidgets('a wrong step is taken back; the kitchen may say no', (
    tester,
  ) async {
    final server = ShopServer(
      orders: [
        orderJson('a', {
          'stage': 'ACCEPTED',
          'nextStages': ['PACKED'],
          'canStepBack': true,
          'stageBefore': null,
        }),
      ],
    );
    await _show(tester, server, order: 'a');
    server.refuse = (409, 'KITCHEN_STARTED', 'The kitchen is cooking this.');
    await tapKey(tester, 'order-back');
    expect(server.last.path, '/shop/orders/a/stage/back');
    expect(server.last.body, {'from': 'ACCEPTED'});
    expect(find.text('The kitchen is cooking this.'), findsOneWidget);
  });

  testWidgets('the branch is asked before anything else', (tester) async {
    final server = ShopServer(
      orders: [
        orderJson('a', {'branchNeeded': true}),
      ],
    )..branches = twoBranches;
    await _show(tester, server, order: 'a');
    expect(byKey('order-next'), findsNothing);
    await tapKey(tester, 'order-branch');
    await tapKey(tester, 'order-branch-tema');
    expect(server.last.path, '/shop/orders/a/branch');
    expect(server.last.body, {'locationId': 'tema'});
    expect(byKey('order-stage'), findsOneWidget);
  });

  testWidgets('a paid order is cancelled with a reason and proof', (
    tester,
  ) async {
    final server = ShopServer(
      orders: [
        orderJson('a', {'paymentState': 'CONFIRMED', 'payment': 'PAID'}),
      ],
    )..answer = {'moneyOwedGhs': '240.00'};
    final phone = await _show(tester, server, order: 'a');
    await tapKey(tester, 'order-cancel');
    await tapKey(tester, 'cancel-do');
    expect(server.said, isEmpty, reason: 'a reason is needed');
    await tapKey(tester, 'cancel-why-We do not have it');
    await tapKey(tester, 'cancel-do');
    expect(phone.asked, 1);
    expect(server.said, hasLength(1));
    expect(server.last.path, '/shop/orders/a/cancel');
    expect(server.last.body, {'reason': 'We do not have it'});
    expect(find.textContaining('240.00 back to Ama Mensah'), findsOneWidget);
  });

  testWidgets('without the proof nothing is cancelled', (tester) async {
    final server = ShopServer(
      orders: [
        orderJson('a', {'paymentState': 'CONFIRMED', 'payment': 'PAID'}),
      ],
    );
    await _show(tester, server, order: 'a', sure: false);
    await tapKey(tester, 'order-cancel');
    await tapKey(tester, 'cancel-why-We are closed');
    await tapKey(tester, 'cancel-do');
    expect(server.said, isEmpty);
  });

  testWidgets('several are cancelled together and each answer is said', (
    tester,
  ) async {
    final server = ShopServer(orders: [orderJson('a'), orderJson('b')])
      ..answer = {
        'results': [
          {'orderId': 'a', 'cancelled': true, 'moneyOwedGhs': null},
          {
            'orderId': 'b',
            'cancelled': false,
            'message': 'It was handed over already.',
          },
        ],
      };
    await _show(tester, server);
    await tapKey(tester, 'shop-orders-choose');
    await tapKey(tester, 'shop-order-open-a');
    await tapKey(tester, 'shop-order-open-b');
    await tapKey(tester, 'shop-orders-cancel-chosen');
    await typeIn(tester, 'cancel-reason', 'The market burned');
    await tapKey(tester, 'cancel-do');
    expect(server.last.path, '/shop/orders/cancel');
    expect(server.last.body, {
      'orderIds': ['a', 'b'],
      'reason': 'The market burned',
    });
    expect(find.text('1 of 2 are cancelled'), findsOneWidget);
    expect(find.text('It was handed over already.'), findsOneWidget);
  });

  group('something is wrong', () {
    ShopServer broken([Json more = const {}, Json order = const {}]) =>
        ShopServer(
          orders: [
            orderJson('a', {
              'stage': 'HANDED_OVER',
              'nextStages': <String>[],
              'canHandOver': false,
              'problems': [problemJson('p1', more)],
              ...order,
            }),
          ],
        );

    testWidgets('money back needs the amount and proof', (tester) async {
      final server = broken({'wants': 'MONEY_BACK'});
      final phone = await _show(tester, server, order: 'a');
      await tapKey(tester, 'order-problem');
      expect(find.textContaining('A button is gone.'), findsWidgets);
      await tapKey(tester, 'answer-money');
      await tapKey(tester, 'answer-next');
      await tapKey(tester, 'answer-All of it');
      await tapKey(tester, 'answer-next');
      expect(phone.asked, 1);
      expect(server.last.path, '/shop/problems/p1/answer');
      expect(server.last.body, {'answer': 'MONEY_BACK', 'amountGhs': '240.00'});
    });

    testWidgets('not agreed says why; a refusal stays on the page', (
      tester,
    ) async {
      final server = broken();
      await _show(tester, server, order: 'a');
      await tapKey(tester, 'order-problem');
      await tapKey(tester, 'answer-no');
      await tapKey(tester, 'answer-next');
      await typeIn(tester, 'answer-note', 'It was worn.');
      server.refuse = (409, 'ALREADY', 'This was answered already.');
      await tapKey(tester, 'answer-next');
      expect(server.last.body, {'answer': 'REFUSED', 'note': 'It was worn.'});
      expect(find.text('This was answered already.'), findsOneWidget);
    });

    testWidgets('staff who may not give money back are told so', (
      tester,
    ) async {
      final server = ShopServer(
        owner: false,
        rights: const ['orders.manage'],
        orders: broken({'wants': 'MONEY_BACK'}).orders,
      );
      await _show(tester, server, order: 'a');
      await tapKey(tester, 'order-problem');
      expect(byKey('answer-money'), findsNothing);
      expect(find.textContaining('Ask the owner'), findsOneWidget);
    });

    testWidgets('an exchange books what came back and what went out', (
      tester,
    ) async {
      final server = broken({'status': 'EXCHANGE'});
      await _show(tester, server, order: 'a');
      await tapKey(tester, 'order-goods');
      await tapKey(tester, 'more-back-i-a');
      await tapKey(tester, 'goods-next');
      await tapKey(tester, 'goods-next');
      expect(server.last.path, '/shop/problems/p1/goods');
      expect(server.last.body, {
        'back': [
          {'itemId': 'i-a', 'quantity': 1},
        ],
        'given': [
          {'productId': 'shirt', 'quantity': 1, 'size': 'M'},
        ],
      });
    });
  });

  testWidgets('who may only look sees no button', (tester) async {
    final server = ShopServer(owner: false, rights: const ['orders.view']);
    await _show(tester, server, order: 'a');
    expect(byKey('order-stage'), findsOneWidget);
    for (final key in ['order-next', 'order-back', 'order-cancel']) {
      expect(byKey(key), findsNothing);
    }
  });

  testWidgets('without the right to orders the page says so', (tester) async {
    await _show(
      tester,
      ShopServer(owner: false, rights: const ['employees.view']),
    );
    expect(find.textContaining('do not look after the orders'), findsOneWidget);
  });

  for (final (status, stage, visible) in [
    ('AWAITING_PAYMENT', 'OUT_FOR_DELIVERY', true),
    ('PAID', 'OUT_FOR_DELIVERY', true),
    ('PAID', 'HANDED_OVER', false),
    ('COMPLETED', 'HANDED_OVER', false),
    ('CANCELLED', 'PACKED', false),
    ('REFUNDED', null, false),
    ('EXPIRED', null, false),
  ]) {
    testWidgets('delivery contact visibility for $status and $stage', (
      tester,
    ) async {
      final server = ShopServer(
        orders: [
          orderJson('a', {
            'status': status,
            'stage': stage,
            'fulfilment': 'DELIVERY',
            'nextStages': <String>[],
            'canHandOver': visible,
            'customerNotes': 'Call at the private gate',
            'deliveryNotes': 'Ring twice',
            'deliveryAddress': {
              'line1': '12 Oxford Street',
              'area': 'Osu',
              'city': 'Accra',
              'phone': '0244123456',
            },
          }),
        ],
      );
      await _show(tester, server, order: 'a', size: const Size(390, 2200));
      expect(byKey('order-stage'), findsOneWidget);
      for (final key in ['order-call', 'order-address', 'order-note']) {
        expect(byKey(key), visible ? findsOneWidget : findsNothing);
      }
      if (!visible) {
        for (final detail in [
          '0244123456',
          'Oxford Street',
          'Ring twice',
          'private gate',
        ]) {
          expect(find.textContaining(detail), findsNothing);
        }
      }
      expect(server.said, isEmpty);
    });
  }

  testWidgets('finished orders stand on their own page', (tester) async {
    final server = ShopServer(orders: [])
      ..done = [
        orderJson('d', {
          'status': 'CANCELLED',
          'cancelled': {'by': 'CUSTOMER', 'reason': 'Too slow'},
          'canHandOver': false,
          'nextStages': <String>[],
        }),
      ];
    await _show(tester, server);
    expect(find.textContaining('Nothing to pack'), findsOneWidget);
    await tapKey(tester, 'shop-orders-finished');
    await tapKey(tester, 'finished-d');
    expect(find.text('Cancelled'), findsOneWidget);
    expect(find.text('By the customer: Too slow'), findsOneWidget);
    expect(byKey('order-cancel'), findsNothing);
  });

  testWidgets('an order that does not load says so and can be tried again', (
    tester,
  ) async {
    final server = ShopServer()..down = true;
    await _show(tester, server, order: 'a');
    expect(byKey('order-stage'), findsNothing);
    server.down = false;
    await tester.tap(find.text('Try again'));
    await settle(tester);
    expect(byKey('order-stage'), findsOneWidget);
  });

  testWidgets('everything fits a small phone with large text', (tester) async {
    final server = ShopServer(
      orders: [
        orderJson('a', {
          'customerNotes': 'Please ring twice, the gate is loud.',
          'fulfilment': 'DELIVERY',
          'deliveryAddress': {
            'line1': '12 Oxford Street',
            'area': 'Osu',
            'city': 'Accra',
            'phone': '0244123456',
          },
          'problems': [problemJson('p1')],
        }),
        orderJson('b'),
      ],
    );
    await _show(tester, server, text: 1.6, size: const Size(320, 700));
    await tester.scrollUntilVisible(
      byKey('shop-order-open-a'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tapKey(tester, 'shop-order-open-a');
    expect(find.byType(OrderScreen), findsOneWidget);
    await tapKey(tester, 'order-problem');
    await tapKey(tester, 'answer-exchange');
    await tapKey(tester, 'answer-next');
    expect(tester.takeException(), isNull);
  });
}
