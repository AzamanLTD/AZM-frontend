// What a till leaves in Bills: the basket that is being rung up now, the
// receipts by month, looking for one, and the door to the code, which is
// there only while a till would take it.

import 'package:azaman/launch/launch_edition.dart';
import 'package:azaman/models/business_models.dart';
import 'package:azaman/models/marketplace_booking_models.dart';
import 'package:azaman/providers/business_provider.dart';
import 'package:azaman/providers/marketplace_booking_provider.dart';
import 'package:azaman/providers/marketplace_extensions_provider.dart';
import 'package:azaman/screens/activity/activity_widgets.dart';
import 'package:azaman/screens/marketplace/orders_bookings_hub_screen.dart';
import 'package:azaman/services/business_service.dart';
import 'package:azaman/services/socket_service.dart';
import 'package:azaman/storefront/providers/storefront_provider.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/business_page_harness.dart';
import '../support/money_access_test_support.dart';
import '../support/till_phone_server.dart';

final _now = DateTime(2026, 12, 25, 19);

class _Invoices extends MyInvoicesNotifier {
  _Invoices(List<BusinessInvoice> list) : super(BusinessService()) {
    state = MyInvoicesState(invoices: list);
  }
  @override
  Future<void> load({String? status}) async {}
}

BusinessInvoice _bill(String id, String status, String shop, String at) =>
    BusinessInvoice.fromJson({
      'id': id,
      'businessProfileId': 'bp-9',
      'invoiceRef': 'AZM-20261201-00$id',
      'customerId': 10,
      'status': status,
      'currency': 'GHS',
      'billTotalGhs': '40.00',
      'createdAt': at,
      'businessProfile': {'businessName': shop},
    });

Json _row(
  String id,
  String shop,
  String at, {
  String status = 'PAID',
  bool testing = false,
}) => {
  'orderId': id,
  'number': 'AZM-20261224-0000$id',
  'status': status,
  'at': at,
  'total': '12.50',
  'shop': {'id': shop, 'name': shop, if (testing) 'isTesting': true},
};

Future<TillSocket> _show(
  WidgetTester tester,
  TillPhoneServer server,
  Widget page, {
  List<BusinessInvoice> bills = const [],
  bool launch = false,
  double text = 1,
}) async {
  final socket = TillSocket();
  addTearDown(socket.close);
  await showPage(
    tester,
    server,
    page,
    text: text,
    more: [
      launchEditionServerProvider.overrideWith((ref) => launch),
      unlockedMoneyAccess(),
      socketServiceProvider.overrideWithValue(socket),
      myStoreOrdersProvider.overrideWith((ref) async => const []),
      myTransitBookingsProvider.overrideWith(
        (ref) async => const <TransitBookingSummary>[],
      ),
      myReservationsProvider.overrideWith(
        (ref) async => const <ReservationSummary>[],
      ),
      myInvoicesProvider.overrideWith((ref) => _Invoices(bills)),
      myDineInTabsProvider.overrideWith((ref) async => const []),
    ],
  );
  await settle(tester);
  return socket;
}

List<String> _tabs(WidgetTester tester) =>
    tester.widget<ActivityChips>(find.byType(ActivityChips)).labels;

double _top(WidgetTester tester, Finder what) => tester.getTopLeft(what).dy;

void main() {
  testWidgets('now, to pay, then what is over by month, newest first', (
    tester,
  ) async {
    final server = TillPhoneServer()
      ..openNow = true
      ..lines = [('Rice', 2, '40.00')]
      ..total = '40.00'
      ..receipts = [
        _row('r1', 'Osu Mart', '2026-12-24T10:00:00.000'),
        _row(
          'r2',
          'Adom Cold Store',
          '2026-11-09T10:00:00.000',
          status: 'TAKEN_BACK',
        ),
      ];
    await _show(
      tester,
      server,
      Scaffold(body: MyBillsView(now: _now)),
      bills: [
        _bill('1', 'SENT', 'Kofi Plumbing', '2026-12-02T10:00:00.000'),
        _bill('2', 'PAID', 'Mansa Prints', '2026-12-20T10:00:00.000'),
      ],
    );
    expect(find.text('2 items so far'), findsOne);
    expect(find.text('Taken back'), findsOne);
    final order = [
      find.text('Happening now'),
      byKey('till-now-k1'),
      find.text('To pay'),
      byKey('bill-1'),
      find.text('December'),
      byKey('till-receipt-r1'),
      byKey('bill-2'),
      find.text('November'),
      byKey('till-receipt-r2'),
    ].map((f) => _top(tester, f)).toList();
    expect(order, [...order]..sort());
  });

  testWidgets('a basket that ends leaves "Happening now"', (tester) async {
    final server = TillPhoneServer()..openNow = true;
    final socket = await _show(
      tester,
      server,
      Scaffold(body: MyBillsView(now: _now)),
    );
    expect(byKey('till-now-k1'), findsOne);
    server
      ..openNow = false
      ..status = 'DONE'
      ..receipts = [_row('s1', "Ama's Shop", '2026-12-25T18:42:00.000')];
    socket.basket(server.basket(revision: 3));
    await settle(tester);
    expect(byKey('till-now-k1'), findsNothing);
    expect(byKey('till-receipt-s1'), findsOne);
  });

  testWidgets('a test sale is a test, not paid', (tester) async {
    final server = TillPhoneServer()
      ..receipts = [
        _row('r1', 'Osu Mart', '2026-12-24T10:00:00.000', testing: true),
      ];
    await _show(tester, server, Scaffold(body: MyBillsView(now: _now)));
    expect(find.text('Test'), findsOne);
    expect(find.text('Paid'), findsNothing);
  });

  testWidgets('looking for a shop asks the server and hides the rest', (
    tester,
  ) async {
    final server = TillPhoneServer()
      ..receipts = [
        for (var i = 1; i < 10; i++)
          _row('r$i', 'Shop $i', '2026-12-1${i}T10:00:00.000'),
      ];
    await _show(
      tester,
      server,
      Scaffold(body: MyBillsView(now: _now)),
      bills: [_bill('1', 'SENT', 'Kofi Plumbing', '2026-12-02T10:00:00.000')],
    );
    server.receipts = [_row('r3', 'Shop 3', '2026-12-13T10:00:00.000')];
    await typeIn(tester, 'bills-search', 'shop 3');
    await settle(tester);
    expect(server.asked, 'shop 3');
    expect(byKey('bill-1'), findsNothing);
    expect(byKey('till-receipt-r3'), findsOne);
    expect(byKey('till-receipt-r1'), findsNothing);

    server.receipts = const [];
    await typeIn(tester, 'bills-search', 'nobody');
    await settle(tester);
    expect(byKey('bills-nothing-found'), findsOne);
  });

  testWidgets('receipts that cannot be read are not called none', (
    tester,
  ) async {
    final server = TillPhoneServer()..away = true;
    await _show(tester, server, Scaffold(body: MyBillsView(now: _now)));
    expect(byKey('receipts-fault'), findsOne);
    expect(find.text('No bills yet.'), findsNothing);
  });

  testWidgets('the code is offered only while a till would take it', (
    tester,
  ) async {
    final server = TillPhoneServer()..codes = false;
    await _show(tester, server, Scaffold(body: MyBillsView(now: _now)));
    expect(byKey('show-my-code'), findsNothing);
    final open = TillPhoneServer();
    await tester.pumpWidget(const SizedBox.shrink());
    await _show(tester, open, Scaffold(body: MyBillsView(now: _now)));
    expect(byKey('show-my-code'), findsOne);
  });

  group('while bills wait for a later phase', () {
    testWidgets('there is no tab when a till has left nothing', (tester) async {
      await _show(
        tester,
        TillPhoneServer()..codes = false,
        OrdersBookingsHubScreen(now: _now),
        launch: true,
      );
      expect(_tabs(tester), ['Orders', 'Trips', 'Reservations']);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a receipt brings the tab, with receipts only', (tester) async {
      await _show(
        tester,
        TillPhoneServer()
          ..codes = false
          ..receipts = [_row('r1', 'Osu Mart', '2026-12-24T10:00:00.000')],
        OrdersBookingsHubScreen(now: _now),
        bills: [_bill('1', 'SENT', 'Kofi Plumbing', '2026-12-02T10:00:00.000')],
        launch: true,
      );
      expect(_tabs(tester), ['Orders', 'Trips', 'Reservations', 'Receipts']);
      await tester.drag(find.byType(ActivityChips), const Offset(-600, 0));
      await settle(tester);
      await tester.tap(find.text('Receipts'));
      await settle(tester);
      expect(byKey('till-receipt-r1'), findsOne);
      expect(byKey('bill-1'), findsNothing);
    });

    testWidgets('an open basket is the first thing under "Needs you"', (
      tester,
    ) async {
      await _show(
        tester,
        TillPhoneServer()..openNow = true,
        OrdersBookingsHubScreen(now: _now),
        launch: true,
      );
      expect(find.textContaining("Ama's Shop"), findsWidgets);
    });
  });

  testWidgets('everything fits at twice the text size', (tester) async {
    await _show(
      tester,
      TillPhoneServer()
        ..openNow = true
        ..receipts = [_row('r1', 'Osu Mart', '2026-12-24T10:00:00.000')],
      Scaffold(body: MyBillsView(now: _now)),
      text: 2,
    );
    expect(tester.takeException(), isNull);
  });
}
