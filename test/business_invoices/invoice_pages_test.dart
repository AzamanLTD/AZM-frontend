// A business's invoices on the phone: what is still to come, making one,
// sending it, and what may be done with it after.

import 'package:azaman/business_invoices/invoice_data.dart';
import 'package:azaman/business_invoices/invoice_screen.dart';
import 'package:azaman/business_invoices/invoice_steps.dart';
import 'package:azaman/business_invoices/invoices_screen.dart';
import 'package:azaman/visual/az_light.dart' show azClockProvider;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/business_page_harness.dart';

/// A Friday, at noon in Ghana.
final _now = DateTime.utc(2026, 12, 25, 12);

const _ama = {'id': 7, 'username': 'ama', 'displayName': 'Ama Mensah'};

Json _invoice(String id, String status, {Json more = const {}}) => {
  'id': id,
  'invoiceRef': 'AZM-20261225-000$id',
  'status': status,
  'currency': 'GHS',
  // The server sends amounts as numbers here.
  'billTotalGhs': 151,
  'customer': _ama,
  'createdAt': '2026-12-20T10:00:00.000Z',
  'dueDate': null,
  'lineItems': [
    {
      'description': 'Delivery',
      'quantity': 2,
      'unitPriceGhs': 70,
      'lineTotalGhs': 140,
    },
  ],
  'taxLines': [
    {'name': 'VAT', 'computedAmountGhs': 11},
  ],
  ...more,
};

class _Desk extends BusinessServer {
  _Desk({super.rights, super.owner});

  @override
  String get kind => 'RETAIL';

  List<Json> all = [
    _invoice('1', 'SENT', more: {'dueDate': '2026-12-22T00:00:00.000Z'}),
    _invoice('2', 'SENT', more: {'dueDate': '2026-12-25T00:00:00.000Z'}),
    _invoice('3', 'DRAFT'),
  ];
  Json waiting = {'count': 2, 'ghs': '302.00', 'late': 1, 'lateGhs': '151.00'};
  Json reminder = {'can': true, 'lastAt': null, 'toCheck': false};
  Json paid = {'canMark': true, 'canUndo': false, 'recorded': null};
  bool more = false;
  List<Json> people = [_ama];
  final asked = <(String, Map<String, String>)>[];

  /// The next write happens, and its answer is lost on the way back.
  bool loseAnswer = false;

  @override
  Answer read(String path, Map<String, String> query) {
    asked.add((path, query));
    if (path == '/invoices/stats') {
      return (
        200,
        {
          'success': true,
          'stats': {'waiting': waiting},
        },
      );
    }
    if (path == '/business/invoices/people') {
      return (200, {'success': true, 'people': people});
    }
    if (path == '/business/customers/lookup') {
      return query['azamanId'] == 'AZM-351000692'
          ? (
              200,
              {
                'success': true,
                'customer': {'id': 9, 'username': 'kofi'},
              },
            )
          : (404, {'success': false, 'message': 'Customer not found.'});
    }
    if (path == '/business/products/manage') {
      return (
        200,
        {
          'success': true,
          'products': [
            {'id': 'g1', 'name': 'Rice', 'priceGhs': '35.50'},
          ],
          'counts': <String, int>{},
        },
      );
    }
    if (path == '/business/invoices') {
      if (query['cursor'] != null) {
        return (
          200,
          {
            'success': true,
            'invoices': [_invoice('9', 'PAID')],
            'hasMore': false,
          },
        );
      }
      final state = query['status'];
      return (
        200,
        {
          'success': true,
          'invoices': [
            for (final i in all)
              if (state == null || i['status'] == state) i,
          ],
          'hasMore': more,
          'nextCursor': more ? '3' : null,
        },
      );
    }
    final id = path.split('/').last;
    final one = all.where((i) => i['id'] == id).firstOrNull;
    return one == null
        ? (404, {'success': false, 'message': 'Invoice not found.'})
        : (
            200,
            {
              'success': true,
              'invoice': one,
              'outsidePayment': paid,
              'reminder': reminder,
            },
          );
  }

  @override
  Answer act(String method, String path, Json body) {
    if (path == '/business/invoices') {
      if (loseAnswer) {
        loseAnswer = false;
        return (502, {'success': false, 'message': 'Bad gateway'});
      }
      final made = _invoice('${all.length + 1}', 'DRAFT');
      all = [made, ...all];
      return (201, {'success': true, 'invoice': made});
    }
    final parts = path.split('/');
    final at = all.indexWhere((i) => parts.contains(i['id']));
    final status = switch (parts.last) {
      'send' => 'SENT',
      'mark-paid' => 'PAID',
      'undo-paid' => 'SENT',
      'void' => 'VOIDED',
      _ => all[at]['status'],
    };
    if (parts.last == 'remind') {
      reminder = {
        'can': false,
        'lastAt': _now.toIso8601String(),
        'toCheck': false,
      };
    }
    all[at] = {
      ...all[at],
      'status': status,
      if (status == 'PAID') ...{
        'paidAt': _now.toIso8601String(),
        'paymentMethod': body['method'],
      },
      if (parts.last == 'enable-recurring') ...{
        'isRecurring': true,
        'recurringInterval': body['interval'],
        'recurringNextDate': '2027-01-25T12:00:00.000Z',
      },
    };
    return (200, {'success': true, 'invoice': all[at]});
  }
}

Future<void> _show(
  WidgetTester tester,
  _Desk server,
  Widget page, {
  double text = 1,
  Size size = const Size(390, 844),
}) => showPage(
  tester,
  server,
  page,
  text: text,
  size: size,
  more: [azClockProvider.overrideWithValue(() => _now)],
);

const _list = InvoicesScreen(businessId: 'biz');
Widget _one(String id) => InvoiceScreen(businessId: 'biz', invoiceId: id);

String _textOf(WidgetTester tester, String key) =>
    tester.widget<Text>(byKey(key)).data!;

Finder _in(String key, String words) =>
    find.descendant(of: byKey(key), matching: find.text(words));

void main() {
  group('the list', () {
    testWidgets('says what is still to come and which are late', (
      tester,
    ) async {
      await _show(tester, _Desk(), _list);
      expect(_textOf(tester, 'invoices-waiting'), 'GH₵\u00a0302.00');
      expect(
        _textOf(tester, 'invoices-late'),
        '2 invoices · GH₵\u00a0151.00 is late',
      );
      expect(_in('invoice-1', 'Ama Mensah'), findsOneWidget);
      expect(_in('invoice-1', 'Late by 3 days'), findsOneWidget);
      expect(_in('invoice-2', 'To pay today'), findsOneWidget);
      expect(_in('invoice-3', 'Not sent yet'), findsOneWidget);
      expect(_in('invoice-1', 'GH₵\u00a0151.00'), findsOneWidget);
    });

    testWidgets('only those that wait, and older ones after', (tester) async {
      final server = _Desk()..more = true;
      await _show(tester, server, _list);
      await tapKey(tester, 'show-Waiting');
      expect(server.asked.last.$2['status'], 'SENT');
      expect(byKey('invoice-3'), findsNothing);
      await tapKey(tester, 'invoices-more');
      expect(server.asked.last.$2['cursor'], '3');
      expect(byKey('invoice-9'), findsOneWidget);
      expect(byKey('invoices-more'), findsNothing);
    });

    testWidgets('a word finds one, asked once after the typing', (
      tester,
    ) async {
      final server = _Desk()..more = true;
      await _show(tester, server, _list);
      server.asked.clear();
      await typeIn(tester, 'invoice-word', 'a');
      await typeIn(tester, 'invoice-word', 'ama');
      await settle(tester);
      expect(server.asked.map((a) => a.$2['q']), ['ama']);
    });

    testWidgets('what is not known is a dash, never 0', (tester) async {
      await _show(
        tester,
        _Desk()
          ..waiting = {}
          ..all = [
            _invoice(
              '1',
              'SENT',
              more: {'currency': null, 'billTotalGhs': null},
            ),
          ],
        _list,
      );
      expect(_textOf(tester, 'invoices-waiting'), '—');
      expect(_in('invoice-1', '—'), findsOneWidget);
      expect(find.textContaining('0.00'), findsNothing);
    });

    testWidgets('who may only look makes none', (tester) async {
      await _show(
        tester,
        _Desk(owner: false, rights: ['invoices.view']),
        _list,
      );
      expect(byKey('invoice-1'), findsOneWidget);
      expect(byKey('invoice-new'), findsNothing);
    });

    testWidgets('a notice opens its invoice on top', (tester) async {
      await _show(
        tester,
        _Desk(),
        const InvoicesScreen(businessId: 'biz', invoiceId: '3'),
      );
      expect(byKey('invoice-send'), findsOneWidget);
    });

    testWidgets('fits a small phone with large letters', (tester) async {
      await _show(tester, _Desk(), _list, text: 2, size: const Size(320, 640));
      expect(tester.takeException(), isNull);
    });
  });

  group('a new one', () {
    Future<_Desk> toTheEnd(WidgetTester tester) async {
      final server = _Desk();
      await _show(tester, server, const InvoiceSteps(businessId: 'biz'));
      await tapKey(tester, 'who-7');
      await tapKey(tester, 'charge-write');
      await typeIn(tester, 'charge-name', 'Delivery');
      await tapKey(tester, 'charge-next');
      await typeIn(tester, 'charge-each', '70');
      await tapKey(tester, 'more-charge');
      expect(find.text('GH₵\u00a0140.00 in all'), findsOneWidget);
      await tapKey(tester, 'charge-save');
      expect(find.text('GH₵\u00a0140.00 so far'), findsOneWidget);
      await tapKey(tester, 'invoice-next');
      return server;
    }

    testWidgets('three questions, then it is looked at before it is sent', (
      tester,
    ) async {
      final server = await toTheEnd(tester);
      expect(find.text('By Friday 1 January.'), findsOneWidget);
      await tapKey(tester, 'invoice-make');
      expect(server.last.path, '/business/invoices');
      expect(server.last.body, {
        'customerId': 7,
        'currency': 'GHS',
        'lineItems': [
          {'description': 'Delivery', 'quantity': 2, 'unitPrice': '70.00'},
        ],
        'dueDate': '2027-01-01',
      });
      // The whole of it is the server's figure, with the tax it added.
      expect(_textOf(tester, 'invoice-total'), 'GH₵\u00a0151.00');
      expect(find.text('VAT'), findsOneWidget);
      expect(_textOf(tester, 'invoice-state'), 'Not sent yet');
      await tapKey(tester, 'invoice-send');
      expect(server.last.path, '/business/invoices/4/send');
      expect(byKey('invoice-paid'), findsOneWidget);
    });

    testWidgets('no day is no day, and a line for them goes along', (
      tester,
    ) async {
      final server = await toTheEnd(tester);
      await tapKey(tester, 'pay-No day');
      expect(find.text('The invoice will not name a day.'), findsOneWidget);
      await typeIn(tester, 'invoice-note', 'Thank you');
      await tapKey(tester, 'invoice-make');
      expect(server.last.body.containsKey('dueDate'), isFalse);
      expect(server.last.body['businessNote'], 'Thank you');
    });

    testWidgets('an answer that is lost is asked again with what was typed', (
      tester,
    ) async {
      final server = await toTheEnd(tester)
        ..loseAnswer = true;
      await tapKey(tester, 'invoice-make');
      expect(byKey('invoice-error'), findsOneWidget);
      await tapKey(tester, 'invoice-make');
      expect(server.said, hasLength(2));
      expect(server.said.first.body, server.said.last.body);
      expect(byKey('invoice-send'), findsOneWidget);
    });

    testWidgets('anybody can be found by their AZM-ID', (tester) async {
      final server = _Desk()..people = [];
      await _show(tester, server, const InvoiceSteps(businessId: 'biz'));
      expect(find.textContaining('Ask them for their AZM-ID'), findsOneWidget);
      await typeIn(tester, 'who-word', '351 000 111');
      await tapKey(tester, 'who-find');
      expect(
        _textOf(tester, 'who-error'),
        'Nobody has AZM-351000111. Look at the number again.',
      );
      await typeIn(tester, 'who-word', 'azm351000692');
      await tapKey(tester, 'who-find');
      expect(find.text('What does kofi pay for?'), findsOneWidget);
    });

    testWidgets('what is sold brings its price', (tester) async {
      final server = _Desk();
      await _show(tester, server, const InvoiceSteps(businessId: 'biz'));
      await tapKey(tester, 'who-7');
      await tapKey(tester, 'charge-choose');
      expect(find.text('GH₵\u00a035.50'), findsOneWidget);
      await tapKey(tester, 'pick-g1');
      await tapKey(tester, 'charge-save');
      expect(find.text('GH₵\u00a035.50 so far'), findsOneWidget);
      // And is taken off again.
      await tapKey(tester, 'charge-0');
      await tapKey(tester, 'charge-off');
      expect(byKey('charge-0'), findsNothing);
    });

    testWidgets('fits a small phone with large letters', (tester) async {
      await _show(
        tester,
        _Desk(),
        const InvoiceSteps(businessId: 'biz'),
        text: 2,
        size: const Size(320, 640),
      );
      await tapKey(tester, 'who-7');
      await tapKey(tester, 'charge-write');
      await typeIn(tester, 'charge-name', 'Three days of painting the shop');
      await tapKey(tester, 'charge-next');
      await typeIn(tester, 'charge-each', '1200');
      await tapKey(tester, 'charge-save');
      await tapKey(tester, 'invoice-next');
      expect(tester.takeException(), isNull);
    });
  });

  group('one invoice', () {
    testWidgets('is paid only when the server says so', (tester) async {
      final server = _Desk();
      await _show(tester, server, _one('1'));
      await tapKey(tester, 'invoice-paid');
      await tapKey(tester, 'paid-MOMO');
      server.refuse = (409, 'PAYMENT_TO_CHECK', 'Look at their payment first.');
      await tapKey(tester, 'paid-save');
      expect(_textOf(tester, 'paid-error'), contains('payment first'));
      server.paid = {
        'canMark': false,
        'canUndo': true,
        'recorded': {'by': 'Esi', 'note': null},
      };
      await tapKey(tester, 'paid-save');
      expect(server.last.body, {'method': 'MOMO'});
      expect(
        _textOf(tester, 'invoice-state'),
        'Paid Fri 25 Dec, by MoMo\nWritten down by Esi',
      );
      await tapKey(tester, 'invoice-undo');
      await tapKey(tester, 'sure-yes');
      expect(server.last.path, '/business/invoices/1/undo-paid');
    });

    testWidgets('is reminded once, then it says when', (tester) async {
      final server = _Desk();
      await _show(tester, server, _one('1'));
      await tapKey(tester, 'invoice-remind');
      expect(server.last.path, '/business/invoices/1/remind');
      expect(byKey('invoice-remind'), findsNothing);
      expect(find.textContaining('Once a day is enough'), findsOneWidget);
    });

    testWidgets('a payment they say they made is looked at first', (
      tester,
    ) async {
      await _show(
        tester,
        _Desk()..reminder = {'can': false, 'lastAt': null, 'toCheck': true},
        _one('1'),
      );
      expect(byKey('invoice-check'), findsOneWidget);
      expect(byKey('invoice-paid'), findsNothing);
      expect(byKey('invoice-remind'), findsNothing);
    });

    testWidgets('repeats, and says when the next one is made', (tester) async {
      final server = _Desk();
      await _show(tester, server, _one('1'));
      await tapKey(tester, 'invoice-repeat');
      await tapKey(tester, 'repeat-MONTHLY');
      await tapKey(tester, 'repeat-save');
      expect(server.last.path, '/invoices/1/enable-recurring');
      expect(server.last.body, {'interval': 'MONTHLY'});
      expect(_in('invoice-repeat', 'Every month'), findsOneWidget);
      expect(_in('invoice-repeat', 'Next Mon 25 Jan'), findsOneWidget);
    });

    testWidgets('is cancelled after one question', (tester) async {
      final server = _Desk();
      await _show(tester, server, _one('1'));
      await tapKey(tester, 'invoice-cancel');
      expect(server.said, isEmpty);
      await tapKey(tester, 'sure-yes');
      expect(server.last.path, '/business/invoices/1/void');
      expect(_textOf(tester, 'invoice-state'), 'Cancelled');
      expect(byKey('invoice-cancel'), findsNothing);
    });

    testWidgets('offers only what somebody may do', (tester) async {
      await _show(
        tester,
        _Desk(owner: false, rights: ['invoices.view'])
          ..paid = {'canMark': false}
          ..reminder = {'can': false},
        _one('1'),
      );
      expect(find.text('Delivery'), findsOneWidget);
      for (final key in ['paid', 'remind', 'repeat', 'cancel', 'chat']) {
        expect(byKey('invoice-$key'), findsNothing, reason: key);
      }
    });

    testWidgets('fits a small phone with large letters', (tester) async {
      await _show(
        tester,
        _Desk(),
        _one('1'),
        text: 2,
        size: const Size(320, 640),
      );
      expect(tester.takeException(), isNull);
    });
  });

  test('an AZM-ID is read however it is typed', () {
    expect(azamanIdOf('AZM-351000692'), 'AZM-351000692');
    expect(azamanIdOf('azm 351 000 692'), 'AZM-351000692');
    expect(azamanIdOf('351000692'), 'AZM-351000692');
    expect(azamanIdOf('Ama'), isNull);
    expect(azamanIdOf('0244'), isNull);
  });
}
