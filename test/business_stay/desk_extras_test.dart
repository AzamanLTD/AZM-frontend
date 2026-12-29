import 'package:azaman/business_stay/desk_bill.dart';
import 'package:azaman/models/hotel_staff_models.dart';
import 'package:azaman/screens/worker/hotel/front_desk_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/business_page_harness.dart';

const _stay = {
  'id': 'r1',
  'status': 'CHECKED_IN',
  'customer': {'username': 'Ama'},
  'room': {'id': 'room1', 'roomNumber': '101'},
};

const _extra = {
  'id': 'extra1',
  'name': 'Laundry',
  'quantity': 3,
  'unitPriceGhs': '7.10',
  'lineTotalGhs': '21.30',
  'postedByHotel': true,
};

class _Hotel extends BusinessServer {
  _Hotel({super.owner, super.rights});

  @override
  String get kind => 'HOSPITALITY';

  int reads = 0;
  bool lost = false;
  bool wrongPrice = false;
  final Json bill = {
    'reservationId': 'r1',
    'reservationStatus': 'CHECKED_IN',
    'room': _stay['room'],
    'businessProfileId': 'b1',
    'reviewedCash': true,
    'reviewedCharges': true,
    'enabled': true,
    'status': 'OPEN',
    'settled': false,
    'tabId': 'tab1',
    'items': [],
    'totals': null,
  };

  @override
  Answer read(String path, Map<String, String> query) {
    if (path == '/hotel/stays/r1/bill') {
      reads++;
      if (wrongPrice && reads == 3) {
        return (
          200,
          {
            'success': true,
            'data': {
              ...bill,
              'items': [
                {..._extra, 'unitPriceGhs': '7.11'},
              ],
            },
          },
        );
      }
      return (200, {'success': true, 'data': bill});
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
    if (method != 'POST' || path != '/hotel/stays/r1/charges/reviewed') {
      return (404, {'success': false});
    }
    bill.addAll({
      'items': [_extra],
      'totals': {
        'subtotalGhs': '21.30',
        'taxTotalGhs': '1.07',
        'totalGhs': '22.37',
      },
    });
    return (
      201,
      {
        'success': true,
        if (!lost)
          'charge': {
            'reservationId': 'r1',
            'roomId': 'room1',
            'tabId': 'tab1',
            'itemId': 'extra1',
          },
      },
    );
  }
}

Future<void> _open(WidgetTester tester, _Hotel desk) async {
  await showPage(tester, desk, const FrontDeskOf(businessId: 'b1'));
  await tapKey(tester, 'stay-bill-r1');
}

Future<void> _review(WidgetTester tester) async {
  await tapKey(tester, 'desk-add-extra');
  expect(
    tester.widget<FilledButton>(byKey('desk-extra-review')).onPressed,
    isNull,
  );
  await typeIn(tester, 'desk-extra-name', ' Laundry ');
  await typeIn(tester, 'desk-extra-price', '7.1');
  await typeIn(tester, 'desk-extra-count', '3');
  await tapKey(tester, 'desk-extra-review');
  expect(find.textContaining('21.30 before tax'), findsOneWidget);
}

void main() {
  test('manual extras use exact, positive GHS for one to 99 units', () {
    for (final text in ['0', '-1', '1.001', '1e3', '1,00', '1000000000']) {
      expect(DeskExtra.parse('Water', text, '1'), isNull);
    }
    for (final count in ['-1', '0', '1.2', '1e1', '100']) {
      expect(DeskExtra.parse('Water', '0.01', count), isNull);
    }
    expect(DeskExtra.parse(' ', '1', '1'), isNull);
    expect(DeskExtra.parse('a' * 201, '1', '1'), isNull);
    expect(DeskExtra.parse('Water', '0.01', '99')?.totalGhs, '0.99');
  });

  test('extras require an open, enabled bill reviewed for this hotel', () {
    final desk = _Hotel();
    final stay = FrontDeskStay.fromJson(_stay);
    DeskBill read(Json patch) => DeskBill.read(
      {
        'success': true,
        'data': {...desk.bill, ...patch},
      },
      'b1',
      stay,
    );
    expect(read({}).mayPostExtra, isTrue);
    for (final patch in <Json>[
      {'status': 'FINALIZED'},
      {'status': 'PAID', 'settled': true},
      {'status': 'NONE', 'tabId': null},
      {'enabled': false},
      {'reviewedCash': false},
      {'reviewedCharges': false},
      {
        'items': [_extra],
      },
    ]) {
      expect(read(patch).mayPostExtra, isFalse);
    }
    expect(() => read({'businessProfileId': 'b2'}), throwsFormatException);
  });

  testWidgets('view and cash rights alone never allow adding a charge', (
    tester,
  ) async {
    final desk = _Hotel(
      owner: false,
      rights: const ['hotel.folio.view', 'hotel.folio.settle'],
    );
    await _open(tester, desk);
    expect(byKey('desk-add-extra'), findsNothing);
    expect(desk.said, isEmpty);
  });

  testWidgets('review posts one exact line, with payment kept separate', (
    tester,
  ) async {
    final desk = _Hotel(
      owner: false,
      rights: const ['hotel.folio.view', 'hotel.folio.post'],
    );
    await _open(tester, desk);
    await _review(tester);
    expect(desk.said, isEmpty);
    await tapKey(tester, 'desk-extra-confirm');
    expect(desk.said.single.path, '/hotel/stays/r1/charges/reviewed');
    expect(desk.last.body, {
      'name': 'Laundry',
      'priceGhs': '7.10',
      'quantity': 3,
      'expectedRoomId': 'room1',
      'expectedTabId': 'tab1',
      'expectedItemIds': [],
      'expectedTotalGhs': null,
    });
    expect(desk.reads, 3);
    expect(find.text('3 × Laundry'), findsOneWidget);
    expect(find.textContaining('22.37'), findsOneWidget);
    expect(byKey('desk-cash'), findsNothing);
  });

  testWidgets('a room change before posting prevents the write', (
    tester,
  ) async {
    final desk = _Hotel();
    await _open(tester, desk);
    await _review(tester);
    desk.bill['room'] = {'id': 'room2'};
    await tapKey(tester, 'desk-extra-confirm');
    expect(desk.said, isEmpty);
    expect(byKey('desk-add-extra'), findsNothing);
    expect(byKey('desk-bill-refresh'), findsOneWidget);
  });

  for (final lost in [false, true]) {
    testWidgets(
      '${lost ? 'lost' : 'mismatched'} answer needs a read and never replays the charge',
      (tester) async {
        final desk = _Hotel()
          ..lost = lost
          ..wrongPrice = !lost;
        await _open(tester, desk);
        await _review(tester);
        await tapKey(tester, 'desk-extra-confirm');
        expect(byKey('desk-add-extra'), findsNothing);
        expect(byKey('desk-cash'), findsNothing);
        expect(find.textContaining('check for Laundry'), findsOneWidget);
        await tapKey(tester, 'desk-bill-refresh');
        expect(desk.said, hasLength(1));
        expect(find.text('3 × Laundry'), findsOneWidget);
        expect(byKey('desk-cash'), findsOneWidget);
      },
    );
  }
}
