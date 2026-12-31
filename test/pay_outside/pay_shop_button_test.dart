// Every kind of bill leads to the page where the shop is paid directly, and
// only while there is something to pay the shop for.
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:azaman/launch/launch_edition.dart';
import 'package:azaman/marketplace/experiences/hotel/hotel_experience.dart';
import 'package:azaman/models/marketplace_booking_models.dart';
import 'package:azaman/pay_outside/pay_shop_button.dart';
import 'package:azaman/providers/marketplace_booking_provider.dart';
import 'package:azaman/screens/marketplace/dinein_tab_screen.dart';
import 'package:azaman/screens/marketplace/my_transit_trips_screen.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/widgets/marketplace/booking_success_sheet.dart';

import '../fixtures/shared_bill_fixtures.dart';

ReservationSummary _stay({
  String status = 'CONFIRMED',
  String? amountGhs = '900.00',
  Map<String, dynamic>? escrow,
  Map<String, dynamic>? directPayment,
}) => ReservationSummary.fromJson({
  'id': 'res-1',
  'reservationRef': 'RES-1',
  'status': status,
  'startDatetime': '2026-12-26T14:00:00.000Z',
  'endDatetime': '2026-12-28T11:00:00.000Z',
  'partySize': 2,
  'currency': 'GHS',
  'amountGhs': amountGhs,
  'amountUsdc': '0',
  'businessProfile': {
    'businessName': 'Labadi Beach Hotel',
    'category': 'HOSPITALITY',
  },
  'escrow': escrow,
  'metadata': {'directPayment': ?directPayment},
});

TransitBookingSummary _trip({
  String status = 'PENDING',
  String payment = 'UNPAID',
  String? amountGhs = '120.00',
}) => TransitBookingSummary.fromJson({
  'id': 'b-1',
  'bookingRef': 'TRN-1',
  'status': status,
  'pickupAddress': 'Accra',
  'dropoffAddress': 'Kumasi',
  'scheduledAt': '2026-12-26T06:00:00.000Z',
  'amountUsdc': 0,
  'currency': 'GHS',
  'amountGhs': amountGhs,
  'payment': payment,
});

Map<String, dynamic> _tab({String currency = 'GHS'}) => {
  'id': 't-1',
  'status': 'FINALIZED',
  'openedAt': '2026-12-24T11:50:00Z',
  'currency': currency,
  'subtotalGhs': '40.00',
  'taxTotalGhs': '0.00',
  'tipGhs': '0.00',
  'grandTotalGhs': '40.00',
  'businessProfile': {'bizId': 'BIZ-1', 'businessName': 'Chop Bar'},
  'items': <Object>[],
};

/// Shows [page]; the address the button opens is written on the next page.
Future<void> _pump(
  WidgetTester tester,
  Widget page, {
  List<Override> overrides = const [],
}) async {
  SharedPreferences.setMockInitialValues({});
  FlutterSecureStorage.setMockInitialValues({});
  tester.view
    ..physicalSize = const Size(400, 2000)
    ..devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final router = GoRouter(
    routes: [
      GoRoute(path: '/', builder: (_, _) => page),
      GoRoute(
        path: '/pay-outside/:kind/:id',
        builder: (_, s) => Scaffold(body: Text(s.uri.path)),
      ),
      GoRoute(
        path: '/bookings',
        builder: (_, _) => const Scaffold(body: Text('trips')),
      ),
    ],
  );
  addTearDown(router.dispose);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        launchEditionServerProvider.overrideWith((ref) => true),
        ...overrides,
      ],
      child: MaterialApp.router(routerConfig: router),
    ),
  );
  for (var i = 0; i < 6; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

Future<void> _opens(WidgetTester tester, String key, String address) async {
  await tester.tap(find.byKey(ValueKey(key)));
  for (var i = 0; i < 6; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
  expect(find.text(address), findsOneWidget);
}

Map<String, dynamic> _folio({
  String role = 'HOST',
  String status = 'FINALIZED',
}) => {
  'enabled': true,
  'reservationId': 'res-1',
  'reservationStatus': 'CHECKED_IN',
  'tabId': 't-1',
  'status': status,
  'settled': false,
  'host': {'id': 7, 'username': 'ama'},
  'companions': [
    {'id': 9, 'username': 'kofi'},
  ],
  'viewer': {
    'role': role,
    'canPay': status == 'FINALIZED',
    'canOrder': status == 'OPEN',
  },
};

Override _server(
  Map<String, dynamic> tab, {
  Map<String, dynamic>? shared,
  Map<String, dynamic>? room,
  bool sharedError = false,
}) => apiClientProvider.overrideWithValue(
  ApiClient(
    client: MockClient((request) async {
      if (request.url.path.endsWith('/stays/res-1/bill')) {
        return http.Response(jsonEncode({'success': true, 'data': room}), 200);
      }
      if (request.url.path.contains('shared-bills')) {
        if (sharedError) return http.Response('{"code":"UNAVAILABLE"}', 503);
        return shared == null
            ? http.Response('{"code":"SHARED_BILLS_DISABLED"}', 403)
            : http.Response(jsonEncode(shared), 200);
      }
      return http.Response(
        jsonEncode({'tab': tab}),
        200,
        headers: {'content-type': 'application/json; charset=utf-8'},
      );
    }),
  ),
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('a stay can be paid once the hotel took it, until it is paid', () {
    expect(_stay().canPayDirect, isTrue);
    expect(_stay(status: 'CHECKED_IN').canPayDirect, isTrue);
    expect(_stay(status: 'PENDING').canPayDirect, isFalse);
    expect(_stay(status: 'CANCELLED_CUSTOMER').canPayDirect, isFalse);
    expect(_stay(amountGhs: null).canPayDirect, isFalse);
    expect(_stay(escrow: {'status': 'FUNDED'}).canPayDirect, isFalse);
    expect(_stay(escrow: {'status': 'EXPIRED'}).canPayDirect, isTrue);
    final paid = _stay(directPayment: {'amountGhs': '900.00'});
    expect(paid.canPayDirect, isFalse);
    expect(
      paid.directLine,
      'Paid GH₵\u00A0900.00 to Labadi Beach Hotel directly',
    );
    expect(_stay().directLine, isNull);
  });

  test('seats can be paid for while they are kept or confirmed', () {
    expect(_trip().canPayOperator, isTrue);
    expect(_trip(status: 'CONFIRMED').canPayOperator, isTrue);
    expect(_trip(status: 'IN_PROGRESS').canPayOperator, isFalse);
    expect(_trip(status: 'CANCELLED').canPayOperator, isFalse);
    expect(_trip(payment: 'PAID_DIRECT').canPayOperator, isFalse);
    expect(_trip(amountGhs: null).canPayOperator, isFalse);
  });

  testWidgets('a table bill of one person is paid whole', (tester) async {
    await _pump(
      tester,
      const DineInTabScreen(tabId: 't-1'),
      overrides: [_server(_tab())],
    );
    await _opens(tester, 'dinein-pay-shop', '/pay-outside/table/t-1');
  });

  for (final shared in [false, true]) {
    testWidgets('the hotel checks direct room payment, shared $shared', (
      tester,
    ) async {
      await _pump(
        tester,
        const DineInTabScreen(tabId: 't-1'),
        overrides: [
          _server(
            {..._tab(), 'reservationId': 'res-1'},
            room: _folio(role: shared ? 'GUEST' : 'HOST'),
            shared: shared
                ? tableBillJson(
                    stage: 'ready',
                    viewerId: 9,
                    viewerRole: 'GUEST',
                  )
                : null,
          ),
        ],
      );
      expect(find.text('Pay the hotel directly'), findsOneWidget);
      expect(find.textContaining('front desk checks'), findsOneWidget);
      expect(find.textContaining('waiter'), findsNothing);
      expect(find.text('Confirm & Pay'), findsNothing);
      await _opens(
        tester,
        'dinein-pay-shop',
        shared ? '/pay-outside/table_share/s-kofi' : '/pay-outside/table/t-1',
      );
    });
  }

  testWidgets('an open room bill waits for review at checkout', (tester) async {
    await _pump(
      tester,
      const DineInTabScreen(tabId: 't-1'),
      overrides: [
        _server({
          ..._tab(),
          'reservationId': 'res-1',
          'status': 'OPEN',
        }, room: _folio(status: 'OPEN')),
      ],
    );
    expect(find.text('Room bill'), findsOneWidget);
    expect(
      find.text('Review with the front desk at checkout.'),
      findsOneWidget,
    );
    expect(find.text('Request bill'), findsNothing);
    expect(find.byType(PayShopButton), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });

  for (final scenario in <String, Map<String, dynamic>>{
    'unshared companion': _folio(role: 'GUEST'),
    'unknown viewer': _folio(role: 'VISITOR'),
    'stale reservation': {..._folio(), 'reservationId': 'res-2'},
    'different room bill': {..._folio(), 'tabId': 't-2'},
    'stale status': _folio(status: 'OPEN'),
    'settled bill': {..._folio(), 'settled': true},
    'guest checked out': {..._folio(), 'reservationStatus': 'CHECKED_OUT'},
    'disabled folio': {..._folio(), 'enabled': false},
    'no pay permission': {
      ..._folio(),
      'viewer': {'role': 'HOST', 'canPay': false},
    },
  }.entries) {
    testWidgets('no whole-room payment for ${scenario.key}', (tester) async {
      await _pump(
        tester,
        const DineInTabScreen(tabId: 't-1'),
        overrides: [
          _server({..._tab(), 'reservationId': 'res-1'}, room: scenario.value),
        ],
      );
      expect(
        find.text('Check with the front desk before paying.'),
        findsOneWidget,
      );
      expect(find.byType(PayShopButton), findsNothing);
      await tester.pumpWidget(const SizedBox());
    });
  }

  testWidgets('a failed split read cannot fall back to a whole room payment', (
    tester,
  ) async {
    await _pump(
      tester,
      const DineInTabScreen(tabId: 't-1'),
      overrides: [
        _server(
          {..._tab(), 'reservationId': 'res-1'},
          room: _folio(),
          sharedError: true,
        ),
      ],
    );
    expect(find.byType(PayShopButton), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a mismatched companion cannot open someone else’s share', (
    tester,
  ) async {
    await _pump(
      tester,
      const DineInTabScreen(tabId: 't-1'),
      overrides: [
        _server(
          {..._tab(), 'reservationId': 'res-1'},
          room: _folio(role: 'GUEST'),
          shared: tableBillJson(
            stage: 'ready',
            viewerId: 12,
            viewerRole: 'GUEST',
          ),
        ),
      ],
    );
    expect(find.byType(PayShopButton), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a disabled room hides ordering when a live tab refreshes', (
    tester,
  ) async {
    final room = _folio(status: 'OPEN');
    await _pump(
      tester,
      const DineInTabScreen(tabId: 't-1'),
      overrides: [
        _server({
          ..._tab(),
          'reservationId': 'res-1',
          'status': 'OPEN',
        }, room: room),
      ],
    );
    expect(find.text('Browse menu'), findsOneWidget);
    room['enabled'] = false;
    await tester.pump(const Duration(seconds: 10));
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(find.text('Browse menu'), findsNothing);
    expect(
      find.text('Check with the front desk before paying.'),
      findsOneWidget,
    );
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('at a shared table each person pays their own part', (
    tester,
  ) async {
    await _pump(
      tester,
      const DineInTabScreen(tabId: 't-1'),
      overrides: [
        _server(_tab(), shared: tableBillJson(stage: 'ready', viewerId: 9)),
      ],
    );
    await _opens(tester, 'dinein-pay-shop', '/pay-outside/table_share/s-kofi');
  });

  testWidgets('a part that is paid asks for nothing more', (tester) async {
    await _pump(
      tester,
      const DineInTabScreen(tabId: 't-1'),
      overrides: [
        _server(_tab(), shared: tableBillJson(stage: 'paying', viewerId: 7)),
      ],
    );
    expect(find.byKey(const ValueKey('dinein-my-part-paid')), findsOneWidget);
    expect(find.byType(PayShopButton), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('an old bill that is not in cedis has no such button', (
    tester,
  ) async {
    await _pump(
      tester,
      const DineInTabScreen(tabId: 't-1'),
      overrides: [_server(_tab(currency: 'USDC'))],
    );
    expect(find.text('Pay at the table'), findsOneWidget);
    expect(find.byType(PayShopButton), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a confirmed stay is paid from its page', (tester) async {
    await _pump(
      tester,
      const YourStayScreen(reservationId: 'res-1'),
      overrides: [
        myReservationsProvider.overrideWith((ref) async => [_stay()]),
      ],
    );
    expect(find.text('Pay GH₵\u00A0900.00'), findsOneWidget);
    await tester.ensureVisible(find.byKey(const Key('your-stay-pay')));
    await _opens(tester, 'your-stay-pay', '/pay-outside/stay/res-1');
  });

  testWidgets('a stay paid directly says so and asks for nothing', (
    tester,
  ) async {
    await _pump(
      tester,
      const YourStayScreen(reservationId: 'res-1'),
      overrides: [
        myReservationsProvider.overrideWith(
          (ref) async => [
            _stay(directPayment: {'amountGhs': '900.00'}),
          ],
        ),
      ],
    );
    expect(
      find.text('Paid GH₵\u00A0900.00 to Labadi Beach Hotel directly'),
      findsOneWidget,
    );
    expect(find.byType(PayShopButton), findsNothing);
  });

  testWidgets('seats kept for a passenger are paid from the trip', (
    tester,
  ) async {
    await _pump(
      tester,
      const MyTransitTripsScreen(),
      overrides: [
        myTransitBookingsProvider.overrideWith((ref) async => [_trip()]),
      ],
    );
    await _opens(tester, 'my-trip-pay-b-1', '/pay-outside/seat/b-1');
  });

  testWidgets('right after reserving seats the operator can be paid', (
    tester,
  ) async {
    await _pump(
      tester,
      Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () => BookingSuccessSheet.show(
              context,
              bookingRef: 'TRN-1',
              seatCount: 1,
              totalFare: 0,
              route: 'Accra → Kumasi',
              departureTime: DateTime(2026, 12, 26, 6),
              pending: true,
              payOperator: true,
              fareGhs: '120.00',
              payBookingId: 'b-1',
            ),
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 2));
    expect(find.text('View My Trips'), findsNothing);
    await tester.tap(find.widgetWithText(ElevatedButton, 'Pay the operator'));
    await tester.pumpAndSettle();
    expect(find.text('/pay-outside/seat/b-1'), findsOneWidget);
  });
}
