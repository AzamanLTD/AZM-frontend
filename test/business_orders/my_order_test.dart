// The customer's own order: paying the shop, cancelling while nobody took it
// on, and "Something is wrong" with the shop's answer.

import 'package:azaman/marketplace/shop/shop_order_screen.dart';
import 'package:flutter/material.dart';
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

void main() {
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
    await tapKey(tester, 'my-problem-take-back');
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
