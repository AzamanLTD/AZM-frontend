// Shop stage 4, app side: pickup or delivery in the cart with saved
// addresses, the order steps and pickup code the customer sees, and the
// staff orders screen (steps, hand over with the code, a buzz on new
// orders).
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:azaman/providers/auth_provider.dart';
import 'support/pickup_staff.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:azaman/router/route_registry.dart';

import 'package:azaman/marketplace/shop/shop_fulfilment.dart';
import 'package:azaman/marketplace/shop/chat_fulfilment.dart';
import 'package:azaman/marketplace/shop/shop_order_screen.dart';
import 'package:azaman/marketplace/shop/shop_staff_orders_screen.dart';
import 'package:azaman/providers/cart_provider.dart';
import 'package:azaman/screens/marketplace/cart_screen.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/services/socket_service.dart';
import 'package:azaman/storefront/providers/storefront_provider.dart';
import 'package:azaman/storefront/services/storefront_service.dart';
import 'package:azaman/utils/az_money.dart';

import 'support/money_access_test_support.dart';

Map<String, dynamic> _orderJson({
  String id = 'o-1',
  String? stage,
  String fulfilment = 'PICKUP',
  String payment = 'PAID',
  List<String> nextStages = const ['ACCEPTED'],
  bool canHandOver = true,
  String? code,
}) => {
  'id': id,
  'orderRef': 'ORD-${id.toUpperCase()}',
  'status': 'PAID',
  'payment': payment,
  'fulfilment': fulfilment,
  'stage': stage,
  'steps': [
    {'stage': 'PLACED', 'done': true},
    {'stage': 'ACCEPTED', 'done': stage != null},
    {'stage': 'PACKED', 'done': stage == 'PACKED' || stage == 'READY'},
    {
      'stage': fulfilment == 'DELIVERY' ? 'OUT_FOR_DELIVERY' : 'READY',
      'done': stage == 'READY',
    },
    {'stage': 'HANDED_OVER', 'done': false},
  ],
  'nextStages': nextStages,
  'canHandOver': canHandOver,
  'items': [
    {'name': 'Galaxy A15', 'quantity': 1},
    {'name': 'Phone case', 'quantity': 2},
  ],
  'currency': 'GHS',
  'amount': '2450.00',
  'customer': {'id': 7, 'displayName': 'Ama'},
  'store': {'id': 'bp-1', 'name': 'Osu Phones'},
  if (fulfilment == 'DELIVERY')
    'deliveryAddress': {
      'line1': '12 Oxford St',
      'area': 'Osu',
      'city': 'Accra',
      'landmark': 'Opposite the bank',
    },
  if (code != null) 'pickupCode': code,
  if (code != null) 'pickupQr': 'azaman-pickup:v1:$id:$code',
};

class _FakeApi extends ShopFulfilmentApi {
  _FakeApi({
    this.orders = const [],
    this.addressList = const [],
    this.options = const ShopFulfilmentOptions(),
  }) : super(ApiClient());

  List<ShopOrderView> orders;
  final List<SavedAddress> addressList;
  ShopFulfilmentOptions options;
  final String rightCode = '246810';
  final moves = <String>[];
  final handovers = <Map<String, Object?>>[];
  Future<ShopOrderView> Function(ShopOrderView)? onHandover;
  Map<String, dynamic> mine = _orderJson(code: '246810');
  int myOrderReads = 0;
  final newCodeCalls = <String>[];
  bool failNewCode = false;
  Map<String, dynamic>? afterRenewal;

  @override
  Future<ShopOrderView> newPickupCode(String orderId) async {
    newCodeCalls.add(orderId);
    if (failNewCode) {
      throw ApiException(message: 'No', statusCode: 409, code: 'ORDER_CLOSED');
    }
    final reply = _orderJson(code: '135790');
    mine = afterRenewal ?? reply;
    return ShopOrderView.fromJson(reply);
  }

  @override
  Future<List<SavedAddress>> addresses() async => addressList;

  @override
  Future<ShopFulfilmentOptions> storeOptions(String businessProfileId) async =>
      options;

  @override
  Future<ShopOrderView> myOrder(String orderId) async {
    myOrderReads++;
    return ShopOrderView.fromJson(mine);
  }

  @override
  Future<List<ShopOrderView>> staffOrders({bool done = false}) async => orders;

  @override
  Future<ShopOrderView> moveStage(
    String orderId,
    String stage, {
    ShopCourier? expectedCourier,
    DeliveryFee? reviewedFee,
  }) async {
    moves.add('$orderId:$stage');
    return orders.firstWhere((o) => o.id == orderId);
  }

  @override
  Future<ShopOrderView> handOver({
    String? orderId,
    required String code,
    bool collected = false,
  }) async {
    handovers.add({'orderId': orderId, 'code': code, 'collected': collected});
    final order = orders.firstWhere(
      (o) => o.id == (orderId ?? readPickupInput(code)?.orderId),
    );
    if (onHandover != null) return onHandover!(order);
    final digits = code.startsWith('azaman-pickup')
        ? code.substring(code.lastIndexOf(':') + 1)
        : code;
    if (digits != rightCode) {
      throw ApiException(
        message: 'Wrong code',
        statusCode: 403,
        code: 'PICKUP_CODE_MISMATCH',
      );
    }
    if (order.payment == 'AT_STORE' && !collected) {
      throw ApiException(
        message: 'Take payment',
        statusCode: 409,
        code: 'PAYMENT_NOT_COLLECTED',
      );
    }
    return ShopOrderView.fromJson(
      _orderJson(
        id: order.id,
        stage: 'HANDED_OVER',
        fulfilment: order.fulfilment,
        payment: order.payment,
        canHandOver: false,
        nextStages: const [],
      ),
    );
  }
}

ShopOrderView _view(Map<String, dynamic> json) => ShopOrderView.fromJson(json);

Future<void> _frames(WidgetTester tester, [int n = 8]) async {
  for (var i = 0; i < n; i++) {
    await tester.pump(const Duration(milliseconds: 60));
  }
}

void main() {
  group('reading', () {
    test('a typed code, a spaced code and a QR are read; junk is not', () {
      expect(readPickupInput('246810')?.text, '246810');
      expect(readPickupInput(' 246 810 ')?.text, '246810');
      final qr = readPickupInput('azaman-pickup:v1:o-1:246810');
      expect(qr?.orderId, 'o-1');
      expect(readPickupInput('12345'), isNull);
      expect(readPickupInput('azaman-pickup:v1:'), isNull);
      expect(readPickupInput('azaman-pickup:v1:246810'), isNull);
      expect(readPickupInput('azaman-pickup:v1:o-1:12ab56'), isNull);
    });

    test('money is cedis through the shared formatter, or nothing', () {
      expect(_view(_orderJson()).moneyLabel, AzMoney.ghsExact('2450.00'));
      final usdc = {..._orderJson(), 'currency': 'USDC'};
      expect(_view(usdc).moneyLabel, isNull);
    });
  });

  group('customer order', () {
    Future<_FakeApi> pumpOrder(WidgetTester tester, _FakeApi api) async {
      await tester.binding.setSurfaceSize(const Size(400, 1100));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
        ProviderScope(
          overrides: [shopFulfilmentApiProvider.overrideWithValue(api)],
          child: const MaterialApp(home: ShopOrderScreen(orderId: 'o-1')),
        ),
      );
      await _frames(tester);
      return api;
    }

    testWidgets('shows the step, the QR and the code while open', (
      tester,
    ) async {
      await pumpOrder(tester, _FakeApi());
      expect(find.byKey(const ValueKey('shop-order-stage')), findsOneWidget);
      expect(find.text('Placed'), findsWidgets);
      expect(find.byKey(const ValueKey('shop-order-qr')), findsOneWidget);
      expect(find.text('246 810'), findsOneWidget);
      expect(
        find.text('Show this at the counter to collect your order.'),
        findsOneWidget,
      );
      expect(find.text(AzMoney.ghsExact('2450.00')!), findsOneWidget);
    });

    testWidgets('follows the order live and drops the code once handed over', (
      tester,
    ) async {
      final api = await pumpOrder(tester, _FakeApi());
      final before = api.myOrderReads;
      api.mine = {
        ..._orderJson(stage: 'HANDED_OVER'),
        'pickupCode': null,
        'pickupQr': null,
      };
      SocketService.instance.dispatchTestEvent('shop_order_updated', {
        'orderId': 'o-1',
        'stage': 'HANDED_OVER',
      });
      await _frames(tester);
      expect(api.myOrderReads, greaterThan(before));
      expect(find.text('Handed over'), findsWidgets);
      expect(find.byKey(const ValueKey('shop-order-qr')), findsNothing);
    });

    testWidgets('a missed delivery handover is reconciled on resume', (
      tester,
    ) async {
      final api = _FakeApi()
        ..mine = _orderJson(fulfilment: 'DELIVERY', code: '246810');
      await pumpOrder(tester, api);
      expect(find.text('246 810'), findsOneWidget);
      final before = api.myOrderReads;
      // A malformed old code in a final response must never be displayed.
      api.mine = _orderJson(
        fulfilment: 'DELIVERY',
        stage: 'HANDED_OVER',
        code: '246810',
      );
      for (final state in [
        AppLifecycleState.inactive,
        AppLifecycleState.hidden,
        AppLifecycleState.paused,
        AppLifecycleState.hidden,
        AppLifecycleState.inactive,
        AppLifecycleState.resumed,
      ]) {
        tester.binding.handleAppLifecycleStateChanged(state);
      }
      await _frames(tester);
      expect(api.myOrderReads, greaterThan(before));
      expect(find.text('Handed over'), findsWidgets);
      expect(find.text('246 810'), findsNothing);
      expect(find.byKey(const ValueKey('shop-order-qr')), findsNothing);
    });

    testWidgets('a different order cannot replace the chosen delivery', (
      tester,
    ) async {
      final api = _FakeApi()
        ..mine = _orderJson(id: 'o-2', fulfilment: 'DELIVERY', code: '246810');
      await pumpOrder(tester, api);
      expect(find.text('This order did not load.'), findsOneWidget);
      expect(find.text('246 810'), findsNothing);
      expect(find.text('12 Oxford St, Osu, Accra'), findsNothing);
    });

    for (final field in [
      {'status': 'CANCELLED'},
      {'status': 'COMPLETED'},
      {'status': 'AWAITING_PAYMENT', 'awaitingShop': true},
      {'pickupQr': 'azaman-pickup:v1:o-2:246810'},
      {'pickupQr': 'azaman-pickup:v1:o-1:246811'},
    ]) {
      testWidgets('delivery never shows a stale or mismatched code $field', (
        tester,
      ) async {
        final api = _FakeApi()
          ..mine = {
            ..._orderJson(fulfilment: 'DELIVERY', code: '246810'),
            ...field,
          };
        await pumpOrder(tester, api);
        expect(find.text('246 810'), findsNothing);
        expect(find.byKey(const ValueKey('shop-order-qr')), findsNothing);
      });
    }

    testWidgets('a handover during renewal cannot announce a new code', (
      tester,
    ) async {
      final api = _FakeApi()..afterRenewal = _orderJson(stage: 'HANDED_OVER');
      await pumpOrder(tester, api);
      await tester.tap(find.byKey(const ValueKey('shop-order-new-code')));
      await _frames(tester);
      expect(api.newCodeCalls, ['o-1']);
      expect(find.text('Your new code is ready.'), findsNothing);
      expect(
        find.text('The order changed. Check the latest details.'),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey('shop-order-qr')), findsNothing);
    });

    testWidgets('locked after wrong codes: no QR, and a new code opens it', (
      tester,
    ) async {
      final api = _FakeApi()
        ..mine = {..._orderJson(code: '246810'), 'pickupLocked': true};
      await pumpOrder(tester, api);
      expect(find.byKey(const ValueKey('shop-order-locked')), findsOneWidget);
      expect(find.byKey(const ValueKey('shop-order-qr')), findsNothing);
      expect(find.text('246 810'), findsNothing);

      await tester.tap(find.byKey(const ValueKey('shop-order-new-code')));
      await _frames(tester);
      expect(api.newCodeCalls, ['o-1']);
      expect(find.text('Your new code is ready.'), findsOneWidget);
      expect(find.byKey(const ValueKey('shop-order-locked')), findsNothing);
      expect(find.byKey(const ValueKey('shop-order-qr')), findsOneWidget);
      expect(find.text('135 790'), findsOneWidget);
    });

    testWidgets('an open code can be replaced too; a failure says so', (
      tester,
    ) async {
      final api = _FakeApi()..failNewCode = true;
      await pumpOrder(tester, api);
      expect(find.byKey(const ValueKey('shop-order-new-code')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('shop-order-new-code')));
      await _frames(tester);
      expect(api.newCodeCalls, ['o-1']);
      expect(
        find.text('A new code could not be made. Try again.'),
        findsOneWidget,
      );
      expect(find.text('246 810'), findsOneWidget);
    });

    test('staff are told a locked order needs a new code', () {
      expect(
        handoverRefusal(
          ApiException(message: 'x', statusCode: 423, code: 'PICKUP_LOCKED'),
        ),
        'Too many wrong codes. Ask the customer to get a new code in the app.',
      );
      expect(
        ShopOrderView.fromJson({
          ..._orderJson(),
          'pickupLocked': true,
        }).pickupLocked,
        isTrue,
      );
      expect(ShopOrderView.fromJson(_orderJson()).pickupLocked, isFalse);
    });

    testWidgets('a delivery shows where it goes', (tester) async {
      final api = _FakeApi()
        ..mine = _orderJson(fulfilment: 'DELIVERY', code: '246810');
      await pumpOrder(tester, api);
      expect(find.text('12 Oxford St, Osu, Accra'), findsOneWidget);
      expect(
        find.text('Show this to the rider when your order arrives.'),
        findsOneWidget,
      );
    });
  });

  group('staff orders', () {
    Future<_FakeApi> pumpStaff(
      WidgetTester tester,
      _FakeApi api, {
      bool canWork = true,
      PickupStaff? staff,
      Future<String?> Function(BuildContext)? scanner,
    }) async {
      await tester.binding.setSurfaceSize(const Size(400, 1600));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            shopFulfilmentApiProvider.overrideWithValue(api),
            if (canWork)
              authProvider.overrideWith((_) => staff ?? PickupStaff()),
          ],
          child: MaterialApp(
            home: ShopStaffOrdersScreen(
              canWork: canWork,
              storeName: 'Osu Phones',
              scanner: scanner,
              poll: Duration.zero,
            ),
          ),
        ),
      );
      await _frames(tester);
      return api;
    }

    List<ShopOrderView> board() => [
      _view(_orderJson(id: 'a1', canHandOver: false)),
      _view(
        _orderJson(
          id: 'b2',
          stage: 'PACKED',
          nextStages: const ['READY'],
          payment: 'AT_STORE',
        ),
      ),
      _view(
        _orderJson(
          id: 'c3',
          stage: 'READY',
          nextStages: const [],
          fulfilment: 'PICKUP',
        ),
      ),
    ];

    testWidgets(
      'a packed delivery shows its selected service or asks for review',
      (tester) async {
        final api = await pumpStaff(
          tester,
          _FakeApi(
            orders: [
              _view(
                _orderJson(
                  id: 'a1',
                  stage: 'PACKED',
                  fulfilment: 'DELIVERY',
                  nextStages: ['OUT_FOR_DELIVERY'],
                ),
              ),
              _view({
                ..._orderJson(
                  id: 'b2',
                  stage: 'PACKED',
                  fulfilment: 'DELIVERY',
                  nextStages: ['OUT_FOR_DELIVERY'],
                ),
                'courier': {'kind': 'COURIER', 'name': 'East Express'},
              }),
            ],
          ),
        );
        expect(find.text('Review delivery'), findsOneWidget);
        expect(find.textContaining('East Express'), findsOneWidget);
        expect(api.moves, isEmpty);
      },
    );

    testWidgets('lanes, joins the orders room, moves one step', (tester) async {
      final api = await pumpStaff(tester, _FakeApi(orders: board()));
      expect(SocketService.instance.businessOrdersJoinedForTesting, isTrue);
      expect(find.text('1 new order'), findsOneWidget);
      expect(find.byKey(const ValueKey('shop-lane-NEW')), findsOneWidget);
      expect(find.byKey(const ValueKey('shop-lane-PACKED')), findsOneWidget);
      expect(find.byKey(const ValueKey('shop-lane-WAITING')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('shop-order-next-a1')));
      await _frames(tester);
      expect(api.moves, ['a1:ACCEPTED']);

      await tester.pumpWidget(const SizedBox());
      expect(SocketService.instance.businessOrdersJoinedForTesting, isFalse);
    });

    testWidgets('hand over: wrong code refused, then the right one', (
      tester,
    ) async {
      final api = await pumpStaff(tester, _FakeApi(orders: board()));
      await tester.tap(find.byKey(const ValueKey('shop-order-handover-c3')));
      await _frames(tester);
      await tester.enterText(
        find.byKey(const ValueKey('handover-code')),
        '111111',
      );
      await tester.tap(find.byKey(const ValueKey('handover-confirm')));
      await _frames(tester);
      expect(
        find.text(
          'That code does not match this order. Ask the customer to show it again.',
        ),
        findsOneWidget,
      );
      expect(
        tester
            .widget<TextField>(find.byKey(const ValueKey('handover-code')))
            .controller!
            .text,
        isEmpty,
      );
      await tester.enterText(
        find.byKey(const ValueKey('handover-code')),
        '246810',
      );
      await tester.tap(find.byKey(const ValueKey('handover-confirm')));
      await _frames(tester);
      expect(api.handovers.last, {
        'orderId': 'c3',
        'code': '246810',
        'collected': false,
      });
      expect(find.text('ORD-C3 handed over'), findsOneWidget);
    });

    final submit = find.byKey(const ValueKey('handover-confirm'));
    final codeField = find.byKey(const ValueKey('handover-code'));
    final review = find.byKey(const ValueKey('handover-recheck'));
    final handover = find.byKey(const ValueKey('shop-order-handover-c3'));
    final scan = find.byKey(const ValueKey('shop-orders-scan'));

    testWidgets(
      'a locked order stays visible but no button or QR bypasses the lock',
      (tester) async {
        final api = await pumpStaff(
          tester,
          _FakeApi(
            orders: [
              _view({
                ..._orderJson(id: 'c3', stage: 'READY', nextStages: []),
                'pickupLocked': true,
              }),
            ],
          ),
          scanner: (_) async => 'azaman-pickup:v1:c3:246810',
        );
        expect(handover, findsNothing);
        expect(find.text(pickupLockedHint), findsOneWidget);
        await tester.tap(scan);
        await _frames(tester);
        expect(codeField, findsNothing);
        expect(api.handovers, isEmpty);
      },
    );

    testWidgets('a QR absent from open orders cannot be submitted blind', (
      tester,
    ) async {
      final api = await pumpStaff(
        tester,
        _FakeApi(orders: board()),
        scanner: (_) async => 'azaman-pickup:v1:other:246810',
      );
      await tester.tap(scan);
      await _frames(tester);
      expect(codeField, findsNothing);
      expect(api.handovers, isEmpty);
    });

    for (final issue in [
      'PICKUP_LOCKED',
      'ORDER_CHANGED',
      'lost reply',
      'partial reply',
    ]) {
      testWidgets('$issue requires a fresh review without a second handover', (
        tester,
      ) async {
        final api = await pumpStaff(tester, _FakeApi(orders: board()));
        api.onHandover = (order) async {
          if (issue == 'lost reply') throw TimeoutException('No confirmation');
          if (issue == 'partial reply') return order;
          throw ApiException(
            message: 'Rejected',
            statusCode: issue == 'PICKUP_LOCKED' ? 423 : 409,
            code: issue,
          );
        };
        await tester.tap(handover);
        await _frames(tester);
        await tester.enterText(codeField, '246810');
        final stale = tester.widget<FilledButton>(submit).onPressed!;
        stale();
        stale();
        await _frames(tester);
        expect(codeField, findsNothing);
        expect(submit, findsNothing);
        expect(review, findsOneWidget);
        expect(find.text('ORD-C3 handed over'), findsNothing);
        if (issue == 'PICKUP_LOCKED') {
          expect(find.text(pickupLockedHint), findsOneWidget);
        } else {
          expect(
            find.textContaining('Do not charge or release twice'),
            findsOneWidget,
          );
        }
        stale();
        api.orders = [];
        await tester.tap(review);
        await _frames(tester);
        expect(handover, findsNothing);
        expect(api.handovers, hasLength(1));
      });
    }

    testWidgets(
      'a different worker cannot reuse a code after opening the sheet',
      (tester) async {
        final staff = PickupStaff();
        final api = await pumpStaff(
          tester,
          _FakeApi(orders: board()),
          staff: staff,
        );
        await tester.tap(handover);
        await _frames(tester);
        await tester.enterText(codeField, '246810');
        final stale = tester.widget<FilledButton>(submit).onPressed!;
        staff.select('8');
        staff.select('7');
        stale();
        await _frames(tester);
        expect(codeField, findsNothing);
        expect(api.handovers, isEmpty);
      },
    );

    testWidgets('an unconfirmed session cannot open the code field', (
      tester,
    ) async {
      final api = await pumpStaff(
        tester,
        _FakeApi(orders: board()),
        staff: PickupStaff()..sessionUnconfirmed = true,
      );
      await tester.tap(handover);
      await _frames(tester);
      expect(codeField, findsNothing);
      expect(api.handovers, isEmpty);
    });

    testWidgets('a wrong code does not prompt staff to collect twice', (
      tester,
    ) async {
      final api = await pumpStaff(tester, _FakeApi(orders: board()));
      await tester.tap(find.byKey(const ValueKey('shop-order-handover-b2')));
      await _frames(tester);
      final collected = find.byKey(const ValueKey('handover-collected'));
      await tester.tap(collected);
      await tester.enterText(codeField, '111111');
      await tester.tap(submit);
      await _frames(tester);
      expect(tester.widget<CheckboxListTile>(collected).value, isTrue);
      expect(tester.widget<TextField>(codeField).controller!.text, isEmpty);
      expect(api.handovers.single['collected'], isTrue);
    });

    testWidgets('paid at the store: the payment must be ticked', (
      tester,
    ) async {
      final api = await pumpStaff(tester, _FakeApi(orders: board()));
      await tester.tap(find.byKey(const ValueKey('shop-order-handover-b2')));
      await _frames(tester);
      await tester.enterText(
        find.byKey(const ValueKey('handover-code')),
        '246810',
      );
      await tester.tap(find.byKey(const ValueKey('handover-confirm')));
      await _frames(tester);
      expect(find.byKey(const ValueKey('handover-error')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('handover-collected')));
      await tester.tap(find.byKey(const ValueKey('handover-confirm')));
      await _frames(tester);
      expect(api.handovers.last['collected'], isTrue);
    });

    testWidgets('a scanned QR opens the order it names, filled in', (
      tester,
    ) async {
      final api = await pumpStaff(
        tester,
        _FakeApi(orders: board()),
        scanner: (_) async => 'azaman-pickup:v1:c3:246810',
      );
      await tester.tap(find.byKey(const ValueKey('shop-orders-scan')));
      await _frames(tester);
      expect(find.text('Hand over ORD-C3'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('handover-confirm')));
      await _frames(tester);
      expect(api.handovers.last['code'], 'azaman-pickup:v1:c3:246810');
    });

    testWidgets('a new order buzzes: a note and a highlight', (tester) async {
      await pumpStaff(tester, _FakeApi(orders: board()));
      SocketService.instance.dispatchTestEvent('shop_order_new', {
        'orderId': 'a1',
        'orderRef': 'ORD-A1',
      });
      await _frames(tester);
      expect(find.text('New order ORD-A1'), findsOneWidget);
      expect(find.byKey(const ValueKey('shop-order-fresh')), findsOneWidget);
      await tester.pump(const Duration(seconds: 21));
      await _frames(tester);
      expect(find.byKey(const ValueKey('shop-order-fresh')), findsNothing);
    });

    testWidgets('read-only staff see the steps and no buttons', (tester) async {
      await pumpStaff(tester, _FakeApi(orders: board()), canWork: false);
      expect(find.byKey(const ValueKey('shop-lane-NEW')), findsOneWidget);
      expect(find.byKey(const ValueKey('shop-order-next-a1')), findsNothing);
      expect(
        find.byKey(const ValueKey('shop-order-handover-c3')),
        findsNothing,
      );
      expect(find.byKey(const ValueKey('shop-orders-scan')), findsNothing);
    });
  });

  group('cart', () {
    Future<_RecordingStorefront> pumpCart(
      WidgetTester tester,
      _FakeApi api, {
      String? preset,
      String? notes,
      String? request,
    }) async {
      final svc = _RecordingStorefront();
      await tester.binding.setSurfaceSize(const Size(430, 1400));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            storefrontServiceProvider.overrideWithValue(svc),
            shopFulfilmentApiProvider.overrideWithValue(api),
            unlockedMoneyAccess(),
          ],
          child: const MaterialApp(home: CartScreen()),
        ),
      );
      final container = ProviderScope.containerOf(
        tester.element(find.byType(CartScreen)),
      );
      container
          .read(cartProvider.notifier)
          .addItem(
            businessProfileId: 'bp-1',
            businessName: 'Osu Phones',
            productId: 'p-1',
            name: 'Galaxy A15',
            unitPriceGhs: '2450.00',
            quantity: 1,
            experiencePreset: preset,
            notes: notes,
            request: request,
          );
      await _frames(tester);
      return svc;
    }

    testWidgets(
      'chat changes only its own open basket and never shares the address',
      (tester) async {
        final container = ProviderContainer(
          overrides: [shopFulfilmentApiProvider.overrideWithValue(_FakeApi())],
        );
        addTearDown(container.dispose);
        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: const MaterialApp(
              home: Scaffold(
                body: Column(
                  children: [
                    ChatFulfilment(businessId: 'bp-1'),
                    ChatFulfilment(businessId: 'other'),
                  ],
                ),
              ),
            ),
          ),
        );
        final cart = container.read(cartProvider.notifier);
        expect(find.text('Delivery'), findsNothing);
        cart.addItem(
          businessProfileId: 'bp-1',
          businessName: 'Market',
          productId: 'p1',
          name: 'Bag',
          quantity: 1,
          unitPriceGhs: '25.00',
        );
        await _frames(tester);
        expect(find.text('Delivery'), findsOneWidget);
        await tester.tap(find.text('Delivery'));
        await _frames(tester);
        expect(container.read(cartProvider).fulfilment, 'DELIVERY');
        cart.chooseFulfilment('other', 'PICKUP');
        expect(container.read(cartProvider).fulfilment, 'DELIVERY');
        expect(find.byType(TextField), findsNothing);
        cart.clearCart();
        await _frames(tester);
        expect(find.text('Delivery'), findsNothing);
        expect(container.read(cartProvider).selectedFulfilment, isNull);
      },
    );

    testWidgets(
      'chat opens its own basket and returns without sending an order',
      (tester) async {
        final container = ProviderContainer(
          overrides: [
            shopFulfilmentApiProvider.overrideWithValue(
              _FakeApi(options: const ShopFulfilmentOptions(pickup: false)),
            ),
          ],
        );
        addTearDown(container.dispose);
        final router = GoRouter(
          routes: [
            GoRoute(
              path: '/',
              builder: (_, _) => const Scaffold(
                body: Column(
                  children: [
                    ChatFulfilment(businessId: 'bp-1'),
                    ChatFulfilment(businessId: 'other'),
                  ],
                ),
              ),
            ),
            GoRoute(
              path: AzRoutes.cart,
              builder: (_, _) => const Scaffold(body: Text('Review order')),
            ),
          ],
        );
        addTearDown(router.dispose);
        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp.router(routerConfig: router),
          ),
        );
        final cart = container.read(cartProvider.notifier);
        cart.addItem(
          businessProfileId: 'bp-1',
          businessName: 'Market',
          productId: 'p1',
          name: 'Bag',
          quantity: 2,
          unitPriceGhs: '25.00',
        );
        await tester.pumpAndSettle();
        expect(find.text('Delivery only'), findsOneWidget);
        expect(find.text('Pickup'), findsNothing);
        final target = find.text('Basket (2)');
        expect(target, findsOneWidget);
        await tester.tap(target);
        await tester.pumpAndSettle();
        expect(find.text('Review order'), findsOneWidget);
        router.pop();
        await tester.pumpAndSettle();
        expect(target, findsOneWidget);
        expect(container.read(cartProvider).itemCount, 2);
        cart.clearCart();
        await tester.tap(target);
        await tester.pumpAndSettle();
        expect(find.text('Review order'), findsNothing);
        expect(target, findsNothing);
      },
    );

    Future<void> checkout(WidgetTester tester) async {
      final button = find.byKey(const ValueKey('cart-checkout'));
      await tester.ensureVisible(button);
      await tester.tap(button);
      await _frames(tester, 10);
    }

    testWidgets('pickup is the default and is sent', (tester) async {
      final svc = await pumpCart(tester, _FakeApi());
      expect(
        find.byKey(const ValueKey('cart-fulfilment-pickup')),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey('cart-directions')), findsNothing);
      await checkout(tester);
      expect(svc.sent.single, {'fulfilment': 'PICKUP', 'addressId': null});
    });

    testWidgets('delivery uses the default saved address, with directions', (
      tester,
    ) async {
      final svc = await pumpCart(
        tester,
        _FakeApi(
          addressList: const [
            SavedAddress(id: 'ad-1', line1: '3 Ring Rd', label: 'Work'),
            SavedAddress(
              id: 'ad-2',
              line1: '12 Oxford St',
              label: 'Home',
              isDefault: true,
            ),
          ],
        ),
      );
      final notice = find.textContaining('separate rider fee');
      expect(notice, findsNothing);
      await tester.tap(find.byKey(const ValueKey('cart-fulfilment-delivery')));
      await _frames(tester);
      expect(notice, findsOneWidget);
      expect(find.byKey(const ValueKey('cart-address-ad-2')), findsOneWidget);
      expect(find.byKey(const ValueKey('cart-directions')), findsOneWidget);
      await tester.enterText(
        find.byKey(const ValueKey('cart-directions')),
        '  Call at the gate  ',
      );
      await checkout(tester);
      expect(svc.sent.single, {
        'fulfilment': 'DELIVERY',
        'addressId': 'ad-2',
        'deliveryNotes': 'Call at the gate',
      });
    });

    testWidgets('switching to pickup keeps private directions off the order', (
      tester,
    ) async {
      final svc = await pumpCart(
        tester,
        _FakeApi(
          addressList: const [
            SavedAddress(id: 'ad-1', line1: '3 Ring Rd', isDefault: true),
          ],
        ),
      );
      await tester.tap(find.byKey(const ValueKey('cart-fulfilment-delivery')));
      await _frames(tester);
      await tester.enterText(
        find.byKey(const ValueKey('cart-directions')),
        'Use the side entrance',
      );
      final pickup = find.byKey(const ValueKey('cart-fulfilment-pickup'));
      await tester.ensureVisible(pickup);
      await tester.tap(pickup);
      await _frames(tester);
      expect(find.byKey(const ValueKey('cart-directions')), findsNothing);
      await checkout(tester);
      expect(svc.sent.single, {'fulfilment': 'PICKUP', 'addressId': null});
    });

    for (final request in [null, 'No pepper', 'Delivery']) {
      testWidgets('Eat pickup drops the menu hint and keeps request $request', (
        tester,
      ) async {
        final svc = await pumpCart(
          tester,
          _FakeApi(),
          preset: 'DINING_JOURNEY',
          notes: 'Delivery',
          request: request,
        );
        await tester.tap(find.byKey(const ValueKey('cart-fulfilment-pickup')));
        await _frames(tester);
        await checkout(tester);
        expect(svc.sent.single['fulfilment'], 'PICKUP');
        expect(svc.lines.single['notes'], request);
      });
    }

    testWidgets('delivery with no address is stopped before anything is sent', (
      tester,
    ) async {
      final svc = await pumpCart(tester, _FakeApi());
      await tester.tap(find.byKey(const ValueKey('cart-fulfilment-delivery')));
      await _frames(tester);
      expect(find.text('Add a delivery address'), findsOneWidget);
      await checkout(tester);
      expect(svc.sent, isEmpty);
      expect(find.text('Choose where to deliver.'), findsOneWidget);
    });

    testWidgets('a store that does not deliver offers pickup only', (
      tester,
    ) async {
      await pumpCart(
        tester,
        _FakeApi(options: const ShopFulfilmentOptions(delivery: false)),
      );
      expect(
        find.byKey(const ValueKey('cart-fulfilment-delivery')),
        findsNothing,
      );
      expect(
        find.byKey(const ValueKey('cart-fulfilment-pickup')),
        findsOneWidget,
      );
    });

    testWidgets(
      'a table-only change blocks checkout without changing the saved basket',
      (tester) async {
        final api = _FakeApi();
        final svc = await pumpCart(tester, api, preset: 'DINING_JOURNEY');
        final container = ProviderScope.containerOf(
          tester.element(find.byType(CartScreen)),
        );
        final checkoutButton = find.byKey(const ValueKey('cart-checkout'));
        final staleTap = tester.widget<FilledButton>(checkoutButton).onPressed!;
        api.options = ShopFulfilmentOptions.fromJson({
          'options': {'pickup': false, 'delivery': false},
        });
        container.invalidate(storeFulfilmentOptionsProvider('bp-1'));
        await _frames(tester);
        expect(
          find.byKey(const ValueKey('cart-fulfilment-pickup')),
          findsNothing,
        );
        expect(
          find.byKey(const ValueKey('cart-fulfilment-delivery')),
          findsNothing,
        );
        expect(find.byKey(const ValueKey('cart-directions')), findsNothing);
        expect(
          find.textContaining('Pickup and delivery are unavailable'),
          findsOneWidget,
        );
        expect(tester.widget<FilledButton>(checkoutButton).onPressed, isNull);
        staleTap();
        await _frames(tester);
        expect(svc.sent, isEmpty);
        expect(container.read(cartProvider).itemCount, 1);
        expect(container.read(cartProvider).selectedFulfilment, isNull);
        api.options = const ShopFulfilmentOptions(delivery: false);
        container.invalidate(storeFulfilmentOptionsProvider('bp-1'));
        await _frames(tester);
        await checkout(tester);
        expect(svc.sent.single['fulfilment'], 'PICKUP');
      },
    );

    // What is eaten at a table goes on the table's bill, never in the cart.
    testWidgets('food in the cart is picked up or delivered like the rest', (
      tester,
    ) async {
      final svc = await pumpCart(tester, _FakeApi(), preset: 'DINING_JOURNEY');
      expect(
        find.byKey(const ValueKey('cart-fulfilment-pickup')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('cart-fulfilment-delivery')),
        findsOneWidget,
      );
      await checkout(tester);
      expect(svc.sent.single, {'fulfilment': 'PICKUP', 'addressId': null});
    });
  });
}

/// Records what the cart sent, then refuses (nothing to pay in a test).
class _RecordingStorefront extends StorefrontService {
  final sent = <Map<String, String?>>[];
  final lines = <Map<String, dynamic>>[];

  @override
  Future<Map<String, dynamic>> checkoutCart({
    required String businessProfileId,
    required List<Map<String, dynamic>> items,
    String? customerNotes,
    String? deliveryNotes,
    String? operationType,
    FinancialOperationRef? ref,
    String? idempotencyKey,
    String paymentMode = 'DIRECT',
    String? currency,
    String? fulfilment,
    String? addressId,
  }) async {
    lines.addAll(items);
    sent.add({
      'fulfilment': fulfilment,
      'addressId': addressId,
      'deliveryNotes': ?deliveryNotes,
    });
    throw ApiException(
      message: 'Stopped in the test.',
      statusCode: 400,
      code: 'TEST_STOP',
    );
  }
}
