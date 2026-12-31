import 'package:azaman/business_stay/desk_bill.dart';
import 'package:azaman/launch/launch_edition.dart';
import 'package:azaman/models/hotel_staff_models.dart';
import 'package:azaman/screens/worker/hotel/front_desk_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/business_page_harness.dart';

const _stay = {
  'id': 'r1',
  'status': 'CHECKED_IN',
  'customer': {'username': 'Ama'},
  'room': {'id': 'room1', 'roomNumber': '101'},
};

Json _bill() => {
  'reservationId': 'r1',
  'reservationStatus': 'CHECKED_IN',
  'room': _stay['room'],
  'businessProfileId': 'b1',
  'reviewedCash': true,
  'enabled': true,
  'status': 'OPEN',
  'settled': false,
  'tabId': 'tab1',
  'items': [
    {
      'id': 'l1',
      'name': 'Laundry',
      'quantity': 2,
      'lineTotalGhs': '22.90',
      'postedByHotel': true,
    },
  ],
  'totals': {
    'subtotalGhs': '22.90',
    'taxTotalGhs': '1.01',
    'totalGhs': '23.91',
  },
};

const _paid = {
  'status': 'PAID',
  'settled': true,
  'paymentMethod': 'CASH',
  'cashRecord': {
    'match': 'MATCHED',
    'receiptId': 'receipt-123',
    'paidAt': '2031-01-12T10:05:00.000Z',
    'amountGhs': '23.91',
    'receivedGhs': '25.00',
    'changeGhs': '1.09',
    'currency': 'GHS',
  },
};

class _Desk extends BusinessServer {
  _Desk({super.rights, super.owner});
  @override
  String get kind => 'HOSPITALITY';
  final data = _bill();
  bool loseReply = false;
  Json? receiptPatch;
  int reads = 0;

  @override
  Answer read(String path, Map<String, String> query) {
    if (path == '/hotel/stays/r1/bill') {
      reads++;
      return (200, {'success': true, 'data': data});
    }
    if (path == '/hotel/front-desk') {
      return (
        200,
        {
          'success': true,
          'overview': {
            'arrivalList': [],
            'departureList': [_stay],
            'inHouseList': [_stay],
          },
        },
      );
    }
    return (200, {'success': true, 'waiting': <Json>[]});
  }

  @override
  Answer act(String method, String path, Json body) {
    if (method == 'POST' && path == '/hotel/stays/r1/open') {
      data.addAll(_bill());
      return (200, {'success': true, 'data': data});
    }
    if (method != 'POST' || path != '/hotel/stays/r1/settle-cash') {
      return (404, {'success': false});
    }
    data.addAll(_paid);
    return (
      200,
      {
        'success': true,
        if (!loseReply) 'data': {...data, ...?receiptPatch},
      },
    );
  }
}

Future<void> _open(WidgetTester tester, _Desk desk) async {
  await showPage(tester, desk, const FrontDeskOf(businessId: 'b1'));
  await tapKey(tester, 'stay-bill-r1');
}

Future<void> _record(WidgetTester tester) async {
  await typeIn(tester, 'desk-cash', '25');
  await tapKey(tester, 'desk-cash-review');
  expect(find.textContaining('Give back'), findsOneWidget);
  await tapKey(tester, 'desk-cash-confirm');
}

void main() {
  testWidgets('a final bill calls for review without a second cash payment', (
    tester,
  ) async {
    final desk = _Desk();
    desk.data['status'] = 'FINALIZED';
    await showPage(
      tester,
      desk,
      const FrontDeskOf(businessId: 'b1'),
      more: [launchEditionServerProvider.overrideWith((ref) => true)],
    );
    await tapKey(tester, 'stay-bill-r1');
    expect(find.textContaining('Check the payment record'), findsOneWidget);
    expect(find.text('Sent to the guest for payment.'), findsNothing);
    expect(byKey('desk-cash'), findsNothing);
    expect(byKey('desk-cash-review'), findsNothing);
  });

  test('only a complete, enabled and matching open bill allows cash', () {
    final stay = FrontDeskStay.fromJson(_stay);
    DeskBill read(Json patch) => DeskBill.read(
      {
        'success': true,
        'data': {..._bill(), ...patch},
      },
      'b1',
      stay,
    );
    expect(read({}).mayTakeCash, isTrue);
    for (final patch in <Json>[
      {'enabled': false},
      {'reviewedCash': false},
      {'status': 'FINALIZED'},
      {
        'items': [
          for (var i = 0; i < 2; i++)
            {
              'id': 'l1',
              'name': 'Laundry',
              'quantity': 1,
              'lineTotalGhs': '11.45',
            },
        ],
      },
      {
        'items': [
          {'id': 12, 'name': 'Laundry', 'quantity': 2, 'lineTotalGhs': '22.90'},
        ],
      },
      {
        'items': [
          {
            'id': 'l1',
            'name': 'Laundry',
            'quantity': 2.5,
            'lineTotalGhs': '22.90',
          },
        ],
      },
      {'totals': null},
      {
        'totals': {
          'subtotalGhs': '22.90',
          'taxTotalGhs': '1.01',
          'totalGhs': '23.90',
        },
      },
      _paid,
    ]) {
      expect(read(patch).mayTakeCash, isFalse);
    }
    for (final patch in <Json>[
      {'reservationId': 'r2'},
      {'businessProfileId': 'b2'},
      {
        'room': {'id': 'room2'},
      },
      {'status': 'PAID'},
      {
        ..._paid,
        'cashRecord': {...(_paid['cashRecord'] as Map), 'changeGhs': '0.00'},
      },
    ]) {
      expect(() => read(patch), throwsFormatException);
    }
  });

  testWidgets('opening a walk-in bill adds no custom charge or payment', (
    tester,
  ) async {
    final desk = _Desk();
    desk.data.addAll({
      'canOpenBill': true,
      'status': 'NONE',
      'tabId': null,
      'items': [],
      'totals': null,
    });
    await _open(tester, desk);
    await tapKey(tester, 'desk-open-bill');
    expect(desk.said, isEmpty);
    await tapKey(tester, 'desk-open-confirm');
    expect(desk.said.single.path, '/hotel/stays/r1/open');
    expect(desk.last.body, {'roomId': 'room1'});
    expect(byKey('desk-cash'), findsOneWidget);
  });

  testWidgets('the bill stays hidden without view rights', (tester) async {
    final desk = _Desk(owner: false, rights: const ['hotel.folio.settle']);
    await showPage(tester, desk, const FrontDeskOf(businessId: 'b1'));
    expect(byKey('stay-checkout-r1'), findsOneWidget);
    expect(byKey('stay-bill-r1'), findsNothing);
    expect(desk.reads, 0);
  });

  testWidgets('a viewer can check the ledger but cannot settle', (
    tester,
  ) async {
    final desk = _Desk(owner: false, rights: const ['hotel.folio.view']);
    await _open(tester, desk);
    expect(find.text('2 × Laundry'), findsOneWidget);
    expect(byKey('desk-cash'), findsNothing);
    desk.data.addAll({
      ..._paid,
      'cashRecord': {...(_paid['cashRecord'] as Map), 'match': 'MISMATCH'},
    });
    await tapKey(tester, 'desk-bill-refresh');
    expect(
      find.textContaining('ledger amount or currency differs'),
      findsOneWidget,
    );
    expect(desk.said, isEmpty);
  });

  testWidgets('cash needs a review and a separate confirmed receipt', (
    tester,
  ) async {
    final desk = _Desk();
    await _open(tester, desk);
    for (final amount in ['23.90', '25.001']) {
      await typeIn(tester, 'desk-cash', amount);
      expect(
        tester.widget<FilledButton>(byKey('desk-cash-review')).onPressed,
        isNull,
      );
    }
    await typeIn(tester, 'desk-cash', '25');
    await tapKey(tester, 'desk-cash-review');
    expect(desk.said, isEmpty);
    expect(find.textContaining('1.09'), findsOneWidget);
    await tapKey(tester, 'desk-cash-confirm');
    expect(desk.said.single.path, '/hotel/stays/r1/settle-cash');
    expect(desk.last.body, {
      'expectedRoomId': 'room1',
      'expectedTabId': 'tab1',
      'expectedItemIds': ['l1'],
      'expectedTotalGhs': '23.91',
      'cashReceived': '25.00',
      'idempotencyKey': isNotEmpty,
    });
    expect(find.text('Receipt receipt-123'), findsOneWidget);
    expect(find.text('Matches the income ledger.'), findsOneWidget);
    expect(byKey('desk-cash'), findsNothing);
  });

  testWidgets('a missing answer requires a read and never resends cash', (
    tester,
  ) async {
    final desk = _Desk()..loseReply = true;
    await _open(tester, desk);
    await _record(tester);
    expect(find.textContaining('Payment not confirmed'), findsOneWidget);
    expect(desk.reads, 2);
    expect(find.text('Cash payment'), findsNothing);
    expect(byKey('desk-cash'), findsNothing);
    await tapKey(tester, 'desk-bill-refresh');
    expect(find.text('Receipt receipt-123'), findsOneWidget);
    expect(desk.said, hasLength(1));
    expect(desk.reads, 3);
  });

  for (final changed in ['tab', 'charge', 'description', 'room', 'paid']) {
    testWidgets(
      'cash rechecks a changed $changed even when the total is unchanged',
      (tester) async {
        final desk = _Desk();
        await _open(tester, desk);
        final item = (desk.data['items'] as List).first as Map;
        switch (changed) {
          case 'tab':
            desk.data['tabId'] = 'different';
          case 'charge':
            item['id'] = 'different';
          case 'description':
            item['name'] = 'Breakfast';
          case 'room':
            desk.data['room'] = {'id': 'room2'};
          case 'paid':
            desk.data.addAll(_paid);
        }
        await _record(tester);
        expect(desk.reads, 2);
        expect(desk.said, isEmpty);
        expect(find.textContaining('Payment not confirmed'), findsOneWidget);
        expect(byKey('desk-cash'), findsNothing);
      },
    );
  }

  for (final invalid in ['charges', 'review', 'hotel', 'ledger']) {
    testWidgets('an unexpected $invalid in the cash receipt needs a refresh', (
      tester,
    ) async {
      final desk = _Desk()
        ..receiptPatch = switch (invalid) {
          'charges' => {
            'items': [
              {
                'id': 'replaced',
                'name': 'Laundry',
                'quantity': 2,
                'lineTotalGhs': '22.90',
                'postedByHotel': true,
              },
            ],
          },
          'review' => {'reviewedCash': false},
          'hotel' => {'businessProfileId': 'b2'},
          _ => {
            'cashRecord': {
              ...(_paid['cashRecord'] as Map),
              'match': 'MISMATCH',
            },
          },
        };
      await _open(tester, desk);
      await _record(tester);
      expect(find.textContaining('Payment not confirmed'), findsOneWidget);
      expect(find.text('Receipt receipt-123'), findsNothing);
      expect(byKey('desk-cash'), findsNothing);
      expect(desk.said, hasLength(1));
      await tapKey(tester, 'desk-bill-refresh');
      expect(find.text('Receipt receipt-123'), findsOneWidget);
      expect(desk.said, hasLength(1));
    });
  }

  testWidgets('a changed total forces staff to read the bill again', (
    tester,
  ) async {
    final desk = _Desk()
      ..refuse = (409, 'BILL_TOTAL_CHANGED', 'The bill changed.');
    await _open(tester, desk);
    await _record(tester);
    expect(find.text('The bill changed.'), findsOneWidget);
    expect(byKey('desk-cash'), findsNothing);
    await tapKey(tester, 'desk-bill-refresh');
    expect(
      tester.widget<TextField>(byKey('desk-cash')).controller!.text,
      isEmpty,
    );
    expect(desk.said, hasLength(1));
  });
}
