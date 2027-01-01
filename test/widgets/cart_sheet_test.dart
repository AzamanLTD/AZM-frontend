// The cart of the bottom bar: one sheet for Shop, Eat, Stay, Ride and Fuel.
//
//   * What is still on its way comes first and soonest first; what is over is
//     kept apart, latest first.
//   * A thing that waits for the person is asked once, not twice.
//   * An amount nobody knows is "—"; a table has none at all.
//   * One list that could not be read says so and leaves the others.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:azaman/launch/launch_edition.dart';
import 'package:azaman/marketplace/cart_records.dart';
import 'package:azaman/models/business_models.dart';
import 'package:azaman/models/marketplace_booking_models.dart';
import 'package:azaman/models/marketplace_extensions_models.dart';
import 'package:azaman/providers/business_provider.dart';
import 'package:azaman/providers/cart_provider.dart';
import 'package:azaman/providers/marketplace_booking_provider.dart';
import 'package:azaman/providers/marketplace_extensions_provider.dart';
import 'package:azaman/providers/saved_carts_provider.dart';
import 'package:azaman/router/route_registry.dart';
import 'package:azaman/services/business_service.dart';
import 'package:azaman/storefront/providers/storefront_provider.dart';
import 'package:azaman/utils/edition_money.dart';
import 'package:azaman/widgets/az_floating_panel.dart';
import 'package:azaman/widgets/marketplace/cart_sheet.dart';

import '../support/money_access_test_support.dart';

final _now = DateTime(2026, 12, 5, 9);

Map<String, dynamic> _order(
  String id, {
  String status = 'PAID',
  String? stage,
  String? fulfilment,
  int daysAgo = 0,
}) => {
  'id': id,
  'orderRef': 'AZM-$id',
  'status': status,
  'createdAt': _now.subtract(Duration(days: daysAgo)).toIso8601String(),
  'shopStage': ?stage,
  'fulfilment': ?fulfilment,
  'product': {'name': 'Sourdough'},
  'businessProfile': {'id': 'bp-1', 'businessName': 'Kofi Bakery'},
};

TransitBookingSummary _trip(String id, DateTime at, [String s = 'CONFIRMED']) =>
    TransitBookingSummary.fromJson({
      'id': id,
      'bookingRef': 'AZM-$id',
      'status': s,
      'pickupAddress': 'Circle',
      'dropoffAddress': 'Kumasi',
      'scheduledAt': at.toIso8601String(),
      'businessProfile': {'businessName': 'VIP Jeoun'},
      'metadata': const <String, dynamic>{},
    });

ReservationSummary _table(String id, DateTime at) =>
    ReservationSummary.fromJson({
      'id': id,
      'reservationRef': 'AZM-$id',
      'status': 'CONFIRMED',
      'startDatetime': at.toIso8601String(),
      'endDatetime': at.add(const Duration(hours: 2)).toIso8601String(),
      'partySize': 4,
      'amountUsdc': 0,
      'businessProfile': {
        'businessName': 'Chef Abby',
        'category': 'RESTAURANT',
        'bizId': 'BIZ-2',
      },
      'metadata': const <String, dynamic>{},
    });

DineInTab _tab(String id, String status) => DineInTab.fromJson({
  'id': id,
  'status': status,
  'openedAt': _now.subtract(const Duration(hours: 1)).toIso8601String(),
  'currency': 'GHS',
  'subtotalGhs': '86.50',
  'taxTotalGhs': '0',
  'tipGhs': '0',
  'grandTotalGhs': '86.50',
  'businessProfile': {'businessName': 'Buka'},
  'table': {'id': 't7', 'label': '7'},
  'items': const <dynamic>[],
});

class _Bills extends MyInvoicesNotifier {
  _Bills(MyInvoicesState s) : super(BusinessService()) {
    state = s;
  }
  int asked = 0;
  @override
  Future<void> load({String? status}) async => asked++;
}

class _Sheet {
  final cart = CartNotifier();
  final saved = SavedBasketsNotifier();
  int ordersRead = 0;
  bool ordersFail = false;
  late GoRouter router;

  Future<void> pump(
    WidgetTester tester, {
    List<Map<String, dynamic>> orders = const [],
    List<TransitBookingSummary> trips = const [],
    List<ReservationSummary> tables = const [],
    List<DineInTab> tabs = const [],
    MyInvoicesState bills = const MyInvoicesState(),
    bool floating = false,
  }) async {
    tester.view.physicalSize = Size(390, floating ? 844 : 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    Widget page(String name) => Scaffold(body: Text('page $name'));
    router = GoRouter(
      routes: [
        GoRoute(
          path: '/',
          builder: (context, _) => Scaffold(
            body: floating
                ? TextButton(
                    onPressed: () => showCartSheet(context),
                    child: const Text('Open cart'),
                  )
                : CartSheet(now: _now, onOpen: (go) => go(context)),
          ),
        ),
        GoRoute(path: AzRoutes.cart, builder: (_, _) => page('cart')),
        GoRoute(
          path: AzRoutes.ordersBookings,
          builder: (_, s) => page('hub ${s.uri.queryParameters['tab'] ?? ''}'),
        ),
        GoRoute(
          path: '/business-market/dine-in/:id',
          builder: (_, s) => page('tab ${s.pathParameters['id']}'),
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          launchEditionServerProvider.overrideWith((ref) => false),
          unlockedMoneyAccess(),
          cartProvider.overrideWith((ref) => cart),
          savedBasketsProvider.overrideWith((ref) => saved),
          myStoreOrdersProvider.overrideWith((ref) async {
            ordersRead++;
            if (ordersFail) throw Exception('private server detail');
            return orders;
          }),
          myTransitBookingsProvider.overrideWith((ref) async => trips),
          myReservationsProvider.overrideWith((ref) async => tables),
          myDineInTabsProvider.overrideWith((ref) async => tabs),
          myInvoicesProvider.overrideWith((ref) => _Bills(bills)),
        ],
        child: MaterialApp.router(routerConfig: router),
      ),
    );
    await tester.pumpAndSettle();
  }
}

Finder _key(String k) => find.byKey(ValueKey(k));

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('one list from five places', () {
    late EditionMoney money;
    setUp(() {
      final box = ProviderContainer(
        overrides: [launchEditionServerProvider.overrideWith((ref) => false)],
      );
      addTearDown(box.dispose);
      money = box.read(editionMoneyProvider);
    });

    test('soonest first, then what is over, latest first', () {
      final list = cartRecords(
        orders: [
          _order('old', status: 'COMPLETED', daysAgo: 9),
          _order('new', status: 'COMPLETED', daysAgo: 1),
        ],
        trips: [
          _trip('far', _now.add(const Duration(days: 6))),
          _trip('gone', _now.subtract(const Duration(days: 5))),
        ],
        reservations: [_table('soon', _now.add(const Duration(hours: 5)))],
        money: money,
        now: _now,
      );
      expect(list.map((r) => r.id), ['soon', 'far', 'new', 'gone', 'old']);
      expect(list.map((r) => r.over), [false, false, true, true, true]);
    });

    test('an unknown amount is a dash and a table has none', () {
      final list = cartRecords(
        orders: [_order('o')],
        reservations: [_table('t', _now)],
        money: money,
        now: _now,
      );
      expect(list.firstWhere((r) => r.id == 'o').amount, '—');
      expect(list.firstWhere((r) => r.id == 't').amount, isNull);
      expect(list.firstWhere((r) => r.id == 't').what, 'Table for 4');
    });

    test('a draft bill is nobody\'s yet', () {
      BusinessInvoice bill(String id, String status) =>
          BusinessInvoice.fromJson({
            'id': id,
            'businessProfileId': 'bp-9',
            'invoiceRef': 'AZM-$id',
            'customerId': 10,
            'status': status,
            'billTotalUsdc': 23.4,
            'createdAt': _now.toIso8601String(),
          });
      final list = cartRecords(
        invoices: [bill('draft', 'DRAFT'), bill('sent', 'SENT')],
        money: money,
        now: _now,
      );
      expect(list.map((r) => r.id), ['sent']);
      expect(list.single.state, 'To pay');
    });

    test('an order that can be followed opens itself, not the list', () {
      final list = cartRecords(
        orders: [
          _order('go', stage: 'PACKING', fulfilment: 'DELIVERY'),
          _order('plain'),
        ],
        money: money,
        now: _now,
      );
      final go = list.firstWhere((r) => r.id == 'go');
      expect((go.orderId, go.route), ('go', null));
      expect(list.firstWhere((r) => r.id == 'plain').orderId, isNull);
      expect(list.firstWhere((r) => r.id == 'plain').route, isNotNull);
    });
  });

  testWidgets('nothing at all says so, once everything was read', (
    tester,
  ) async {
    await _Sheet().pump(tester);
    expect(_key('cart-nothing'), findsOneWidget);
    expect(_key('cart-unread'), findsNothing);
    expect(find.text('Baskets'), findsNothing);
  });

  testWidgets('expanding the floating cart keeps its lower corners anchored', (
    tester,
  ) async {
    await _Sheet().pump(tester, floating: true);
    await tester.tap(find.text('Open cart'));
    await tester.pumpAndSettle();
    final surface = find
        .descendant(
          of: find.byType(AzFloatingPanel),
          matching: find.byWidgetPredicate(
            (w) => w is Material && w.shape is ContinuousRectangleBorder,
          ),
        )
        .first;
    final before = tester.getRect(surface);
    expect(before.left, 12);
    expect(before.bottom, 832);
    await tester.dragFrom(
      before.topCenter + const Offset(0, 22),
      const Offset(0, -260),
    );
    await tester.pumpAndSettle();
    final after = tester.getRect(surface);
    expect(after.top, lessThan(before.top - 100));
    expect(after.bottom, closeTo(before.bottom, 0.5));
    expect(after.width, before.width);
    expect(tester.takeException(), isNull);
  });

  testWidgets('closed purchases leave the cart and keep a route to history', (
    tester,
  ) async {
    await _Sheet().pump(
      tester,
      orders: [
        _order('done', status: 'COMPLETED'),
        _order('served', status: 'FULFILLED'),
        _order('collected', stage: 'HANDED_OVER'),
      ],
    );
    expect(_key('cart-nothing'), findsOneWidget);
    expect(find.textContaining('Sourdough'), findsNothing);
    expect(find.text('Kofi Bakery'), findsNothing);
    expect(find.text('On the way'), findsNothing);
    await tester.tap(_key('cart-see-all'));
    await tester.pumpAndSettle();
    expect(find.text('page hub '), findsOneWidget);
  });

  testWidgets('an active delivery shows tracking instead of the ordered item', (
    tester,
  ) async {
    await _Sheet().pump(
      tester,
      orders: [_order('active', stage: 'PACKING', fulfilment: 'DELIVERY')],
    );
    expect(_key('cart-record-active'), findsOneWidget);
    expect(find.textContaining('AZM-active'), findsOneWidget);
    expect(find.textContaining('Sourdough'), findsNothing);
    expect(_key('cart-live'), findsNothing);
  });

  testWidgets('the basket being filled, those kept, and what is bought', (
    tester,
  ) async {
    final sheet = _Sheet();
    sheet.cart.addItem(
      businessProfileId: 'kept',
      businessName: 'Ama Shoes',
      productId: 'p1',
      name: 'Loafers',
      unitPriceGhs: '120.00',
      quantity: 1,
    );
    sheet.saved.save(sheet.cart.state);
    sheet.cart.clearCart();
    sheet.cart.addItem(
      businessProfileId: 'now',
      businessName: 'Koko House',
      productId: 'p2',
      name: 'Koko',
      unitPriceGhs: '12.00',
      quantity: 2,
    );
    await sheet.pump(
      tester,
      trips: [_trip('trip', _now.add(const Duration(days: 4)))],
      orders: [_order('done', status: 'COMPLETED', daysAgo: 3)],
    );
    expect(
      find.descendant(of: _key('cart-live'), matching: find.text('2 items')),
      findsOneWidget,
    );
    expect(find.text('1 item · kept for later'), findsOneWidget);
    expect(find.text('Circle → Kumasi'), findsOneWidget);
    expect(find.text('On the way'), findsOneWidget);
    expect(find.text('Earlier'), findsOneWidget);
    expect(_key('cart-nothing'), findsNothing);

    // A kept basket comes back, and the one being filled is kept instead.
    await tester.tap(_key('cart-kept-kept'));
    await tester.pumpAndSettle();
    expect(find.text('page cart'), findsOneWidget);
    expect(sheet.cart.state.businessProfileId, 'kept');
    expect(sheet.saved.state.single.businessProfileId, 'now');
  });

  testWidgets('what waits for the person is asked once', (tester) async {
    await _Sheet().pump(tester, tabs: [_tab('b1', 'FINALIZED')]);
    expect(find.text('Needs you'), findsOneWidget);
    expect(_key('cart-record-b1'), findsNothing);
    expect(find.text('On the way'), findsNothing);
  });

  testWidgets('one list that could not be read leaves the others', (
    tester,
  ) async {
    final sheet = _Sheet()..ordersFail = true;
    await sheet.pump(
      tester,
      trips: [_trip('trip', _now.add(const Duration(days: 4)))],
    );
    expect(find.text('Circle → Kumasi'), findsOneWidget);
    expect(_key('cart-unread'), findsOneWidget);
    expect(find.textContaining('private server detail'), findsNothing);
    expect(_key('cart-nothing'), findsNothing);

    sheet.ordersFail = false;
    final before = sheet.ordersRead;
    await tester.tap(find.text('Try again'));
    await tester.pumpAndSettle();
    expect(sheet.ordersRead, before + 1);
    expect(_key('cart-unread'), findsNothing);
  });

  testWidgets('bills that could not be read are not "nothing"', (tester) async {
    await _Sheet().pump(
      tester,
      bills: const MyInvoicesState(error: 'No connection'),
    );
    expect(_key('cart-unread'), findsOneWidget);
    expect(_key('cart-nothing'), findsNothing);
  });

  testWidgets('See all and a trip open their pages', (tester) async {
    final sheet = _Sheet();
    await sheet.pump(
      tester,
      trips: [_trip('trip', _now.add(const Duration(days: 4)))],
    );
    await tester.tap(_key('cart-record-trip'));
    await tester.pumpAndSettle();
    expect(find.text('page hub trips'), findsOneWidget);
    sheet.router.pop();
    await tester.pumpAndSettle();
    await tester.tap(_key('cart-see-all'));
    await tester.pumpAndSettle();
    expect(find.text('page hub '), findsOneWidget);
  });
}
