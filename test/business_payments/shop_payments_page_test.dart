// Payments to check: the shop reads a proof, says whether the money came, and
// sees only what the server made of it. Money is never confirmed or given back
// without the person's own proof, a second person is told who was first, and an
// answer that never came is not called a success or a failure.

import 'dart:async';

import 'package:azaman/business_payments/shop_payment.dart';
import 'package:azaman/business_payments/shop_payment_face.dart';
import 'package:azaman/business_payments/shop_payments_api.dart';
import 'package:azaman/business_payments/shop_payments_page.dart';
import 'package:azaman/pay_outside/outside_payment_api.dart' show BillKind;
import 'package:azaman/services/money_unlock.dart';
import 'package:azaman/services/socket_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../support/secure_storage_stub.dart';
import '../support/shop_payments_server.dart';

class _Lock implements MoneyUnlockCoordinator {
  _Lock({this.opens = true});
  final bool opens;
  int asked = 0;

  @override
  Future<bool> get isAvailable async => true;

  @override
  Future<MoneyUnlockResult> authenticate() async {
    asked += 1;
    return MoneyUnlockResult(
      opens ? MoneyUnlockOutcome.unlocked : MoneyUnlockOutcome.cancelled,
    );
  }
}

class _Socket implements SocketService {
  final listeners = <void Function(Map<String, dynamic>)>{};

  @override
  void onOutsidePayment(void Function(Map<String, dynamic>) cb) =>
      listeners.add(cb);
  @override
  void removeOutsidePaymentListener(void Function(Map<String, dynamic>) cb) =>
      listeners.remove(cb);

  void tell(Map<String, dynamic> event) {
    for (final listener in listeners.toList()) {
      listener(event);
    }
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

final _socket = _Socket();

Future<_Lock> _pump(
  WidgetTester tester,
  ShopPaymentsServer server, {
  (BillKind, String)? open,
  bool unlocks = true,
  double text = 1,
  Size size = const Size(390, 844),
}) async {
  stubSecureStorage(token: 'signed-in');
  SharedPreferences.setMockInitialValues({});
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  _socket.listeners.clear();
  final lock = _Lock(opens: unlocks);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        shopPaymentsApiProvider.overrideWithValue(
          ShopPaymentsApi(client: server.client),
        ),
        moneyUnlockCoordinatorProvider.overrideWithValue(lock),
        socketServiceProvider.overrideWithValue(_socket),
      ],
      child: MaterialApp(
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: TextScaler.linear(text)),
          child: child!,
        ),
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: TextButton(
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => open == null
                        ? const ShopPaymentsPage(shop: 'biz-1')
                        : ShopPaymentsPage.one(open: open),
                  ),
                ),
                child: const Text('Under it'),
              ),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('Under it'));
  await _settle(tester);
  return lock;
}

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 8; i++) {
    await tester.pump(const Duration(milliseconds: 200));
  }
}

Finder _key(String key) => find.byKey(ValueKey(key));

Future<void> _tap(WidgetTester tester, String key) async {
  await tester.ensureVisible(_key(key));
  await tester.pump();
  await tester.tap(_key(key));
  await _settle(tester);
}

Future<void> _type(WidgetTester tester, String key, String text) async {
  await tester.enterText(_key(key), text);
  await tester.pump();
}

/// Whether the button [key] can be pressed.
bool _on(WidgetTester tester, String key) => tester
    .getSemantics(_key(key))
    .getSemanticsData()
    .flagsCollection
    .isEnabled
    .toBoolOrNull()!;

void main() {
  group('amounts', () {
    test('what a person types becomes the exact amount, or nothing', () {
      expect(typedCedis('45'), '45.00');
      expect(typedCedis('1,250.5'), '1250.50');
      expect(typedCedis(' 45. '), '45.00');
      for (final not in ['', '0', '0.00', '4.555', '-4', 'abc', '4,5.6.7']) {
        expect(typedCedis(not), isNull, reason: not);
      }
    });

    test('the difference is exact, and unknown is not a difference', () {
      expect(paymentDifference('60.00', '62.00')!.words, 'GH₵\u00A02.00 less');
      expect(paymentDifference('70.10', '70.00')!.words, 'GH₵\u00A00.10 more');
      expect(paymentDifference('62.00', '62.00')!.same, isTrue);
      expect(paymentDifference(null, '62.00'), isNull);
      expect(cedis(null), '—');
    });

    test('the counts in words', () {
      String said(int waiting, int owed) {
        final c = ShopPaymentCounts(waiting: waiting, refundsOwed: owed);
        return '${c.title}. ${c.words}';
      }

      expect(said(1, 0), '1 payment to check. Say whether the money came');
      expect(said(3, 1), '3 payments to check. One more is owed money back');
      expect(said(0, 2), 'Money to give back. 2 customers are owed money back');
    });
  });

  testWidgets('the list: who, for what, how much, and what is not right', (
    tester,
  ) async {
    final server = ShopPaymentsServer([
      paymentJson(),
      paymentJson(
        kind: 'TABLE_SHARE',
        id: 'part-1',
        reference: 'SB-261225-4DC2',
        title: 'Your part of a shared bill',
        customer: 'Efua Mensah',
        amount: '62.00',
        attempts: [
          proofJson(amount: '60.00', due: '62.00', pictures: [1]),
        ],
      ),
      paymentJson(
        kind: 'SEAT',
        id: 'seat-1',
        customer: 'Kojo',
        title: null,
        amount: '90.00',
        attempts: [proofJson(amount: null, due: '90.00')],
      ),
      cameJson(id: 'inv-9'),
    ]);
    await _pump(tester, server);
    final asked = server.asked.first;
    expect(asked.path, endsWith('/external-payments/bills/business/biz-1'));
    expect(asked.queryParameters, {
      'status': 'WAITING',
      'sort': 'waiting',
      'page': '0',
    });
    expect(find.text('To check 3'), findsOneWidget);
    expect(find.text('Akosua Asante'), findsOneWidget);
    expect(find.text('GH₵\u00A0320.00'), findsOneWidget);
    expect(find.textContaining('Part of a table bill'), findsOneWidget);
    expect(find.text('GH₵\u00A02.00 less'), findsOneWidget);
    expect(find.text('—'), findsOneWidget, reason: 'nobody said how much');

    await tester.tap(find.text('Answered'));
    await _settle(tester);
    expect(server.asked.last.queryParameters['status'], 'ANSWERED');
    expect(server.asked.last.queryParameters['sort'], 'newest');
    expect(find.text('Money came'), findsOneWidget);
  });

  testWidgets('it says nothing waits only when the server said so', (
    tester,
  ) async {
    final server = ShopPaymentsServer([])
      ..before = (_) async => ShopPaymentsServer.refuse(503, 'DOWN', 'Down');
    await _pump(tester, server);
    expect(find.text('Nothing to check'), findsNothing);
    expect(find.text('Try again'), findsOneWidget);
    server.before = null;
    await tester.tap(find.text('Try again'));
    await _settle(tester);
    expect(find.text('Nothing to check'), findsOneWidget);
  });

  testWidgets('more are read when asked, and none twice', (tester) async {
    final server = ShopPaymentsServer([
      for (var i = 0; i < 23; i++)
        paymentJson(id: 'inv-$i', customer: 'Customer $i'),
    ]);
    await _pump(tester, server);
    expect(find.text('Customer 22'), findsNothing);
    await _tap(tester, 'payments-more');
    expect(server.asked.last.queryParameters['page'], '1');
    expect(find.text('Customer 22'), findsOneWidget);
    expect(find.text('Customer 19'), findsOneWidget);
    expect(_key('payments-more'), findsNothing);
  });

  testWidgets('"Yes, it came" asks for the person, then says it exactly', (
    tester,
  ) async {
    final server = ShopPaymentsServer([
      paymentJson(),
      paymentJson(id: 'inv-2', customer: 'Kwame Nkansah', amount: '78.00'),
    ]);
    final lock = await _pump(tester, server);
    await _tap(tester, 'payment-row-INVOICE:inv-1');
    expect(find.text('The same amount'), findsOneWidget);
    expect(find.text('No picture was sent'), findsOneWidget);
    expect(find.textContaining('CHEF ABBY KITCHEN'), findsOneWidget);

    await _tap(tester, 'say-came');
    expect(lock.asked, 0, reason: 'only what is sent needs it');
    final waits = Completer<http.Response?>();
    server.before = (request) =>
        request.method == 'POST' ? waits.future : Future.value();
    await tester.ensureVisible(_key('answer-send'));
    await tester.tap(_key('answer-send'));
    await _settle(tester);
    expect(lock.asked, 1);
    expect(find.text('Sending'), findsOneWidget);
    expect(find.text('Money came'), findsNothing, reason: 'nobody said so yet');

    waits.complete(null);
    await _settle(tester);
    expect(server.said, [
      {
        'version': 1,
        'type': 'CONFIRM',
        'received': '320.00',
        'checkedExternally': true,
        'method': 'MOMO',
      },
    ]);
    expect(find.text('Money came'), findsOneWidget);
    expect(find.textContaining('Answered by Abena'), findsOneWidget);
    expect(_key('say-came'), findsNothing);

    // And on to the next one, still unlocked.
    await _tap(tester, 'payment-next');
    expect(find.text('Kwame Nkansah'), findsWidgets);
    await _tap(tester, 'say-came');
    await _tap(tester, 'answer-send');
    expect(lock.asked, 1);
    expect(server.said.last['received'], '78.00');
    expect(_key('payment-next'), findsNothing);
  });

  testWidgets('a "yes" to another amount than the customer says is warned', (
    tester,
  ) async {
    final server = ShopPaymentsServer([
      paymentJson(attempts: [proofJson(amount: '300.00')]),
    ]);
    await _pump(tester, server);
    await _tap(tester, 'payment-row-INVOICE:inv-1');
    await _tap(tester, 'say-came');
    expect(find.textContaining('which is not the same'), findsOneWidget);
  });

  testWidgets('without the person\'s proof nothing is sent', (tester) async {
    final server = ShopPaymentsServer([paymentJson()]);
    final lock = await _pump(tester, server, unlocks: false);
    await _tap(tester, 'payment-row-INVOICE:inv-1');
    await _tap(tester, 'say-came');
    await _tap(tester, 'answer-send');
    expect(lock.asked, 1);
    expect(server.said, isEmpty);
    expect(_key('answer-send'), findsOneWidget, reason: 'still there to send');
    expect(_on(tester, 'answer-send'), isTrue);
  });

  testWidgets('"It did not come" takes the reason the customer reads', (
    tester,
  ) async {
    final server = ShopPaymentsServer([paymentJson()]);
    final lock = await _pump(tester, server);
    await _tap(tester, 'payment-row-INVOICE:inv-1');
    await _tap(tester, 'say-not-come');
    await tester.tap(find.text('Something else'));
    await tester.pump();
    expect(_on(tester, 'answer-send'), isFalse, reason: 'it needs words');
    await _type(tester, 'answer-note', '  The picture is of  another shop. ');
    await _tap(tester, 'answer-send');
    expect(lock.asked, 0, reason: 'no money is confirmed');
    expect(server.said.single, {
      'version': 1,
      'type': 'PROBLEM',
      'reason': 'OTHER',
      'note': 'The picture is of another shop.',
    });
    expect(find.text('Not settled'), findsOneWidget);
    expect(
      find.textContaining('The picture is of another shop.'),
      findsOneWidget,
    );
  });

  testWidgets('"Wrong amount" works out less or more, never the same', (
    tester,
  ) async {
    final server = ShopPaymentsServer([paymentJson()]);
    await _pump(tester, server);
    await _tap(tester, 'payment-row-INVOICE:inv-1');
    await _tap(tester, 'say-amount');
    await _type(tester, 'answer-amount', '320');
    expect(_on(tester, 'answer-send'), isFalse);
    expect(find.textContaining('exactly what was owed'), findsOneWidget);
    await _type(tester, 'answer-amount', '350');
    expect(find.textContaining('GH₵\u00A030.00 more'), findsOneWidget);
    await _type(tester, 'answer-amount', '300.5');
    expect(
      find.textContaining('GH₵\u00A019.50 is still missing'),
      findsOneWidget,
    );
    await _tap(tester, 'answer-send');
    expect(server.said.single, {
      'version': 1,
      'type': 'PROBLEM',
      'reason': 'LESS',
      'received': '300.50',
    });
  });

  testWidgets('a bill that was closed asks what happens with the money', (
    tester,
  ) async {
    final server = ShopPaymentsServer([
      paymentJson(
        kind: 'ORDER',
        id: 'ord-1',
        closed: 'TAKEN',
        then: ['HAND_OVER', 'REFUND'],
      ),
    ]);
    await _pump(tester, server);
    await _tap(tester, 'payment-row-ORDER:ord-1');
    expect(find.textContaining('Someone else has bought'), findsOneWidget);
    await _tap(tester, 'say-came');
    expect(find.text('I will send the money back'), findsNothing);
    await _tap(tester, 'answer-send');
    expect(server.said, isEmpty, reason: 'one more question first');
    expect(_on(tester, 'answer-send'), isFalse);
    await tester.tap(find.text('I will send the money back'));
    await tester.pump();
    await _tap(tester, 'answer-send');
    expect(server.said.single['then'], 'REFUND');
  });

  testWidgets(
    'money goes back in part, and what was written can be put right',
    (tester) async {
      final server = ShopPaymentsServer([cameJson()]);
      final lock = await _pump(
        tester,
        server,
        open: (BillKind.invoice, 'inv-1'),
      );
      await _tap(tester, 'say-give-back');
      await _type(tester, 'answer-amount', '320.01');
      expect(
        find.text('You can give back at most GH₵\u00A0320.00.'),
        findsOneWidget,
      );
      expect(_on(tester, 'answer-send'), isFalse);
      await _type(tester, 'answer-amount', '20');
      expect(_key('answer-reference'), findsNothing, reason: 'amount first');
      await _tap(tester, 'answer-send');
      // Back is one question back, with what was typed still there.
      await tester.binding.handlePopRoute();
      await _settle(tester);
      expect(find.text('20'), findsOneWidget);
      await _tap(tester, 'answer-send');
      await _type(tester, 'answer-reference', ' 7418 ');
      await _tap(tester, 'answer-send');
      expect(lock.asked, 1);
      final day = server.said.single['sentOn'] as String;
      expect(day, matches(r'^\d{4}-\d\d-\d\d$'));
      expect(server.said.single, {
        'version': 2,
        'amount': '20.00',
        'method': 'MOMO',
        'sentOn': day,
        'reference': '7418',
      });
      expect(find.text('GH₵\u00A020.00'), findsOneWidget);
      expect(find.textContaining('has not said yet'), findsOneWidget);

      expect(find.text('Correct what you sent'), findsOneWidget);
      await _tap(tester, 'say-give-back');
      expect(_key('answer-amount'), findsNothing, reason: 'the amount stands');
      await _type(tester, 'answer-reference', '9999');
      await _tap(tester, 'answer-send');
      expect(server.said.last.containsKey('amount'), isFalse);
      expect(server.said.last['reference'], '9999');
    },
  );

  testWidgets('whoever comes second is told who was first', (tester) async {
    final server = ShopPaymentsServer([paymentJson()]);
    await _pump(tester, server);
    await _tap(tester, 'payment-row-INVOICE:inv-1');
    await _tap(tester, 'say-not-come');
    server.rows['INVOICE:inv-1'] = cameJson();
    await _tap(tester, 'answer-send');
    expect(find.textContaining('Abena already answered this'), findsOneWidget);
    expect(find.text('Money came'), findsOneWidget);
    expect(_key('say-not-come'), findsNothing);
  });

  testWidgets('an answer from somebody else shows by itself', (tester) async {
    final server = ShopPaymentsServer([paymentJson()]);
    await _pump(tester, server);
    await _tap(tester, 'payment-row-INVOICE:inv-1');
    await _tap(tester, 'say-came');
    server.rows['INVOICE:inv-1'] = cameJson();
    _socket.tell({
      'kind': 'INVOICE',
      'billId': 'inv-1',
      'businessId': 'biz-1',
      'state': 'PAID',
      'version': 2,
    });
    await _settle(tester);
    expect(_key('answer-send'), findsNothing);
    expect(find.textContaining('Abena already answered this'), findsOneWidget);
  });

  testWidgets('no answer came back: it is read again, not guessed', (
    tester,
  ) async {
    final server = ShopPaymentsServer([paymentJson()]);
    await _pump(tester, server);
    await _tap(tester, 'payment-row-INVOICE:inv-1');

    // Lost on the way there: nothing was saved.
    server.before = (request) async {
      if (request.method == 'POST') throw http.ClientException('gone');
      return null;
    };
    await _tap(tester, 'say-came');
    await _tap(tester, 'answer-send');
    expect(find.textContaining('nothing was saved'), findsOneWidget);
    expect(_key('say-came'), findsOneWidget);

    // Lost on the way back: it was.
    server.before = (request) async {
      if (request.method != 'POST') return null;
      server.rows['INVOICE:inv-1'] = cameJson();
      throw http.ClientException('gone');
    };
    await _tap(tester, 'say-came');
    await _tap(tester, 'answer-send');
    expect(find.textContaining('how the payment stands now'), findsOneWidget);
    expect(find.text('Money came'), findsOneWidget);
  });

  testWidgets('no answer and no reading either: nothing can be answered', (
    tester,
  ) async {
    final server = ShopPaymentsServer([paymentJson()]);
    await _pump(tester, server);
    await _tap(tester, 'payment-row-INVOICE:inv-1');
    await _tap(tester, 'say-came');
    server.before = (_) async => throw http.ClientException('gone');
    await _tap(tester, 'answer-send');
    expect(find.textContaining('not known whether'), findsOneWidget);
    expect(_key('say-came'), findsNothing);
    server.before = null;
    await _tap(tester, 'payment-again');
    expect(_key('say-came'), findsOneWidget);
    expect(find.textContaining('not known whether'), findsNothing);
  });

  testWidgets('a notice opens its payment, and Back leaves', (tester) async {
    final server = ShopPaymentsServer([paymentJson()]);
    await _pump(tester, server, open: (BillKind.invoice, 'inv-1'));
    expect(server.asked.single.path, endsWith('/bills/INVOICE/inv-1'));
    expect(_key('say-came'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await _settle(tester);
    expect(find.text('Under it'), findsOneWidget);
    expect(find.byType(ShopPaymentsPage), findsNothing);
    expect(_socket.listeners, isEmpty);
  });

  testWidgets('from a notice on to all of them', (tester) async {
    final server = ShopPaymentsServer([cameJson()]);
    await _pump(tester, server, open: (BillKind.invoice, 'inv-1'));
    await _tap(tester, 'payments-all');
    expect(find.text('Nothing to check'), findsOneWidget);
  });

  testWidgets('nobody answers for the shop about their own payment', (
    tester,
  ) async {
    final server = ShopPaymentsServer([
      {...paymentJson(), 'role': 'PAYER'},
    ]);
    await _pump(tester, server, open: (BillKind.invoice, 'inv-1'));
    expect(find.textContaining('a payment of your own'), findsOneWidget);
    expect(_key('say-came'), findsNothing);
  });

  testWidgets('the proof: pictures, where it was paid, and what is odd', (
    tester,
  ) async {
    final server = ShopPaymentsServer([
      paymentJson(
        attempts: [
          proofJson(
            status: 'PROBLEM',
            reviewedBy: const {'id': 20, 'name': 'Abena'},
            problem: const {'reason': 'NOT_RECEIVED', 'received': null},
          ),
          proofJson(
            number: 2,
            amount: null,
            transactionId: null,
            pictures: [1, 2],
            paidTo: null,
            old: true,
            usedBefore: [
              {
                'same': 'TRANSACTION_ID',
                'elsewhere': false,
                'confirmed': true,
                'sameCustomer': false,
                'reference': 'INV-1',
                'sentAt': '2026-12-20T09:00:00.000Z',
              },
            ],
          ),
        ],
      ),
    ]);
    await _pump(tester, server);
    await _tap(tester, 'payment-row-INVOICE:inv-1');
    expect(find.textContaining('1 of 2'), findsOneWidget);
    expect(find.textContaining('did not say how much'), findsOneWidget);
    expect(find.text('This transaction ID was used before'), findsOneWidget);
    expect(find.text('Paid to your older details'), findsOneWidget);
    expect(find.textContaining('Not known. This payment is'), findsOneWidget);
    expect(find.text('The proof before'), findsOneWidget);
    expect(find.textContaining('The money did not come.'), findsOneWidget);

    await tester.ensureVisible(find.byType(PageView));
    await tester.pump();
    await tester.tap(find.byType(PageView));
    await _settle(tester);
    expect(find.byTooltip('Close'), findsOneWidget);
    await tester.tap(find.byTooltip('Close'));
    await _settle(tester);
    expect(_key('say-came'), findsOneWidget);
  });

  testWidgets('every face holds the largest text on a small phone', (
    tester,
  ) async {
    final server = ShopPaymentsServer([
      paymentJson(
        customer: 'Nana Akua Serwaa Boateng-Mensah',
        amount: '12840.00',
        attempts: [proofJson(amount: '12000.00', due: '12840.00')],
      ),
    ]);
    await _pump(tester, server, text: 2, size: const Size(320, 640));
    await _tap(tester, 'payment-row-INVOICE:inv-1');
    for (final what in ['say-came', 'say-not-come', 'say-amount']) {
      await _tap(tester, what);
      await tester.ensureVisible(_key('answer-send'));
      await tester.binding.handlePopRoute();
      await _settle(tester);
    }
    expect(tester.takeException(), isNull);
  });
}
