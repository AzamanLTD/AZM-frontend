// One person, two stores: every Shop staff call names the store on screen,
// and changing store carries nothing over. Customer calls name none.
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:socket_io_client/socket_io_client.dart' as io;

import 'package:azaman/marketplace/shop/shop_fulfilment.dart';
import 'package:azaman/marketplace/shop/shop_staff_orders_screen.dart';
import 'package:azaman/models/business_models.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/providers/auth_provider.dart';
import '../support/pickup_staff.dart';
import 'package:azaman/providers/worker_provider.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/services/business_service.dart';
import 'package:azaman/services/socket_service.dart';
import 'package:azaman/work/shop/shop_data.dart';
import 'package:azaman/work/shop/work_shop_tab.dart';
import 'package:azaman/work/work_ui.dart';

typedef _Call = ({String method, String path, String? store});

Map<String, dynamic> _order(String store) => {
  'id': 'o-$store',
  'orderRef': 'ORD-$store',
  'status': 'PAID',
  'payment': 'PAID',
  'fulfilment': 'PICKUP',
  'stage': 'READY',
  'steps': const [],
  'nextStages': const [],
  'canHandOver': true,
  'items': [
    {'name': 'Rice', 'quantity': 1},
  ],
  'currency': 'GHS',
  'amount': '20.00',
};

/// Answers for the store the request names, as the server does.
class _Stores extends ApiClient {
  Map<String, dynamic>? handoverReply;
  bool cashAvailable = true;
  List? rules = const [];
  bool incomplete = false;
  bool replay = false;
  final calls = <_Call>[];

  Iterable<_Call> get staff =>
      calls.where((c) => c.path.startsWith('/business-os/'));

  http.Response _answer(
    String method,
    String endpoint,
    Map<String, String>? headers,
  ) {
    final store = headers?['x-azaman-business'];
    calls.add((method: method, path: endpoint, store: store));
    final named = store ?? 'default';
    return http.Response(
      jsonEncode({
        'success': true,
        if (endpoint ==
            '/business-os/pos/settlement?includeTax=1&includeBranches=1') ...{
          'available': cashAvailable,
          'currency': 'GHS',
          'methods': ['CASH'],
          if (rules != null) 'taxRules': rules,
        },
        'orders': [_order(named)],
        'order': endpoint == '/business-os/pos/order'
            ? {..._order(named), 'status': 'COMPLETED'}
            : _order(named),
        if (endpoint == '/business-os/pos/order' && !incomplete) ...{
          'currency': 'GHS',
          'duplicate': replay,
        },
        'products': [
          {'id': 'p-$named', 'name': 'Rice $named', 'priceGhs': '20.00'},
        ],
        'items': [
          {'id': 's-$named', 'name': 'Low $named', 'stockQty': 1},
        ],
        'product': {
          'id': method == 'PATCH' ? 'p1' : 's-$named',
          'name': 'Low $named',
          'stockQty': 3,
        },
        'intent': {'id': 'i1', 'method': 'MOMO', 'status': 'WAITING'},
        'addresses': const [],
        'options': const <String, dynamic>{},
        'computedGrand': '20.00',
        'change': '0.00',
        'id': 's-$named',
        'name': 'Low $named',
      }),
      200,
    );
  }

  @override
  Future<http.Response> get(
    String endpoint, {
    Map<String, String>? headers,
    bool requireAuth = true,
  }) async => _answer('GET', endpoint, headers);

  @override
  Future<http.Response> post(
    String endpoint,
    Map<String, dynamic> body, {
    Map<String, String>? headers,
    bool requireAuth = true,
    String? idempotencyKey,
  }) async {
    final reply = _answer('POST', endpoint, headers);
    if (!endpoint.endsWith('/handover')) return reply;
    final orderId = endpoint.endsWith('/orders/handover')
        ? readPickupInput(body['code'] as String)?.orderId
        : endpoint.split('/').reversed.elementAt(1);
    return http.Response(
      jsonEncode(
        handoverReply ??
            {
              'success': true,
              'order': {
                ..._order('staff'),
                'id': orderId,
                'stage': 'HANDED_OVER',
              },
            },
      ),
      200,
    );
  }

  @override
  Future<http.Response> patch(
    String endpoint, {
    Map<String, dynamic>? body,
    Map<String, String>? headers,
    bool requireAuth = true,
  }) async {
    if (endpoint.endsWith('/barcode')) {
      expect(body, {'stockQty': 3, 'expectedStockQty': 4});
    }
    return _answer('PATCH', endpoint, headers);
  }
}

class _Socket extends Fake implements io.Socket {
  _Socket(this.room);

  /// The room a join is answered with.
  final String room;
  final sent = <(String, Object?)>[];

  @override
  void emitWithAck(
    String event,
    dynamic data, {
    Function? ack,
    bool binary = false,
  }) {
    sent.add((event, data));
    if (event == 'join_business_orders') {
      ack?.call({
        'ok': true,
        'rooms': [room],
      });
    }
  }
}

StaffAccess _access(
  String store, [
  Set<String> rights = const {'orders.manage', 'orders.view', 'retail.view'},
]) => StaffAccess(
  business: BusinessProfile.fromJson({
    'id': store,
    'bizId': 'BIZ-$store',
    'businessName': store,
    'category': 'RETAIL',
  }),
  permissions: rights,
);

Future<void> _frames(WidgetTester tester, [int n = 8]) async {
  for (var i = 0; i < n; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

class _ShopAccess extends ApiClient {
  _ShopAccess(this.grant, this.permissions);
  final Object? grant;
  final List<String> permissions;
  @override
  Future<http.Response> get(
    String endpoint, {
    Map<String, String>? headers,
    bool requireAuth = true,
  }) async {
    expect(headers?['x-azaman-business'], 'west');
    return http.Response(
      jsonEncode({
        'success': true,
        'business': {
          'id': 'west',
          'bizId': 'BIZ-west',
          'businessName': 'West',
          'category': 'RETAIL',
        },
        'access': {
          'isOwner': false,
          'permissions': permissions,
          'canUseTill': grant,
        },
      }),
      200,
    );
  }
}

void main() {
  test(
    'the workplace reads an explicit branch till grant independently from broad rights',
    () async {
      for (final grant in [true, false, null, 'true', 1]) {
        final permissions = grant == true ? <String>[] : ['orders.manage'];
        final access = await BusinessService(
          apiClient: _ShopAccess(grant, permissions),
        ).getStaffAccess(workplaceId: 'west');
        expect(access?.canUseTill, grant == true);
        expect(access?.can('orders.manage'), grant != true);
        expect(access?.can('orders.refund'), isFalse);
      }
    },
  );
  test(
    'an outlet-only till does not grant all orders or carry over to food',
    () {
      final staff = StaffAccess(
        business: _access('shop').business,
        permissions: const {},
        tillGranted: true,
      );
      expect(staff.canUseTill, isTrue);
      final suspended = StaffAccess(
        business: staff.business,
        permissions: const {'orders.manage'},
        tillGranted: false,
      );
      expect(suspended.canUseTill, isFalse);
      expect(_access('shop').canUseTill, isTrue);
      expect(staff.can('orders.manage'), isFalse);
      expect(staff.can('orders.refund'), isFalse);
      expect(_access('shop', const {}).canUseTill, isFalse);
      final eat = StaffAccess(
        business: BusinessProfile.fromJson({
          'id': 'eat',
          'bizId': 'BIZ-eat',
          'businessName': 'Eat',
          'category': 'FOOD_BEVERAGE',
        }),
        permissions: const {},
        tillGranted: true,
      );
      expect(eat.canUseTill, isFalse);
    },
  );

  test('the till rounds each tax line in pesewas and preserves unknowns', () {
    const rate = {'type': 'PERCENTAGE', 'value': '2.5'};
    expect(
      tillTaxPesewas(5100, [
        rate,
        rate,
        {'type': 'FLAT', 'value': '0.005'},
      ]),
      257,
    );
    expect(tillTaxPesewas(5100, []), 0);
    expect(tillTaxPesewas(5100, null), isNull);
    expect(tillTaxPesewas(5100, [rate, {}]), isNull);
    expect(
      tillTaxPesewas(5100, [
        {'type': 'FLAT', 'value': '-1'},
      ]),
      isNull,
    );
  });
  TestWidgetsFlutterBinding.ensureInitialized();
  const water = TillProduct(
    id: 'p1',
    name: 'Water',
    pesewas: 2000,
    soldOut: false,
  );

  tearDown(() {
    SocketService.instance.rawSocketForTesting = null;
    SocketService.instance.leaveBusinessOrdersRoom();
  });

  group('calls', () {
    test(
      'an incomplete cash response cannot produce a receipt and a replay uses the recorded tender',
      () async {
        final api = _Stores()..incomplete = true;
        final service = TillService(api, workplaceId: 'west');
        Future<TillReceipt> submit(int given) => service.cash(
          lines: const [TillLine(water, 1)],
          given: given,
          key: 'same',
        );
        await expectLater(submit(2000), throwsFormatException);
        api.incomplete = false;
        await expectLater(submit(3000), throwsFormatException);
        api.replay = true;
        final receipt = await submit(3000);
        expect(receipt.cashGiven, 2000);
        expect(receipt.change, 0);
      },
    );
    test('a response for a different product cannot confirm a count', () async {
      final till = TillService(_Stores(), workplaceId: 'east');
      await expectLater(
        till.setCount('p2', 3, expectedStockQty: 4),
        throwsFormatException,
      );
    });
    test('handover checks the scanned order and the server receipt', () async {
      final api = _Stores();
      final orders = ShopFulfilmentApi(api, workplaceId: 'east');
      await expectLater(
        orders.handOver(
          orderId: 'o-east',
          code: 'azaman-pickup:v1:o-west:246810',
        ),
        throwsFormatException,
      );
      expect(api.calls, isEmpty);
      for (final reply in [
        {
          'success': true,
          'order': {..._order('west'), 'stage': 'HANDED_OVER'},
        },
        {'success': true, 'order': _order('east')},
        {
          'success': false,
          'order': {..._order('east'), 'stage': 'HANDED_OVER'},
        },
        {
          'success': true,
          'order': {
            ..._order('east'),
            'stage': 'HANDED_OVER',
            'pickupLocked': true,
          },
        },
        {
          'success': true,
          'order': {'id': 'o-east', 'stage': 'HANDED_OVER'},
        },
        {
          'success': true,
          'order': {
            ..._order('east'),
            'stage': 'HANDED_OVER',
            'store': {'id': 'west'},
          },
        },
      ]) {
        api.handoverReply = reply;
        await expectLater(
          orders.handOver(orderId: 'o-east', code: '246810'),
          throwsFormatException,
        );
      }
      expect(api.calls, hasLength(6));
    });

    test('every staff call names its store', () async {
      final api = _Stores();
      final scope = ProviderContainer(
        overrides: [apiClientProvider.overrideWithValue(api)],
      );
      addTearDown(scope.dispose);
      for (final store in ['east', 'west']) {
        final orders = scope.read(staffShopApiProvider(store));
        final till = scope.read(tillServiceProvider(store));
        await orders.staffOrders();
        await orders.staffOrders(done: true);
        await orders.moveStage('o1', 'PACKED');
        await orders.handOver(orderId: 'o1', code: '246810');
        await orders.handOver(code: 'azaman-pickup:v1:o1:246810');
        await till.shelf();
        await till.sales();
        await till.lookup('6001001');
        await till.lowStock();
        await till.setCount('p1', 3, expectedStockQty: 4);
        await till.sendCount('p1', 3);
        await till.cash(
          lines: const [TillLine(water, 1)],
          given: 2000,
          key: 'k',
        );
        await till.startIntent(
          lines: const [TillLine(water, 1)],
          method: 'MOMO',
          key: 'k',
        );
        await till.intent('i1');
        await till.cancelIntent('i1');
        await till.resendIntent('i1');
        expect(api.calls.map((c) => c.store), List.filled(16, store));
        expect(api.staff, hasLength(15));
        api.calls.clear();
      }
    });

    test('customer calls and the public shelf never name a store', () async {
      final api = _Stores();
      final scope = ProviderContainer(
        overrides: [apiClientProvider.overrideWithValue(api)],
      );
      addTearDown(scope.dispose);
      // The store picked in Work is not a customer's business either.
      scope.read(activeWorkplaceProvider.notifier).state = 'east';
      for (final shop in [
        scope.read(shopFulfilmentApiProvider),
        scope.read(staffShopApiProvider('east')),
      ]) {
        await shop.addresses();
        await shop.storeOptions('west');
        await shop.myOrder('o1');
        await shop.newPickupCode('o1');
      }
      expect(api.calls, hasLength(8));
      expect(api.calls.map((c) => c.store), everyElement(isNull));
    });

    test('a malformed store id is refused and nothing is sent', () async {
      final api = _Stores();
      final orders = ShopFulfilmentApi(api, workplaceId: 'east west');
      final till = TillService(api, workplaceId: '');
      await expectLater(orders.staffOrders(), throwsFormatException);
      await expectLater(
        orders.handOver(orderId: 'o1', code: '246810'),
        throwsFormatException,
      );
      await expectLater(till.lowStock(), throwsFormatException);
      await expectLater(
        till.cash(lines: const [TillLine(water, 1)], given: 2000, key: 'k'),
        throwsFormatException,
      );
      expect(api.calls, isEmpty);
    });

    test('each store has its own basket', () {
      final scope = ProviderContainer();
      addTearDown(scope.dispose);
      scope.listen(tillCartProvider('east'), (_, _) {});
      scope.listen(tillCartProvider('west'), (_, _) {});
      scope.read(tillCartProvider('east').notifier).add(water);
      expect(scope.read(tillCartProvider('east')).count, 1);
      expect(scope.read(tillCartProvider('west')).isEmpty, isTrue);
    });
  });

  group('orders room', () {
    test('a join names the store and a switch leaves the last one', () {
      final socket = _Socket('biz_east_orders');
      SocketService.instance.rawSocketForTesting = socket;
      SocketService.instance.joinBusinessOrdersRoom(workplaceId: 'east');
      expect(socket.sent, hasLength(1));
      expect(socket.sent.single.$2, {'businessProfileId': 'east'});
      SocketService.instance.joinBusinessOrdersRoom(workplaceId: 'west');
      expect(socket.sent[1].$1, 'leave_business_orders');
      expect(socket.sent[2].$1, 'join_business_orders');
      expect(socket.sent[2].$2, {'businessProfileId': 'west'});
    });

    test('another store’s room is left at once', () {
      final socket = _Socket('biz_default_orders');
      SocketService.instance.rawSocketForTesting = socket;
      SocketService.instance.joinBusinessOrdersRoom(workplaceId: 'east');
      expect(socket.sent.map((s) => s.$1), [
        'join_business_orders',
        'leave_business_orders',
      ]);
    });

    test('with no store named the default room is kept', () {
      final socket = _Socket('biz_default_orders');
      SocketService.instance.rawSocketForTesting = socket;
      SocketService.instance.joinBusinessOrdersRoom();
      expect(socket.sent, hasLength(1));
      expect(socket.sent.single.$2, <String, dynamic>{});
    });
  });

  group('screens', () {
    Future<void> pump(WidgetTester tester, _Stores api, Widget child) async {
      tester.view.physicalSize = const Size(400, 2200);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      SharedPreferences.setMockInitialValues({});
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            themeProvider.overrideWith((ref) => ThemeProvider()),
            apiClientProvider.overrideWithValue(api),
            activeWorkplaceProvider.overrideWith((ref) => 'picked'),
            if (child is ShopStaffOrdersScreen && child.canWork)
              authProvider.overrideWith((_) => PickupStaff()),
          ],
          child: MaterialApp(home: child),
        ),
      );
      await _frames(tester);
    }

    Widget orders(String? store) => ShopStaffOrdersScreen(
      canWork: true,
      workplaceId: store,
      poll: Duration.zero,
    );

    testWidgets('store orders: a switch reads, joins and hands over there', (
      tester,
    ) async {
      final api = _Stores();
      await pump(tester, api, orders('east'));
      expect(find.text('ORD-east'), findsOneWidget);
      expect(SocketService.instance.businessOrdersWorkplaceForTesting, 'east');

      api.calls.clear();
      await pump(tester, api, orders('west'));
      expect(find.text('ORD-east'), findsNothing);
      expect(find.text('ORD-west'), findsOneWidget);
      expect(SocketService.instance.businessOrdersWorkplaceForTesting, 'west');

      await tester.tap(
        find.byKey(const ValueKey('shop-order-handover-o-west')),
      );
      await _frames(tester);
      await tester.enterText(
        find.byKey(const ValueKey('handover-code')),
        '246810',
      );
      await tester.tap(find.byKey(const ValueKey('handover-confirm')));
      await _frames(tester);
      expect(
        api.calls.where((c) => c.method == 'POST').single.path,
        '/business-os/shop/orders/o-west/handover',
      );
      expect(api.calls.map((c) => c.store), everyElement('west'));
    });

    testWidgets('store orders: only this store’s new orders buzz', (
      tester,
    ) async {
      await pump(tester, _Stores(), orders('east'));
      SocketService.instance.dispatchTestEvent('shop_order_new', {
        'orderId': 'o-west',
        'orderRef': 'ORD-west',
      });
      await _frames(tester);
      expect(find.byKey(const ValueKey('shop-orders-new-note')), findsNothing);
      SocketService.instance.dispatchTestEvent('shop_order_new', {
        'orderId': 'o-east',
        'orderRef': 'ORD-east',
      });
      await _frames(tester);
      expect(
        find.byKey(const ValueKey('shop-orders-new-note')),
        findsOneWidget,
      );
      await tester.pump(const Duration(seconds: 21));
    });

    testWidgets('store orders: no store named ignores the one in Work', (
      tester,
    ) async {
      final api = _Stores();
      await pump(tester, api, orders(null));
      expect(find.text('ORD-default'), findsOneWidget);
      expect(api.staff.map((c) => c.store), everyElement(isNull));
    });

    Widget section(StaffAccess access) => Scaffold(
      body: SingleChildScrollView(
        child: WorkShopSection(access: access, tone: WorkTone.of(null)),
      ),
    );

    testWidgets(
      'refresh reloads only the open shop shelf and preserves the basket',
      (tester) async {
        final api = _Stores();
        final access = _access('east');
        await pump(tester, api, section(access));
        await tester.tap(find.byKey(const ValueKey('till-tile-p-east')));
        await tester.pump();
        api.calls.clear();
        await refreshShopWork(
          tester.element(find.byType(WorkShopSection)),
          access,
        );
        await _frames(tester);
        expect(api.calls.single.path, contains('/business-os/pos/products'));
        expect(api.calls.single.store, 'east');
        expect(find.byKey(const ValueKey('till-total')), findsOneWidget);
      },
    );
    testWidgets(
      'till: a switch empties the basket and sells at the new store',
      (tester) async {
        final api = _Stores();
        await pump(tester, api, section(_access('east')));
        await tester.tap(find.byKey(const ValueKey('till-tile-p-east')));
        await tester.pump();
        expect(find.byKey(const ValueKey('till-total')), findsOneWidget);

        await pump(tester, api, section(_access('west')));
        expect(find.byKey(const ValueKey('till-tile-p-east')), findsNothing);
        expect(find.byKey(const ValueKey('till-total')), findsNothing);

        api.calls.clear();
        await tester.tap(find.byKey(const ValueKey('till-tile-p-west')));
        await tester.pump();
        await tester.tap(find.byKey(const ValueKey('till-charge')));
        await _frames(tester);
        await tester.tap(find.byKey(const ValueKey('tender-cash')));
        await _frames(tester);
        await tester.tap(find.byKey(const ValueKey('cash-chip-Exact')));
        await tester.pump();
        await tester.tap(find.byKey(const ValueKey('cash-confirm')));
        await _frames(tester);
        expect(find.byKey(const ValueKey('intent-paid')), findsOneWidget);
        expect(api.staff.map((call) => call.path), [
          '/business-os/pos/settlement?includeTax=1&includeBranches=1',
          '/business-os/pos/order',
        ]);
        expect(api.staff.first.store, 'west');
        final sale = api.staff.last;
        expect(sale.path, '/business-os/pos/order');
        expect(sale.store, 'west');
      },
    );

    testWidgets(
      'live checkout waits for cash support and offers no payment prompts',
      (tester) async {
        final api = _Stores()..cashAvailable = false;
        await pump(tester, api, section(_access('west')));
        await tester.tap(find.byKey(const ValueKey('till-tile-p-west')));
        await tester.pump();
        await tester.tap(find.byKey(const ValueKey('till-charge')));
        await _frames(tester);
        expect(find.byKey(const ValueKey('tender-cash')), findsNothing);
        api.cashAvailable = true;
        await tester.tap(find.text('Check again'));
        await _frames(tester);
        expect(find.byKey(const ValueKey('tender-cash')), findsOneWidget);
        expect(find.byKey(const ValueKey('tender-momo')), findsNothing);
        expect(find.byKey(const ValueKey('tender-azaman')), findsNothing);
      },
    );
    for (final known in [true, false]) {
      testWidgets(
        'cash total and exact cash respect tax availability: $known',
        (tester) async {
          final api = _Stores()
            ..rules = known
                ? [
                    {'type': 'PERCENTAGE', 'value': '2.5'},
                  ]
                : null;
          await pump(tester, api, section(_access('west')));
          await tester.tap(find.byKey(const ValueKey('till-tile-p-west')));
          await tester.pump();
          await tester.tap(find.byKey(const ValueKey('till-charge')));
          await _frames(tester);
          await tester.tap(find.byKey(const ValueKey('tender-cash')));
          await _frames(tester);
          expect(
            tester
                .widget<Text>(find.byKey(const ValueKey('tender-total')))
                .data,
            ghsText(known ? 2050 : 2000),
          );
          expect(
            find.byKey(const ValueKey('cash-chip-Exact')),
            known ? findsOneWidget : findsNothing,
          );
          await tester.enterText(
            find.byKey(const ValueKey('cash-given')),
            '30.001',
          );
          await tester.tap(find.byKey(const ValueKey('cash-confirm')));
          await tester.pump();
          expect(
            api.staff.where((c) => c.path.endsWith('/pos/order')),
            isEmpty,
          );
        },
      );
    }
    testWidgets('stock and pickups reload for the new store', (tester) async {
      final api = _Stores();
      await pump(tester, api, section(_access('east', {'retail.view'})));
      expect(find.text('Low east'), findsOneWidget);
      expect(find.byKey(const ValueKey('stock-seg-count')), findsNothing);
      await pump(tester, api, section(_access('west', {'retail.view'})));
      expect(find.text('Low east'), findsNothing);
      expect(find.text('Low west'), findsOneWidget);

      // The new job has no stock right: its own view opens instead.
      api.calls.clear();
      await pump(tester, api, section(_access('north', {'orders.view'})));
      expect(find.byKey(const ValueKey('stock-seg-low')), findsNothing);
      expect(find.byKey(const ValueKey('pickup-o-north')), findsOneWidget);
      await pump(tester, api, section(_access('south', {'orders.view'})));
      expect(find.byKey(const ValueKey('pickup-o-north')), findsNothing);
      expect(find.byKey(const ValueKey('pickup-o-south')), findsOneWidget);
      expect(
        api.staff.map((c) => c.store),
        everyElement(isIn(['north', 'south'])),
      );
    });
  });
}
