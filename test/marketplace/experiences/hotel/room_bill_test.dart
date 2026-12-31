// ROOM BILL inside Your stay: the stay's one bill, from check-in. What is on
// it and who ordered it, the total in cedis (an unknown price is said, never
// 0), room service and paying through the dine-in tab screen, and the guest
// who booked adding who is staying with them.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:azaman/launch/launch_edition.dart';
import 'package:azaman/marketplace/experiences/hotel/hotel_experience.dart';
import 'package:azaman/models/marketplace_booking_models.dart';
import 'package:azaman/models/room_bill_models.dart';
import 'package:azaman/providers/marketplace_booking_provider.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/services/room_bill_service.dart';
import 'package:azaman/services/shared_bill_service.dart';

const _nb = ' ';

ReservationSummary _stay({String status = 'CHECKED_IN'}) {
  final s = DateTime.utc(2026, 12, 11, 14);
  return ReservationSummary.fromJson({
    'id': 'res-1',
    'reservationRef': 'RES-7Q2K',
    'status': status,
    'startDatetime': s.toIso8601String(),
    'endDatetime': s.add(const Duration(days: 2)).toIso8601String(),
    'partySize': 2,
    'currency': 'GHS',
    'amountGhs': '900.00',
    'amountUsdc': '0',
    'businessProfile': {
      'businessName': 'Labadi Beach Hotel',
      'bizId': 'BIZ-H',
      'category': 'HOSPITALITY',
    },
    'room': {'id': 'room-204', 'roomNumber': '204', 'floor': 2},
  });
}

Map<String, dynamic> _billJson({
  String status = 'OPEN',
  String role = 'HOST',
  bool canAddCompanion = true,
  bool canOrder = true,
  bool canPay = false,
  bool enabled = true,
  List<Map<String, dynamic>>? items,
  Object? totals = const {
    'subtotalGhs': '947.35',
    'taxTotalGhs': '0.00',
    'totalGhs': '947.35',
  },
  List<Map<String, dynamic>> companions = const [],
}) => {
  'enabled': enabled,
  'reservationId': 'res-1',
  'status': status,
  'tabId': status == 'NONE' ? null : 'tab-9',
  'label': 'Room 204',
  'settled': status == 'CLOSED' || status == 'PAID',
  'host': {'id': 1, 'username': 'ama'},
  'companions': companions,
  'items':
      items ??
      [
        {
          'id': 'l1',
          'name': 'Room 204 · 2 nights',
          'quantity': 1,
          'lineTotalGhs': '900.00',
          'orderedBy': null,
          'postedByHotel': true,
        },
        {
          'id': 'l2',
          'name': 'Jollof',
          'quantity': 1,
          'lineTotalGhs': '12.35',
          'orderedBy': {'id': 2, 'username': 'kofi'},
          'postedByHotel': false,
        },
        {
          'id': 'l3',
          'name': 'Minibar',
          'quantity': 1,
          'lineTotalGhs': '25.00',
          'orderedBy': null,
          'postedByHotel': true,
        },
        {
          'id': 'l4',
          'name': 'Banku',
          'quantity': 1,
          'lineTotalGhs': '10.00',
          'orderedBy': null,
          'postedByHotel': true,
        },
      ],
  'totals': totals,
  'viewer': {
    'role': role,
    'canAddCompanion': canAddCompanion,
    'canOrder': canOrder,
    'canPay': canPay,
  },
};

class _FakeRoomBills extends RoomBillService {
  _FakeRoomBills(this.json) : super(ApiClient());
  Map<String, dynamic> json;
  int reads = 0;
  final added = <String>[];

  @override
  Future<RoomBill> bill(String reservationId) async {
    reads += 1;
    return RoomBill.fromJson(json);
  }

  @override
  Future<RoomBill> addCompanion(String reservationId, String userId) async {
    added.add(userId);
    json = {
      ...json,
      'companions': [
        {'id': int.parse(userId), 'username': 'kofi'},
      ],
    };
    return RoomBill.fromJson(json);
  }
}

class _FakeSharedBills extends SharedBillService {
  _FakeSharedBills() : super(ApiClient());

  @override
  Future<List<BillFriend>> friends() async => const [
    BillFriend(userId: '2', friendshipId: 'f1', name: 'kofi'),
  ];
}

Future<_FakeRoomBills> _pump(
  WidgetTester tester, {
  ReservationSummary? stay,
  Map<String, dynamic>? bill,
  bool? launch,
}) async {
  SharedPreferences.setMockInitialValues({});
  await tester.binding.setSurfaceSize(const Size(390, 1800));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  final fake = _FakeRoomBills(bill ?? _billJson());
  final router = GoRouter(
    routes: [
      GoRoute(
        path: '/',
        builder: (_, _) => YourStayScreen(
          reservationId: 'res-1',
          now: DateTime.utc(2026, 12, 12, 9),
        ),
      ),
      GoRoute(
        path: '/business-market/dine-in/:tabId',
        builder: (_, s) =>
            Scaffold(body: Text('dine-in ${s.pathParameters['tabId']}')),
      ),
    ],
  );
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        launchEditionServerProvider.overrideWith((ref) => launch),
        myReservationsProvider.overrideWith((ref) async => [stay ?? _stay()]),
        roomBillServiceProvider.overrideWithValue(fake),
        sharedBillServiceProvider.overrideWithValue(_FakeSharedBills()),
      ],
      child: MaterialApp.router(routerConfig: router),
    ),
  );
  for (var i = 0; i < 8; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
  return fake;
}

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 8; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

void main() {
  testWidgets(
    'an open bill: lines, who ordered them, the total, room service',
    (tester) async {
      await _pump(tester);
      expect(find.byKey(const Key('room-bill')), findsOneWidget);
      expect(find.text('Room bill'), findsOneWidget);
      expect(find.text('Open'), findsOneWidget);
      expect(find.text('Room 204 · 2 nights'), findsOneWidget);
      expect(find.text('GH₵${_nb}900.00'), findsWidgets);
      expect(find.text('Ordered by kofi'), findsOneWidget);
      expect(find.text('From the hotel'), findsNWidgets(3));
      expect(find.text('GH₵${_nb}947.35'), findsOneWidget);
      // No tax: no subtotal or tax rows, and never a 0.00.
      expect(find.text('Tax'), findsNothing);
      expect(find.text('GH₵${_nb}0.00'), findsNothing);
      expect(find.byKey(const Key('room-bill-pay')), findsNothing);

      await tester.ensureVisible(find.byKey(const Key('room-bill-order')));
      await tester.tap(find.byKey(const Key('room-bill-order')));
      await _settle(tester);
      expect(find.text('dine-in tab-9'), findsOneWidget);
    },
  );

  testWidgets('the bill brought: pay or split it; no more companions', (
    tester,
  ) async {
    await _pump(
      tester,
      launch: false,
      bill: _billJson(
        status: 'FINALIZED',
        canOrder: false,
        canPay: true,
        canAddCompanion: false,
        companions: [
          {'id': 2, 'username': 'kofi'},
        ],
      ),
    );
    expect(find.text('Ready to pay'), findsOneWidget);
    expect(find.text('Pay or split the bill'), findsOneWidget);
    expect(find.text('Shared by ama, kofi'), findsOneWidget);
    expect(find.byKey(const Key('room-bill-add-companion')), findsNothing);
    expect(find.byKey(const Key('room-bill-order')), findsNothing);
    await tester.ensureVisible(find.byKey(const Key('room-bill-pay')));
    await tester.tap(find.byKey(const Key('room-bill-pay')));
    await _settle(tester);
    expect(find.text('dine-in tab-9'), findsOneWidget);
  });

  testWidgets('a final bill is reviewed without promising a wallet or split', (
    tester,
  ) async {
    await _pump(
      tester,
      launch: true,
      bill: _billJson(status: 'FINALIZED', canPay: true),
    );
    expect(find.text('Bill ready'), findsOneWidget);
    expect(find.text('Review room bill'), findsOneWidget);
    expect(find.text('Pay or split the bill'), findsNothing);
    expect(find.byKey(const Key('room-bill-order')), findsNothing);
    expect(find.byKey(const Key('room-bill-add-companion')), findsNothing);
    final review = find.byKey(const Key('room-bill-review'));
    await tester.ensureVisible(review);
    await tester.tap(review);
    await _settle(tester);
    expect(find.text('dine-in tab-9'), findsOneWidget);
  });

  for (final status in ['OPEN', 'FINALIZED']) {
    testWidgets('disabled $status room bill keeps all lines read only', (
      tester,
    ) async {
      await _pump(
        tester,
        launch: true,
        bill: _billJson(
          enabled: false,
          status: status,
          canPay: status == 'FINALIZED',
          items: [
            for (var i = 1; i <= 7; i++)
              {
                'id': 'charge-$i',
                'name': 'Charge $i',
                'quantity': 1,
                'lineTotalGhs': '5.00',
              },
          ],
          totals: {'totalGhs': '35.00', 'subtotalGhs': '35.00'},
        ),
      );
      expect(find.text('Charge 7'), findsOneWidget);
      expect(find.textContaining('view only'), findsOneWidget);
      for (final key in ['pay', 'review', 'open', 'order', 'add-companion']) {
        expect(find.byKey(Key('room-bill-$key')), findsNothing);
      }
    });
  }

  testWidgets('a disabled settled bill keeps its receipt', (tester) async {
    await _pump(
      tester,
      launch: true,
      stay: _stay(status: 'CHECKED_OUT'),
      bill: _billJson(status: 'PAID', enabled: false),
    );
    expect(find.text('See the receipt'), findsOneWidget);
    expect(find.byKey(const Key('room-bill-add-companion')), findsNothing);
    await tester.ensureVisible(find.byKey(const Key('room-bill-open')));
    await tester.tap(find.byKey(const Key('room-bill-open')));
    await _settle(tester);
    expect(find.text('dine-in tab-9'), findsOneWidget);
  });

  testWidgets('the guest who booked adds who is staying with them', (
    tester,
  ) async {
    final fake = await _pump(tester, launch: true);
    expect(find.textContaining('Pay the hotel directly'), findsOneWidget);
    expect(find.textContaining('split it'), findsNothing);
    await tester.ensureVisible(
      find.byKey(const Key('room-bill-add-companion')),
    );
    await tester.tap(find.byKey(const Key('room-bill-add-companion')));
    await _settle(tester);
    expect(find.text("Who's staying with you?"), findsOneWidget);
    expect(find.textContaining('front desk confirms payment'), findsOneWidget);
    expect(find.textContaining('pay their part'), findsNothing);
    await tester.tap(find.byKey(const Key('ask-friend-2')));
    await _settle(tester);
    expect(fake.added, ['2']);
    expect(find.text('kofi is on your room bill.'), findsOneWidget);
    expect(find.text('Shared by ama, kofi'), findsOneWidget);
  });

  testWidgets('a paid bill reads Paid, with the receipt one tap away', (
    tester,
  ) async {
    await _pump(
      tester,
      stay: _stay(status: 'CHECKED_OUT'),
      bill: _billJson(
        status: 'CLOSED',
        canOrder: false,
        canAddCompanion: false,
      ),
    );
    expect(find.text('Paid'), findsWidgets);
    expect(find.byKey(const Key('room-bill-open')), findsOneWidget);
    expect(find.text('See the receipt'), findsOneWidget);
  });

  testWidgets('before check-in the bill is not asked for', (tester) async {
    final early = await _pump(tester, stay: _stay(status: 'CONFIRMED'));
    expect(early.reads, 0);
    expect(find.byKey(const Key('room-bill')), findsNothing);
  });

  testWidgets('switched off, or no bill yet: nothing shows', (tester) async {
    final off = await _pump(
      tester,
      bill: _billJson(status: 'NONE', enabled: false, items: const []),
    );
    expect(off.reads, 1);
    expect(find.byKey(const Key('room-bill')), findsNothing);
  });

  testWidgets('an unpriced line is said, and the total is not invented', (
    tester,
  ) async {
    await _pump(
      tester,
      bill: _billJson(
        items: [
          {
            'id': 'l1',
            'name': 'Laundry',
            'quantity': 2,
            'lineTotalGhs': null,
            'orderedBy': null,
            'postedByHotel': true,
          },
        ],
        totals: null,
      ),
    );
    expect(find.text('2 × Laundry'), findsOneWidget);
    expect(find.text('No price set'), findsOneWidget);
    expect(find.text('Some prices are not set'), findsOneWidget);
    expect(find.text('GH₵${_nb}0.00'), findsNothing);
  });
}
