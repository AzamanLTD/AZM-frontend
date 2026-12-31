// Orders & bookings: one place for store orders, trips, reservations and
// bills, with "Needs you" first.
//   1. hubTasks picks what is waiting on the customer, most urgent first,
//      and nothing that is not (paid orders, far-off trips, past stays).
//   2. Reservations parse, count nights, and offer the check-in QR from a
//      day before arrival until the end.
//   3. The hub: Needs you opens the thing itself (a route) or its tab;
//      Reservations shows the QR only when it applies; Bills lists unpaid
//      first. Captured light and dark (test/goldens/hub/).
import 'dart:io';

import 'package:azaman/business_ride/parcel_data.dart';
import 'package:azaman/business_ride/parcel_request.dart';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:azaman/launch/launch_edition.dart';
import 'package:azaman/models/business_models.dart';
import 'package:azaman/models/marketplace_booking_models.dart';
import 'package:azaman/models/marketplace_extensions_models.dart';
import 'package:azaman/providers/business_provider.dart';
import 'package:azaman/providers/marketplace_booking_provider.dart';
import 'package:azaman/providers/marketplace_extensions_provider.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/screens/marketplace/orders_bookings_hub_screen.dart';
import 'package:azaman/marketplace/shop/shop_fulfilment.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/services/business_service.dart';
import 'package:azaman/widgets/two_tone/az_two_tone_frame.dart';
import 'package:azaman/widgets/two_tone/tone_tide.dart';
import 'package:azaman/services/marketplace_booking_service.dart';
import 'package:azaman/services/money_unlock_flow.dart';
import 'package:azaman/services/phone_lock.dart';
import 'package:azaman/widgets/money/native_amount_display.dart';
import 'package:azaman/storefront/providers/storefront_provider.dart';
import 'package:azaman/storefront/services/storefront_service.dart';

import 'support/money_access_test_support.dart';
import 'support/unlock_test_support.dart';

final _now = DateTime(2026, 12, 5, 9, 0);

Map<String, dynamic> _order({
  String id = 'o1',
  String status = 'AWAITING_PAYMENT',
  String escrowStatus = 'DRAFT',
  String store = 'Kofi Bakery',
}) => {
  'id': id,
  'orderRef': 'ORD-$id',
  'status': status,
  'amountUsdc': '12.5',
  'title': 'Sourdough x2',
  // The card dates against the real clock.
  'createdAt': DateTime.now()
      .subtract(const Duration(hours: 2))
      .toIso8601String(),
  'deliveredAt': status == 'DELIVERED' ? _now.toIso8601String() : null,
  'items': [
    {'id': 'i1'},
  ],
  'businessProfile': {'id': 'bp-1', 'businessName': store},
  'escrow': {
    'id': 'esc-$id',
    'status': escrowStatus,
    'amountUsdc': '12.5',
    'feeUsdc': '0.125',
    'payerSatisfied': false,
    // Relative to the real clock: StoreOrderPayment checks the real now.
    'expiresAt': DateTime.now()
        .add(const Duration(hours: 20))
        .toIso8601String(),
  },
};

TransitBookingSummary _trip({
  String id = 't1',
  String status = 'CONFIRMED',
  DateTime? at,
  Map<String, dynamic>? boarding,
  String? payment,
}) => TransitBookingSummary.fromJson({
  'id': id,
  'bookingRef': 'TRN-$id',
  'status': status,
  'pickupAddress': 'Circle',
  'dropoffAddress': 'Kumasi',
  'scheduledAt': (at ?? _now.add(const Duration(hours: 3))).toIso8601String(),
  'amountUsdc': 9,
  'payment': payment,
  'businessProfile': {'businessName': 'VIP Jeoun'},
  'metadata': {'boarding': ?boarding},
});

ReservationSummary _stay({
  String id = 'r1',
  String status = 'CONFIRMED',
  DateTime? start,
  int nights = 2,
  String category = 'HOSPITALITY',
  Map<String, dynamic>? escrow,
  Map<String, dynamic>? checkIn,
  Map<String, dynamic>? stayTerms,
  String? amountGhs,
  Map<String, dynamic>? room,
}) {
  final s = start ?? DateTime(2026, 12, 5, 14);
  return ReservationSummary.fromJson({
    'id': id,
    'reservationRef': 'RES-$id',
    'status': status,
    'startDatetime': s.toIso8601String(),
    'endDatetime':
        (nights == 0
                ? s.add(const Duration(hours: 2))
                : DateTime(s.year, s.month, s.day + nights, 11))
            .toIso8601String(),
    'partySize': 2,
    'amountUsdc': amountGhs == null ? 180 : 0,
    if (amountGhs != null) 'currency': 'GHS',
    'amountGhs': ?amountGhs,
    'room': ?room,
    'businessProfile': {
      'businessName': 'Labadi Beach Hotel',
      'category': category,
      'bizId': 'BIZ-1',
    },
    'escrow': ?escrow,
    'metadata': {'checkIn': ?checkIn, 'stayTerms': ?stayTerms},
  });
}

BusinessInvoice _bill({
  String id = 'b1',
  String status = 'SENT',
  String biz = 'Buka',
}) => BusinessInvoice.fromJson({
  'id': id,
  'businessProfileId': 'bp-9',
  'invoiceRef': 'INV-$id',
  'customerId': 10,
  'status': status,
  'billTotalUsdc': 23.4,
  'createdAt': _now.toIso8601String(),
  'businessProfile': {'businessName': biz},
});

class _Invoices extends MyInvoicesNotifier {
  _Invoices(List<BusinessInvoice> list) : super(BusinessService()) {
    state = MyInvoicesState(invoices: list);
  }
  @override
  Future<void> load({String? status}) async {}
}

class _Bookings extends MarketplaceBookingService {
  final cancelled = <String>[];
  final confirmed = <String>[];
  final reported = <String>[];
  @override
  Future<void> cancelReservation(String reservationId) async {
    cancelled.add(reservationId);
  }

  @override
  Future<void> confirmStayIdCheckIn(String reservationId) async {
    confirmed.add(reservationId);
  }

  @override
  Future<bool> reportStayIdCheckIn(
    String reservationId, {
    String? reason,
  }) async {
    reported.add('$reservationId:${reason ?? ''}');
    return false;
  }
}

class _Storefront extends StorefrontService {
  _Storefront(this.orders);
  bool failOnce = false;
  final List<Map<String, dynamic>> orders;
  @override
  Future<Map<String, dynamic>> getMyOrders({
    String? status,
    int limit = 20,
    String? cursor,
  }) async {
    if (failOnce) {
      failOnce = false;
      throw Exception('private server detail');
    }
    return {'orders': orders, 'nextCursor': null};
  }
}

// A table tab as GET /dine-in/my-tabs returns it (a cedi tab).
DineInTab _tab({
  String id = 'tab1',
  String status = 'FINALIZED',
  String total = '86.50',
  String? reservationId,
}) => DineInTab.fromJson({
  'id': id,
  'reservationId': reservationId,
  'status': status,
  'openedAt': DateTime(2026, 12, 5, 8, 15).toIso8601String(),
  'currency': 'GHS',
  'subtotalGhs': total,
  'taxTotalGhs': '0',
  'tipGhs': '0',
  'grandTotalGhs': total,
  'businessProfile': {'businessName': 'Chef Abby'},
  'table': {'id': 't7', 'label': '7'},
  'items': [
    {
      'id': 'i1',
      'name': 'Jollof',
      'quantity': 1,
      'unitPriceGhs': total,
      'lineTotalGhs': total,
      'addedAt': DateTime(2026, 12, 5, 8, 20).toIso8601String(),
    },
  ],
});

bool _fontsLoaded = false;
Future<void> _loadFonts() async {
  if (_fontsLoaded) return;
  for (final (family, path) in [
    ('Inter', 'assets/fonts/Inter-Variable.ttf'),
    ('MaterialIcons', 'test/goldens/fonts/MaterialIcons-Regular.otf'),
    (
      'packages/hugeicons_pro/HugeIconsStroke',
      'test/goldens/fonts/hugeicons-stroke.ttf',
    ),
    (
      'packages/hugeicons_pro/HugeIconsSolid',
      'test/goldens/fonts/hugeicons-solid.ttf',
    ),
  ]) {
    final bytes = await File(path).readAsBytes();
    await (FontLoader(family)..addFont(
          Future<ByteData>.value(
            ByteData.view(Uint8List.fromList(bytes).buffer),
          ),
        ))
        .load();
  }
  _fontsLoaded = true;
}

Future<GoRouter> _pumpHub(
  WidgetTester tester, {
  List<Map<String, dynamic>> orders = const [],
  List<TransitBookingSummary> trips = const [],
  List<ReservationSummary> stays = const [],
  List<BusinessInvoice> bills = const [],
  List<DineInTab> tabs = const [],
  HubTab tab = HubTab.orders,
  bool travelOnly = false,
  bool tablesOnly = false,
  List<ParcelRequest> requests = const [],
  bool dark = true,
  _Bookings? bookings,
  _Storefront? storefront,
  FakePhone? phone,
  Size size = const Size(390, 844),
}) async {
  await tester.binding.setSurfaceSize(size);
  addTearDown(() => tester.binding.setSurfaceSize(null));
  final router = GoRouter(
    routes: [
      GoRoute(
        path: '/',
        builder: (_, _) => tablesOnly
            ? OrdersBookingsHubScreen.tables(now: _now)
            : travelOnly
            ? OrdersBookingsHubScreen.travel(initialTab: tab, now: _now)
            : OrdersBookingsHubScreen(initialTab: tab, now: _now),
      ),
      GoRoute(
        path: '/bookings',
        builder: (_, s) =>
            Scaffold(body: Text('Guarded ${s.uri.queryParameters['tab']}')),
      ),
      GoRoute(
        path: '/stays/:id',
        builder: (_, s) =>
            Scaffold(body: Text('stay ${s.pathParameters['id']}')),
      ),
      GoRoute(
        path: '/marketplace/booking/checkin-qr/:id',
        builder: (_, s) =>
            Scaffold(body: Text('check-in ${s.pathParameters['id']}')),
      ),
      GoRoute(
        path: '/marketplace/transit/boarding/:id',
        builder: (_, s) =>
            Scaffold(body: Text('boarding ${s.pathParameters['id']}')),
      ),
      GoRoute(
        path: '/business-market/dine-in/:id',
        builder: (_, s) =>
            Scaffold(body: Text('tab ${s.pathParameters['id']}')),
      ),
      GoRoute(
        path: '/business-market/invoices/:id',
        builder: (_, s) =>
            Scaffold(body: Text('invoice ${s.pathParameters['id']}')),
      ),
    ],
  );
  SharedPreferences.setMockInitialValues({'azaman_theme': dark ? 1 : 0});
  final tp = ThemeProvider();
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        // The full edition: the Bills tab exists (the launch edition hides it).
        launchEditionServerProvider.overrideWith((ref) => false),
        themeProvider.overrideWith((ref) => tp),
        unlockedMoneyAccess(),
        if (phone != null) phoneLockProvider.overrideWithValue(phone),
        appUnlockGatewayProvider.overrideWithValue(FakeUnlockServer()),
        storefrontServiceProvider.overrideWithValue(
          storefront ?? _Storefront(orders),
        ),
        myShopOrderProvider.overrideWith(
          (ref, id) async => ShopOrderView.fromJson({
            'id': id,
            'orderRef': 'ORD-live',
            'status': 'PAID',
            'payment': 'PAID',
            'pickupQr': 'azaman-pickup:v1:again:246810',
            'pickupCode': '246810',
          }),
        ),
        myStoreOrdersProvider.overrideWith((ref) async {
          if (travelOnly || tablesOnly) fail('Travel loaded orders');
          return orders;
        }),
        myParcelsProvider.overrideWith((ref) async {
          if (travelOnly || tablesOnly) fail('Travel loaded waybills');
          return const WaybillPage([], null);
        }),
        myParcelRequestsProvider.overrideWith((ref) async {
          if (travelOnly || tablesOnly) fail('Travel loaded parcel requests');
          return ParcelRequestPage(requests, null);
        }),
        myTransitBookingsProvider.overrideWith((ref) async {
          if (tablesOnly) fail('Tables loaded passenger trips');
          return trips;
        }),
        myReservationsProvider.overrideWith((ref) async => stays),
        myInvoicesProvider.overrideWith((ref) {
          if (travelOnly || tablesOnly) fail('Travel loaded invoices');
          return _Invoices(bills);
        }),
        myDineInTabsProvider.overrideWith((ref) async => tabs),
        if (bookings != null)
          marketplaceBookingServiceProvider.overrideWithValue(bookings),
      ],
      child: MaterialApp.router(
        debugShowCheckedModeBanner: false,
        theme: ThemeProvider.getThemeData(
          dark ? AzamanTheme.dark : AzamanTheme.light,
        ),
        routerConfig: router,
      ),
    ),
  );
  for (var i = 0; i < 6; i++) {
    await tester.pump(const Duration(milliseconds: 60));
  }
  return router;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const secureStorage = MethodChannel(
    'plugins.it_nomads.com/flutter_secure_storage',
  );
  setUp(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(secureStorage, (call) async => null);
    SharedPreferences.setMockInitialValues({});
    ApiClient.operationAccountOverride = () async => 'acct-test';
  });
  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(secureStorage, null);
    ApiClient.operationAccountOverride = null;
  });

  testWidgets(
    'quick access keeps other bookings and money out of the travel tabs',
    (tester) async {
      await _pumpHub(
        tester,
        travelOnly: true,
        tab: HubTab.reservations,
        trips: [_trip()],
        stays: [
          _stay(),
          _stay(id: 'table', category: 'FOOD', nights: 0),
          _stay(
            id: 'late',
            category: 'FOOD',
            nights: 0,
            start: DateTime(2026, 12, 5, 23),
          ),
        ],
      );
      expect(find.byKey(const ValueKey('reservation-r1')), findsOneWidget);
      expect(find.byKey(const ValueKey('reservation-table')), findsNothing);
      final seam = find.byWidgetPredicate((w) => w is ToneTide && w.anchor);
      expect(tester.getSize(seam).height, AzTwoToneFrame.blendHeight);
      expect(
        tester.getTopLeft(seam).dy,
        greaterThan(tester.getBottomLeft(find.text('Trips')).dy),
      );
      expect(
        tester.getBottomLeft(seam).dy,
        lessThanOrEqualTo(
          tester.getTopLeft(find.byKey(const ValueKey('reservation-r1'))).dy,
        ),
      );
      expect(find.byKey(const ValueKey('reservation-late')), findsNothing);
      expect(find.text('Orders'), findsNothing);
      expect(find.text('Bills'), findsNothing);
      expect(find.byType(NeedsYouStrip), findsNothing);
      await tester.tap(find.text('Trips'));
      await tester.pumpAndSettle();
      expect(find.textContaining('VIP Jeoun'), findsWidgets);
      await tester.tap(find.text('Tables'));
      await tester.pumpAndSettle();
      expect(find.text('Guarded tables'), findsOneWidget);
    },
  );

  testWidgets(
    'Parcels opens from travel without a ticket and Back preserves Trips',
    (tester) async {
      final router = await _pumpHub(
        tester,
        travelOnly: true,
        tab: HubTab.trips,
        size: const Size(320, 640),
      );
      await tester.pumpAndSettle();
      final parcels = find.text('Parcels');
      await tester.drag(find.text('Trips'), const Offset(-170, 0));
      await tester.pumpAndSettle();
      await tester.tap(parcels);
      await tester.pumpAndSettle();
      expect(find.text('Guarded parcels'), findsOneWidget);
      router.pop();
      await tester.pumpAndSettle();
      expect(find.text('No trips yet.'), findsOneWidget);
    },
  );

  for (final status in ['REQUESTED', 'DECLINED']) {
    testWidgets(
      'Trips shows a first $status request without a waybill or seat',
      (tester) async {
        await _pumpHub(
          tester,
          tab: HubTab.trips,
          requests: [
            ParcelRequest.fromJson({
              'id': 'request-one',
              'transitTripId': 'trip-one',
              'origin': 'Accra',
              'destination': 'Kumasi',
              'departureAt': _now.toIso8601String(),
              'senderName': 'Ama',
              'receiverName': 'Kofi',
              'senderPhone': '0244000001',
              'receiverPhone': '0244000002',
              'description': 'Books',
              'size': 'SMALL',
              'weightKg': 1,
              'fragile': false,
              'status': status,
            }),
          ],
        );
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey('my-parcels')), findsOneWidget);
        expect(find.text('No trips yet.'), findsNothing);
        expect(find.text('All of them were handed over'), findsNothing);
        expect(
          find.textContaining(
            status == 'REQUESTED' ? 'awaiting inspection' : 'View requests',
          ),
          findsOneWidget,
        );
      },
    );
  }

  testWidgets(
    'protected Tables opens table reservations without stays or unrelated tabs',
    (tester) async {
      await _pumpHub(
        tester,
        tablesOnly: true,
        stays: [
          _stay(),
          _stay(id: 'table', category: 'FOOD', nights: 0),
        ],
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('reservation-table')), findsOneWidget);
      expect(find.byKey(const ValueKey('reservation-r1')), findsNothing);
      expect(find.text('Orders'), findsNothing);
      expect(find.text('Bills'), findsNothing);
      expect(find.text('Trips'), findsNothing);
    },
  );
  group('what needs you', () {
    test('most urgent first, and only what is waiting', () {
      final tasks = hubTasks(
        now: _now,
        orders: [
          _order(id: 'pay'),
          _order(
            id: 'got',
            status: 'DELIVERED',
            escrowStatus: 'PENDING_SETTLEMENT',
          ),
          _order(id: 'paid', status: 'PAID', escrowStatus: 'FUNDED'),
        ],
        trips: [
          _trip(id: 'soon'),
          _trip(id: 'far', at: _now.add(const Duration(days: 4))),
          _trip(
            id: 'idc',
            status: 'IN_PROGRESS',
            boarding: {'method': 'ID_CHECK', 'at': _now.toIso8601String()},
            payment: 'HELD',
          ),
        ],
        reservations: [
          _stay(id: 'today'),
          _stay(id: 'next-month', start: DateTime(2027, 1, 5, 14)),
          _stay(id: 'gone', status: 'COMPLETED', start: DateTime(2026, 11, 1)),
        ],
        invoices: [
          _bill(id: 'due'),
          _bill(id: 'done', status: 'PAID'),
        ],
      );
      expect(tasks.map((t) => '${t.kind.name}:${t.id}').toList(), [
        'answerBoarding:idc',
        'payOrder:pay',
        'boardingPass:soon',
        'checkIn:today',
        'confirmOrder:got',
        'payBill:due',
      ]);
      expect(tasks[1].title, r'Pay $12.625');
      expect(tasks[2].route, '/marketplace/transit/boarding/soon');
      expect(tasks[3].route, '/marketplace/booking/checkin-qr/today');
      expect(tasks[4].route, isNull); // its actions are on the Orders tab
    });

    test('a USDC-native bill reads in cedi first, USDC as the note', () {
      final tasks = hubTasks(
        now: _now,
        invoices: [_bill(id: 'due')],
        billAmount: (usdc) => const ResolvedNativeAmount(
          primary: 'GH\u20B5 190.00',
          secondary: 'current estimate \u00B7 12.50 USDC',
          inlineLead: '',
          inlineTail: '',
          kind: EquivalenceKind.currentEstimate,
          semanticsLabel: '',
        ),
      );
      expect(tasks.single.title, 'Pay GH\u20B5 190.00');
      expect(tasks.single.detail, contains('12.50 USDC'));
      expect(tasks.single.title, isNot(contains(r'$')));
    });

    test(
      'a USDC-native bill with no usable rate never invents a cedi figure',
      () {
        final tasks = hubTasks(
          now: _now,
          invoices: [_bill(id: 'due')],
          billAmount: (usdc) => const ResolvedNativeAmount(
            primary: '12.50 USDC',
            secondary: 'GHS equivalent unavailable',
            inlineLead: '',
            inlineTail: '',
            kind: EquivalenceKind.unavailable,
            semanticsLabel: '',
          ),
        );
        expect(tasks.single.title, 'Pay a bill');
        expect(tasks.single.detail, contains('cedi value \u2014'));
        expect(tasks.single.title, isNot(contains('0.00')));
      },
    );

    test('a table bill that is ready is a task; an open tab is not', () {
      final tasks = hubTasks(
        now: _now,
        tabs: [
          _tab(id: 'ready'),
          _tab(id: 'eating', status: 'OPEN'),
        ],
        invoices: [_bill(id: 'due')],
      );
      expect(tasks.map((t) => '${t.kind.name}:${t.id}').toList(), [
        'payTab:ready',
        'payBill:due',
      ]);
      expect(tasks.first.title, 'Pay GH₵ 86.50');
      expect(tasks.first.detail, 'Chef Abby · table 7 · bill ready');
      expect(tasks.first.route, '/business-market/dine-in/ready');
    });

    test('tabs read from a link', () {
      expect(hubTabFromQuery('trips'), HubTab.trips);
      expect(hubTabFromQuery('stays'), HubTab.reservations);
      expect(hubTabFromQuery('bills'), HubTab.bills);
      expect(hubTabFromQuery(null), HubTab.orders);
      expect(hubTabFromQuery('nonsense'), HubTab.orders);
    });
  });

  group('reservations', () {
    test(
      'a stay checked in by ID check, still held, is a "Was this you?" task',
      () {
        final tasks = hubTasks(
          reservations: [
            _stay(
              id: 'idc',
              status: 'CHECKED_IN',
              escrow: {'status': 'FUNDED', 'amountUsdc': '180'},
              checkIn: {'method': 'ID_CHECK'},
            ),
            _stay(
              id: 'qr',
              status: 'CHECKED_IN',
              escrow: {'status': 'FUNDED', 'amountUsdc': '180'},
              checkIn: {'method': 'QR'},
            ),
          ],
          now: _now,
        );
        final answers = tasks
            .where((t) => t.kind == HubTaskKind.answerCheckIn)
            .toList();
        expect(answers.map((t) => t.id), ['idc']);
        expect(answers.single.title, 'Was this you?');
        expect(answers.single.tab, HubTab.reservations);
      },
    );

    test('a stay counts nights; a table is same-day', () {
      expect(_stay(nights: 2).nights, 2);
      expect(_stay(nights: 2).isStay, isTrue);
      final table = _stay(nights: 0, category: 'FOOD_BEVERAGE');
      expect(table.nights, 0);
      expect(table.isStay, isFalse);
    });

    test('the check-in QR applies from a day before until the end', () {
      final r = _stay(start: DateTime(2026, 12, 5, 14));
      expect(r.canShowCheckInQr(DateTime(2026, 12, 4, 13)), isFalse);
      expect(r.canShowCheckInQr(DateTime(2026, 12, 4, 15)), isTrue);
      expect(r.canShowCheckInQr(DateTime(2026, 12, 6, 9)), isTrue);
      expect(r.canShowCheckInQr(DateTime(2026, 12, 7, 12)), isFalse);
      expect(_stay(status: 'PENDING').canShowCheckInQr(_now), isFalse);
    });
  });

  group('the hub', () {
    testWidgets('a room bill opens its own tab from the bills list', (
      tester,
    ) async {
      await _pumpHub(
        tester,
        tab: HubTab.bills,
        tabs: [_tab(id: 'room', reservationId: 'res-1')],
      );
      expect(find.text('Room bills'), findsOneWidget);
      expect(find.text('At the table'), findsNothing);
      expect(find.text('Chef Abby · Room bill'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('hub-table-tab-room')));
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 60));
      }
      expect(find.text('tab room'), findsOneWidget);
    });

    testWidgets('Bills shows table tabs first; one opens its tab', (
      tester,
    ) async {
      await _pumpHub(
        tester,
        tab: HubTab.bills,
        tabs: [
          _tab(id: 'eating', status: 'OPEN', total: '40.00'),
          _tab(id: 'ready'),
        ],
        bills: [_bill(id: 'due')],
      );
      expect(find.text('At the table'), findsOneWidget);
      // Ready to pay first.
      final ready = tester.getTopLeft(
        find.byKey(const ValueKey('hub-table-tab-ready')),
      );
      final eating = tester.getTopLeft(
        find.byKey(const ValueKey('hub-table-tab-eating')),
      );
      expect(ready.dy, lessThan(eating.dy));
      expect(find.text('Pay GH₵ 86.50'), findsWidgets); // the task and the tile
      expect(find.text('GH₵ 40.00'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('hub-table-tab-eating')));
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 60));
      }
      expect(find.text('tab eating'), findsOneWidget);
    });

    testWidgets('Needs you opens the check-in QR directly', (tester) async {
      await _pumpHub(tester, stays: [_stay(id: 'today')]);
      expect(find.byKey(const ValueKey('hub-needs-you')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('hub-task-checkIn-today')));
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 60));
      }
      // push() opens the page on top; the opened page is the proof.
      expect(find.text('check-in today'), findsOneWidget);
    });

    testWidgets(
      'a failed history read offers recovery without reporting an empty store',
      (tester) async {
        final orders = [_order(id: 'retry')];
        await _pumpHub(
          tester,
          orders: orders,
          storefront: _Storefront(orders)..failOnce = true,
        );
        expect(find.text('Could not load orders'), findsOneWidget);
        expect(find.text('No orders yet'), findsNothing);
        expect(find.textContaining('private server detail'), findsNothing);
        await tester.tap(find.text('Try again'));
        for (var i = 0; i < 6; i++) {
          await tester.pump(const Duration(milliseconds: 100));
        }
        expect(find.text('ORD-retry'), findsOneWidget);
      },
    );
    testWidgets('reopen a pickup without putting its code in history', (
      tester,
    ) async {
      await _pumpHub(
        tester,
        orders: [
          {..._order(id: 'again', status: 'PAID'), 'fulfilment': 'PICKUP'},
        ],
      );
      expect(find.text('246 810'), findsNothing);
      final action = find.byKey(const ValueKey('track-order-again'));
      await tester.ensureVisible(action);
      await tester.tap(action);
      for (var i = 0; i < 8; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(find.byKey(const ValueKey('shop-order-qr')), findsOneWidget);
      expect(find.text('246 810'), findsOneWidget);
      await tester.binding.handlePopRoute();
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(action, findsOneWidget);
    });
    testWidgets(
      'delivery has a distinct action and handed-over orders have no code shortcut',
      (tester) async {
        await _pumpHub(
          tester,
          orders: [
            {
              ..._order(id: 'delivery', status: 'PAID'),
              'fulfilment': 'DELIVERY',
            },
            {
              ..._order(id: 'past', status: 'PAID'),
              'fulfilment': 'PICKUP',
              'shopStage': 'HANDED_OVER',
            },
          ],
        );
        expect(find.text('Track delivery'), findsOneWidget);
        expect(find.byKey(const ValueKey('track-order-past')), findsNothing);
      },
    );

    testWidgets('a task without a route switches to its tab', (tester) async {
      await _pumpHub(
        tester,
        tab: HubTab.bills,
        orders: [
          _order(
            id: 'got',
            status: 'DELIVERED',
            escrowStatus: 'PENDING_SETTLEMENT',
          ),
        ],
      );
      await tester.tap(find.byKey(const ValueKey('hub-task-confirmOrder-got')));
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 60));
      }
      expect(find.byKey(const ValueKey('order-got-it-got')), findsOneWidget);
    });

    // The strip was a fixed 84 high, so a two-line task was cut off as soon as
    // the reader chose larger text. Which tasks appear depends on the hour.
    testWidgets('a two-line task fits at larger text', (tester) async {
      tester.view.physicalSize = const Size(360, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      for (final scale in [1.0, 1.3, 1.5, 2.0]) {
        await tester.pumpWidget(
          ProviderScope(
            child: MaterialApp(
              home: MediaQuery(
                data: MediaQueryData(
                  size: const Size(360, 640),
                  textScaler: TextScaler.linear(scale),
                ),
                child: Scaffold(
                  body: Consumer(
                    builder: (_, ref, _) => NeedsYouStrip(
                      tasks: const [
                        HubTask(
                          kind: HubTaskKind.answerBoarding,
                          title: 'Was this you?',
                          detail:
                              'Boarded by ID check · Kumasi Asafo → Accra Circle',
                          tab: HubTab.trips,
                        ),
                      ],
                      tone: AzTwoTone.of(ref.watch(themeProvider)),
                      onOpen: (_) {},
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        expect(tester.takeException(), isNull, reason: 'at $scale');
      }
    });

    testWidgets(
      'the alert shows the full bill amount at phone and large text sizes',
      (tester) async {
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        const title = 'Bill · about GH₵ 450.63';
        for (final width in [320.0, 390.0]) {
          for (final scale in [1.0, 2.0]) {
            tester.view.physicalSize = Size(width, 844);
            await tester.pumpWidget(
              ProviderScope(
                child: MaterialApp(
                  home: MediaQuery(
                    data: MediaQueryData(
                      size: Size(width, 844),
                      textScaler: TextScaler.linear(scale),
                    ),
                    child: Scaffold(
                      body: Consumer(
                        builder: (_, ref, _) => NeedsYouStrip(
                          tasks: const [
                            HubTask(
                              kind: HubTaskKind.payBill,
                              title: title,
                              detail: 'Test hotel',
                              tab: HubTab.bills,
                            ),
                          ],
                          tone: AzTwoTone.of(ref.watch(themeProvider)),
                          onOpen: (_) {},
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            );
            final text = tester.renderObject<RenderParagraph>(find.text(title));
            expect(text.didExceedMaxLines, isFalse);
            expect(tester.takeException(), isNull);
          }
        }
      },
    );

    testWidgets('nothing waiting: no Needs you strip', (tester) async {
      await _pumpHub(
        tester,
        orders: [_order(id: 'paid', status: 'PAID', escrowStatus: 'FUNDED')],
      );
      expect(find.byKey(const ValueKey('hub-needs-you')), findsNothing);
      expect(
        find.text('Paid · held until the store hands your order over.'),
        findsOneWidget,
      );
    });

    testWidgets('Reservations: the QR only when it applies', (tester) async {
      await _pumpHub(
        tester,
        tab: HubTab.reservations,
        stays: [
          _stay(id: 'today'),
          _stay(id: 'later', start: DateTime(2027, 1, 5, 14)),
          _stay(
            id: 'table',
            nights: 0,
            category: 'FOOD_BEVERAGE',
            start: DateTime(2026, 12, 5, 19, 30),
          ),
        ],
      );
      expect(
        find.byKey(const ValueKey('reservation-qr-today')),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey('reservation-qr-later')), findsNothing);
      expect(
        find.text('Sat 5 Dec → Mon 7 Dec · 2 nights · 2 guests'),
        findsOneWidget,
      );
      expect(find.text('Sat 5 Dec · 19:30 · Table for 2'), findsOneWidget);
    });

    testWidgets('Bills: unpaid first, and each opens its invoice', (
      tester,
    ) async {
      await _pumpHub(
        tester,
        tab: HubTab.bills,
        bills: [
          _bill(id: 'old', status: 'PAID', biz: 'Kenkey House'),
          _bill(id: 'due'),
        ],
      );
      final due = tester.getTopLeft(find.byKey(const ValueKey('bill-due')));
      final old = tester.getTopLeft(find.byKey(const ValueKey('bill-old')));
      expect(due.dy, lessThan(old.dy));
      expect(find.text('Unpaid'), findsOneWidget);
    });
  });

  testWidgets(
    'an escrow expiry alone does not promise an order payment window',
    (tester) async {
      await _pumpHub(tester, orders: [_order(id: 'pay')]);
      expect(find.text('Not paid yet.'), findsOneWidget);
      expect(find.textContaining('24 hours'), findsNothing);
      expect(find.byKey(const ValueKey('order-pay-pay')), findsOneWidget);
    },
  );

  group('captures', () {
    for (final dark in [true, false]) {
      testWidgets('hub ${dark ? 'dark' : 'light'}', (tester) async {
        await tester.runAsync(_loadFonts);
        await _pumpHub(
          tester,
          dark: dark,
          orders: [
            _order(id: 'pay'),
            _order(
              id: 'got',
              status: 'DELIVERED',
              escrowStatus: 'PENDING_SETTLEMENT',
              store: 'Ama Shoes',
            ),
            _order(
              id: 'done',
              status: 'COMPLETED',
              escrowStatus: 'SETTLED',
              store: 'Makola Fresh',
            ),
          ],
          trips: [_trip(id: 'soon')],
          stays: [_stay(id: 'today')],
          bills: [_bill(id: 'due')],
        );
        await expectLater(
          find.byType(OrdersBookingsHubScreen),
          matchesGoldenFile(
            'goldens/hub/orders_bookings_${dark ? 'dark' : 'light'}.png',
          ),
        );
      });
    }
  });

  group('a paid stay', () {
    testWidgets('says where the money is, and can be cancelled', (
      tester,
    ) async {
      final bookings = _Bookings();
      final phone = FakePhone();
      await _pumpHub(
        tester,
        tab: HubTab.reservations,
        bookings: bookings,
        phone: phone,
        stays: [
          _stay(
            id: 'paid',
            start: DateTime(2026, 12, 9, 14),
            escrow: {'status': 'FUNDED', 'amountUsdc': '180', 'feeUsdc': '1.8'},
          ),
        ],
      );
      expect(
        find.text('Paid \$180.00 USDC · held until you check in'),
        findsOneWidget,
      );
      await tester.tap(find.byKey(const ValueKey('reservation-cancel-paid')));
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 60));
      }
      expect(
        find.text(
          'You get \$180.00 USDC back in your wallet. The Azaman fee is not refunded.',
        ),
        findsOneWidget,
      );
      await tester.tap(
        find.byKey(const ValueKey('reservation-cancel-confirm-paid')),
      );
      await tester.pumpAndSettle();
      // It is paid for, so the person proves it is them before anything is
      // sent; closing that page cancels nothing.
      expect(unlockPage(), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('unlock-close')));
      await tester.pumpAndSettle();
      expect(bookings.cancelled, isEmpty);

      phone.answer = true;
      await tester.tap(find.byKey(const ValueKey('reservation-cancel-paid')));
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const ValueKey('reservation-cancel-confirm-paid')),
      );
      await tester.pumpAndSettle();
      expect(bookings.cancelled, ['paid']);
    });

    testWidgets('inside the late window: the dialog says what the hotel keeps', (
      tester,
    ) async {
      // _now is 5 Dec 09:00; the stay starts 6 Dec 14:00, within 48 hours.
      await _pumpHub(
        tester,
        tab: HubTab.reservations,
        stays: [
          _stay(
            id: 'late',
            start: DateTime(2026, 12, 6, 14),
            escrow: {'status': 'FUNDED', 'amountUsdc': '180', 'feeUsdc': '1.8'},
            stayTerms: {
              'lateCancelHours': 48,
              'lateCancelBps': 2000,
              'noShowBps': 1000,
            },
          ),
        ],
      );
      await tester.tap(find.byKey(const ValueKey('reservation-cancel-late')));
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 60));
      }
      expect(
        find.text(
          'This is within 48 hours of the check-in day, so Labadi Beach Hotel keeps 20% (\$36.00 USDC). '
          'You get \$144.00 USDC back in your wallet. The Azaman fee is not refunded.',
        ),
        findsOneWidget,
      );
    });

    testWidgets('a cedi stay: its room, cedis to the pesewa, and its page', (
      tester,
    ) async {
      await _pumpHub(
        tester,
        tab: HubTab.reservations,
        stays: [
          _stay(
            id: 'cedi',
            start: DateTime(2026, 12, 6, 14),
            amountGhs: '333.33',
            room: {'id': 'room-204', 'roomNumber': '204', 'roomType': 'DELUXE'},
            escrow: {
              'status': 'FUNDED',
              'amountGhs': '333.33',
              'feeGhs': '3.33',
            },
            stayTerms: {'lateCancelHours': 48, 'lateCancelBps': 1250},
          ),
        ],
      );
      expect(find.text('Room 204 · Deluxe'), findsOneWidget);
      expect(
        find.text('Paid GH₵\u00a0333.33 · held until you check in'),
        findsOneWidget,
      );
      await tester.tap(find.byKey(const ValueKey('reservation-cancel-cedi')));
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 60));
      }
      // 12.5% of 333.33 is 41.66625: the hotel keeps 41.67, as the server
      // rounds it.
      expect(
        find.text(
          'This is within 48 hours of the check-in day, so Labadi Beach Hotel keeps 12.50% (GH₵\u00a041.67). '
          'You get GH₵\u00a0291.66 back in your wallet. The Azaman fee is not refunded.',
        ),
        findsOneWidget,
      );
      await tester.tap(find.text('Keep it'));
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 60));
      }
      await tester.tap(find.byKey(const ValueKey('reservation-stay-cedi')));
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 60));
      }
      expect(find.text('stay cedi'), findsOneWidget);
    });

    testWidgets('the hotel cancelled: everything came back, fee included', (
      tester,
    ) async {
      await _pumpHub(
        tester,
        tab: HubTab.reservations,
        stays: [
          _stay(
            id: 'gone',
            status: 'CANCELLED_BUSINESS',
            escrow: {
              'status': 'REFUNDED',
              'amountUsdc': '180',
              'feeUsdc': '1.8',
            },
          ),
        ],
      );
      expect(
        find.text('Refunded \$181.80 USDC · the hotel cancelled'),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('reservation-cancel-gone')),
        findsNothing,
      );
    });

    testWidgets('checked in by ID check: the guest is asked, and can confirm', (
      tester,
    ) async {
      final bookings = _Bookings();
      await _pumpHub(
        tester,
        tab: HubTab.reservations,
        bookings: bookings,
        stays: [
          _stay(
            id: 'idc',
            status: 'CHECKED_IN',
            escrow: {'status': 'FUNDED', 'amountUsdc': '180', 'feeUsdc': '1.8'},
            checkIn: {'method': 'ID_CHECK', 'at': _now.toIso8601String()},
          ),
        ],
      );
      expect(
        find.text('Paid \$180.00 USDC · held until you confirm it was you'),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('reservation-idcheck-idc')),
        findsOneWidget,
      );
      await tester.tap(find.byKey(const ValueKey('checkin-yes-idc')));
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 60));
      }
      expect(bookings.confirmed, ['idc']);
    });

    testWidgets('checked in by ID check: "Not me" reports it with a reason', (
      tester,
    ) async {
      final bookings = _Bookings();
      await _pumpHub(
        tester,
        tab: HubTab.reservations,
        bookings: bookings,
        stays: [
          _stay(
            id: 'idc',
            status: 'CHECKED_IN',
            escrow: {'status': 'FUNDED', 'amountUsdc': '180', 'feeUsdc': '1.8'},
            checkIn: {'method': 'ID_CHECK', 'at': _now.toIso8601String()},
          ),
        ],
      );
      await tester.tap(find.byKey(const ValueKey('checkin-not-me-idc')));
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 60));
      }
      await tester.enterText(
        find.byKey(const ValueKey('checkin-report-reason-idc')),
        'I have not arrived yet',
      );
      await tester.tap(find.byKey(const ValueKey('checkin-report-send-idc')));
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 60));
      }
      expect(bookings.reported, ['idc:I have not arrived yet']);
    });

    testWidgets('confirmed or paid out: nothing more is asked', (tester) async {
      await _pumpHub(
        tester,
        tab: HubTab.reservations,
        stays: [
          _stay(
            id: 'done',
            status: 'CHECKED_IN',
            escrow: {
              'status': 'SETTLED',
              'amountUsdc': '180',
              'feeUsdc': '1.8',
            },
            checkIn: {
              'method': 'ID_CHECK',
              'guestConfirmedAt': _now.toIso8601String(),
              'releasedAt': _now.toIso8601String(),
            },
          ),
        ],
      );
      expect(
        find.byKey(const ValueKey('reservation-idcheck-done')),
        findsNothing,
      );
    });

    testWidgets('checked in: paid to the hotel, nothing to cancel', (
      tester,
    ) async {
      await _pumpHub(
        tester,
        tab: HubTab.reservations,
        stays: [
          _stay(
            id: 'in',
            status: 'CHECKED_IN',
            escrow: {
              'status': 'SETTLED',
              'amountUsdc': '180',
              'feeUsdc': '1.8',
            },
          ),
        ],
      );
      expect(
        find.text('Paid \$180.00 USDC · paid to the hotel at check-in'),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey('reservation-cancel-in')), findsNothing);
    });
  });
}
