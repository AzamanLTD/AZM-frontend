// A shop's stock on the phone: ordering what runs low, a delivery that came
// whole or short, who it was bought from, and counting the shelves.

import 'package:azaman/business_stock/count_screen.dart';
import 'package:azaman/business_stock/order_screen.dart';
import 'package:azaman/business_stock/stock_data.dart';
import 'package:azaman/business_stock/stock_screen.dart';
import 'package:azaman/business_stock/suppliers_screen.dart';
import 'package:azaman/work/duty_handovers.dart';
import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/visual/az_light.dart' show azClockProvider;
import '../support/chat_server_fake.dart' show SignedInMember;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/business_page_harness.dart';

/// A Friday, at noon in Ghana.
final _now = DateTime.utc(2026, 12, 25, 12);

const _makola = {'id': 's1', 'name': 'Makola Traders', 'phone': '0244 000 111'};

Json _line(
  String id,
  String good,
  String name,
  int n, {
  Json more = const {},
}) => {
  'id': id,
  'productId': good,
  'productName': name,
  'quantity': n,
  'unitsPerPack': null,
  'unitCostGhs': '10',
  'receivedQty': 0,
  ...more,
};

Json _order(String id, List<Json> items, {Json more = const {}}) => {
  'id': id,
  'poNumber': 'PO-0000$id',
  'status': 'SUBMITTED',
  'supplier': _makola,
  'totalCostGhs': '300.00',
  'createdAt': '2026-12-20T10:00:00.000Z',
  'expectedDate': '2026-12-24T12:00:00.000Z',
  'items': items,
  ...more,
};

Json _counted(String id, String name, int had, {int? counted, Json? more}) => {
  'id': id,
  'productId': 'g-$id',
  'name': name,
  'systemQty': had,
  'currentQty': had,
  'countedQty': counted,
  'stockState': 'SAME',
  'reservedQty': 0,
  ...?more,
};

class _Shop extends BusinessServer {
  _Shop({super.rights, super.owner});
  String? scan;
  Object? incomingUnits;

  @override
  String get kind => 'RETAIL';

  List<Json> low = [
    {'id': 'g-rice', 'name': 'Rice', 'stockQty': 2, 'imageUrls': <String>[]},
    {'id': 'g-oil', 'name': 'Oil', 'stockQty': 0, 'imageUrls': <String>[]},
  ];
  List<Json> orders = [
    _order('1', [
      _line('l1', 'g-rice', 'Rice', 5, more: {'unitsPerPack': 24}),
    ]),
  ];
  List<Json> suppliers = [_makola];
  List<Json> counts = [];
  final handoverReads = <String?>[];

  /// The next write happens, and its answer is lost on the way back.
  bool loseAnswer = false;
  Json receiptReply = {};
  Json supplierReply = {};
  Json expenseReply = {};

  Answer _duties(String? kind) {
    handoverReads.add(kind);
    return (200, {'success': true, 'offers': [], 'eligible': [], 'review': []});
  }

  @override
  Answer read(String path, Map<String, String> query) => switch (path) {
    '/duty-handovers' => _duties(query['kind']),
    '/retail/products/lookup' => (
      200,
      {'id': query['barcode'] == '00123' ? 'g' : 'other', 'name': 'Rice'},
    ),
    '/retail/low-stock' => (200, {'success': true, 'items': low}),
    '/retail/purchase-orders' => (
      200,
      {
        'success': true,
        'purchaseOrders': orders,
        if (incomingUnits != null) 'incomingUnits': incomingUnits,
      },
    ),
    '/retail/suppliers' => (200, {'success': true, 'suppliers': suppliers}),
    '/retail/stock-counts' => (200, {'success': true, 'stockCounts': counts}),
    '/business/products/manage' => (
      200,
      {
        'success': true,
        'products': [
          {'id': 'g-salt', 'name': 'Salt', 'counted': true, 'stockQty': 9},
        ],
        'counts': <String, int>{},
      },
    ),
    _ when path.startsWith('/business/products/manage/') => (
      200,
      {
        'success': true,
        'product': {
          'id': path.split('/').last,
          'name': 'Rice',
          'costPriceGhs': '8.50',
        },
      },
    ),
    _ => (404, {'success': false, 'message': 'No $path'}),
  };

  Answer _lost(Answer answer) {
    if (!loseAnswer) return answer;
    loseAnswer = false;
    return (502, {'success': false, 'message': 'Bad gateway'});
  }

  @override
  Answer act(String method, String path, Json body) {
    final parts = path.split('/');
    if (method == 'POST' && path == '/retail/purchase-orders') {
      final made = _order(
        '${orders.length + 1}',
        [
          for (final (i, item) in (body['items'] as List).indexed)
            {'id': 'n$i', 'receivedQty': 0, ...(item as Map).cast()},
        ],
        more: {'totalCostGhs': '204.00', 'expectedDate': body['expectedDate']},
      );
      orders = [made, ...orders];
      return _lost((200, {'success': true, 'purchaseOrder': made}));
    }
    if (method == 'PATCH' && path.startsWith('/retail/purchase-orders/')) {
      final at = orders.indexWhere((o) => o['id'] == parts.last);
      if (orders[at]['status'] == 'RECEIVED') {
        return (
          400,
          {'success': false, 'message': 'Purchase order already received.'},
        );
      }
      final came = body['came'] as Map? ?? const {};
      orders[at] = {
        ...orders[at],
        'status': body['status'],
        if (body['status'] == 'RECEIVED')
          'items': [
            for (final item in orders[at]['items'] as List<Json>)
              {...item, 'receivedQty': came[item['id']] ?? item['quantity']},
          ],
        ...receiptReply,
      };
      return _lost((200, {'success': true, 'purchaseOrder': orders[at]}));
    }
    if (path == '/finance/spending') {
      return (
        201,
        {
          'success': true,
          'expense': {
            'id': 'e1',
            'at': _now.toIso8601String(),
            'name': 'Goods and supplies',
            'amountGhs': body['amountGhs'],
            ...expenseReply,
          },
        },
      );
    }
    if (method == 'POST' && path == '/retail/suppliers') {
      final made = {'id': 's${suppliers.length + 1}', ...body};
      suppliers = [...suppliers, made];
      return (200, {'success': true, 'supplier': made});
    }
    if (path.startsWith('/retail/suppliers/')) {
      final at = suppliers.indexWhere((s) => s['id'] == parts.last);
      if (method == 'DELETE') {
        suppliers = [...suppliers]..removeAt(at);
        return (200, {'success': true});
      }
      suppliers = [...suppliers]..[at] = {...suppliers[at], ...body};
      return (
        200,
        {
          'success': true,
          'supplier': {...suppliers[at], ...supplierReply},
        },
      );
    }
    if (method == 'POST' && path == '/retail/stock-counts') {
      final made = {
        'id': 'c1',
        'countNumber': 'SC-1',
        'status': 'OPEN',
        'items': started,
      };
      counts = [made, ...counts];
      return (200, {'success': true, 'stockCount': made});
    }
    if (path.endsWith('/reconcile')) {
      counts = [
        {...counts.first, 'status': 'RECONCILED'},
      ];
      return _lost((200, {'success': true, 'stockCount': counts.first}));
    }
    if (path.contains('/items/')) {
      final items = counts.first['items'] as List<Json>;
      final at = items.indexWhere((i) => i['id'] == parts.last);
      items[at] = {
        ...items[at],
        'countedQty': body['countedQty'],
        if (body['systemQty'] != null) 'systemQty': body['systemQty'],
        'stockState': 'SAME',
      };
      return _lost((200, {'success': true, 'item': items[at]}));
    }
    return (404, {'success': false, 'message': 'No $path'});
  }

  List<Json> started = [
    _counted('a', 'Rice', 12),
    _counted('b', 'Oil', 6, more: {'reservedQty': 2}),
  ];
}

Future<void> _show(WidgetTester tester, _Shop server, Widget page) => showPage(
  tester,
  server,
  page,
  more: [
    azClockProvider.overrideWithValue(() => _now),
    receivingScannerProvider.overrideWithValue((_) async => server.scan),
  ],
);

String _textOf(WidgetTester tester, String key) =>
    tester.widget<Text>(byKey(key)).data!;

void main() {
  testWidgets(
    'older open counts stay reachable without creating another count',
    (tester) async {
      final server = _Shop()
        ..counts = [
          for (final status in ['OPEN', 'COUNTED', 'RECONCILED', 'UNKNOWN'])
            {
              'id': status,
              'countNumber': 'SC-$status',
              'status': status,
              'items': [_counted('a', 'Rice', 12)],
            },
        ];
      await showPage(
        tester,
        server,
        const StockScreen(businessId: 'biz'),
        more: [authProvider.overrideWith((_) => SignedInMember())],
      );
      expect(byKey('stock-count-OPEN'), findsOneWidget);
      expect(byKey('stock-count-RECONCILED'), findsNothing);
      expect(byKey('stock-count-UNKNOWN'), findsNothing);
      await tapKey(tester, 'stock-count-COUNTED');
      expect(
        tester.widget<DutyHandovers>(find.byType(DutyHandovers)).jobId,
        'COUNTED',
      );
      expect(server.said, isEmpty);
    },
  );

  for (final manage in [false, true]) {
    testWidgets('open count handovers require retail.manage ($manage)', (
      tester,
    ) async {
      final server =
          _Shop(
              owner: false,
              rights: ['retail.view', if (manage) 'retail.manage'],
            )
            ..counts = [
              {
                'id': 'c1',
                'countNumber': 'SC-1',
                'status': 'OPEN',
                'items': [_counted('a', 'Rice', 12)],
              },
            ];
      await showPage(
        tester,
        server,
        const CountScreen(businessId: 'biz', countId: 'c1'),
        more: [authProvider.overrideWith((_) => SignedInMember())],
      );
      expect(server.handoverReads, manage ? ['STOCK'] : isEmpty);
      final handovers = find.byType(DutyHandovers);
      if (!manage) {
        expect(handovers, findsNothing);
        return;
      }
      final duty = tester.widget<DutyHandovers>(handovers);
      expect(duty.businessId, 'biz');
      expect(duty.jobId, 'c1');
      expect(duty.kind, 'STOCK');
      server.counts.single['status'] = 'RECONCILED';
      duty.onChanged();
      await settle(tester);
      expect(handovers, findsNothing);
      expect(byKey('count-next'), findsNothing);
      expect(server.said, isEmpty);
    });
  }

  group('the page', () {
    testWidgets('says what runs low, the emptiest first, and what comes', (
      tester,
    ) async {
      await _show(tester, _Shop(), const StockScreen(businessId: 'biz'));
      expect(_textOf(tester, 'stock-low'), '2 running low');
      expect(_textOf(tester, 'stock-coming'), '1 order on the way');
      expect(find.text('None left'), findsOneWidget);
      expect(
        tester.getTopLeft(byKey('low-g-oil')).dy,
        lessThan(tester.getTopLeft(byKey('low-g-rice')).dy),
      );
      // Nobody orders the same rice twice.
      expect(find.text('120 on the way'), findsOneWidget);
      expect(
        find.text('1 product · Late: expected Thu 24 Dec'),
        findsOneWidget,
      );
    });

    testWidgets(
      'available excludes reserved and incoming packs reduce the replenishment gap',
      (tester) async {
        final server = _Shop()
          ..low = [
            {
              'id': 'g-rice',
              'name': 'Rice',
              'stockQty': 2,
              'reservedQty': 5,
              'lowStockThreshold': 125,
            },
            {
              'id': 'g-oil',
              'name': 'Oil',
              'stockQty': null,
              'reservedQty': null,
              'lowStockThreshold': 10,
            },
          ];
        await _show(tester, server, const StockScreen(businessId: 'biz'));
        expect(find.text('2 left'), findsOneWidget);
        expect(
          find.text(
            '5 set aside · 120 on the way · 4 units to clear low stock',
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(of: byKey('low-g-oil'), matching: find.text('—')),
          findsOneWidget,
        );
        expect(find.text('None left'), findsNothing);
      },
    );

    testWidgets('who may only look sees no button', (tester) async {
      await _show(
        tester,
        _Shop(owner: false, rights: ['retail.view']),
        const StockScreen(businessId: 'biz'),
      );
      expect(byKey('stock-low'), findsOneWidget);
      expect(byKey('stock-order'), findsNothing);
      expect(byKey('stock-count'), findsNothing);
    });

    testWidgets('fits a small phone with large letters', (tester) async {
      await showPage(
        tester,
        _Shop(),
        const StockScreen(businessId: 'biz'),
        text: 2,
        size: const Size(320, 640),
        more: [azClockProvider.overrideWithValue(() => _now)],
      );
      expect(tester.takeException(), isNull);
      expect(byKey('stock-low'), findsOneWidget);
    });
  });

  group('ordering', () {
    testWidgets(
      'a reorder suggestion is optional and rounds up to whole packs',
      (tester) async {
        final server = _Shop();
        server.low[0]['lowStockThreshold'] = 125;
        await _show(tester, server, const StockScreen(businessId: 'biz'));
        await tapKey(tester, 'low-g-rice');
        expect(find.text('Use 4 units'), findsOneWidget);
        await tapKey(tester, 'line-restock');
        expect(find.text('4'), findsOneWidget);
        await tapKey(tester, 'chip-In packs');
        expect(find.text('4'), findsNothing);
        expect(byKey('line-restock'), findsNothing);
        await typeIn(tester, 'line-pack', '3');
        expect(find.text('Use 2 packs of 3'), findsOneWidget);
        await tapKey(tester, 'line-restock');
        expect(find.text('6 in all'), findsOneWidget);
        await typeIn(tester, 'line-pack', '4');
        expect(find.text('8 in all'), findsNothing);
        expect(find.text('Use 1 pack of 4'), findsOneWidget);
        await typeIn(tester, 'line-many', '3');
        expect(find.text('12 in all'), findsOneWidget);
        expect(server.said, isEmpty);
      },
    );

    testWidgets(
      'incoming stock covers a reorder but leaves manual quantities available',
      (tester) async {
        final server = _Shop();
        server.low[0]['lowStockThreshold'] = 121;
        await _show(tester, server, const StockScreen(businessId: 'biz'));
        await tapKey(tester, 'low-g-rice');
        expect(byKey('line-restock'), findsNothing);
        expect(
          find.text('Stock on the way covers the low-stock level.'),
          findsOneWidget,
        );
        await typeIn(tester, 'line-many', '3');
        await tapKey(tester, 'line-next');
        expect(byKey('line-cost'), findsOneWidget);
        expect(server.said, isEmpty);
      },
    );

    testWidgets('a capped order history never guesses a restock quantity', (
      tester,
    ) async {
      final server = _Shop();
      server.low[0]['lowStockThreshold'] = 125;
      server.orders = List.generate(
        100,
        (i) => _order(
          '$i',
          [_line('l$i', 'g-rice', 'Rice', 1)],
          more: {'status': 'RECEIVED'},
        ),
      );
      await _show(tester, server, const StockScreen(businessId: 'biz'));
      expect(find.text('Showing the latest 100 orders'), findsOneWidget);
      await tapKey(tester, 'low-g-rice');
      expect(byKey('line-restock'), findsNothing);
      expect(server.said, isEmpty);
    });

    testWidgets(
      'full incoming totals include earlier orders without counting visible packs twice',
      (tester) async {
        final server = _Shop();
        server.low[0]['lowStockThreshold'] = 130;
        server.low[1]['lowStockThreshold'] = 2;
        server.orders.addAll(
          List.generate(
            99,
            (i) => _order(
              'closed$i',
              [_line('l$i', 'g-rice', 'Rice', 1)],
              more: {'status': 'RECEIVED'},
            ),
          ),
        );
        server.incomingUnits = {'g-rice': 125};
        await _show(tester, server, const StockScreen(businessId: 'biz'));
        expect(
          find.text('125 on the way · 4 units to clear low stock'),
          findsOneWidget,
        );
        expect(find.text('3 units to clear low stock'), findsOneWidget);
        await tapKey(tester, 'low-g-rice');
        expect(find.text('Use 4 units'), findsOneWidget);
        expect(server.said, isEmpty);
      },
    );

    test(
      'a malformed or incomplete total cannot make a reorder suggestion',
      () {
        final orders = [
          GoodsOrder.read(_Shop().orders.single)!,
          for (int i = 0; i < 99; i++)
            GoodsOrder.read(
              _order('closed$i', [], more: {'status': 'RECEIVED'}),
            )!,
        ];
        for (final bad in [
          '120',
          {'g-rice': '120'},
          {'g-rice': 120, 'g-oil': -1},
          {'g-rice': 119},
          {'g-oil': 100},
          {'g-rice': 120, '': 0},
        ]) {
          expect(GoodsOrders(orders, bad).incomingUnits, isNull);
        }
      },
    );

    Future<_Shop> toTheEnd(WidgetTester tester, {_Shop? of}) async {
      final server = of ?? _Shop();
      await _show(tester, server, const StockScreen(businessId: 'biz'));
      await tapKey(tester, 'low-g-rice');
      await tapKey(tester, 'chip-In packs');
      await typeIn(tester, 'line-many', '2');
      await typeIn(tester, 'line-pack', '12');
      expect(find.text('24 in all'), findsOneWidget);
      await tapKey(tester, 'line-next');
      await typeIn(tester, 'line-cost', '102');
      expect(find.text('GH₵\u00a0204.00 for 2 packs of 12'), findsOneWidget);
      await tapKey(tester, 'line-save');
      await tapKey(tester, 'order-next');
      await tapKey(tester, 'from-s1');
      return server;
    }

    testWidgets('one tap from running low, and the supplier is told by you', (
      tester,
    ) async {
      final server = await toTheEnd(tester);
      expect(find.text('GH₵\u00a0204.00 from Makola Traders'), findsOneWidget);
      await tapKey(tester, 'order-save');
      expect(server.last.body, {
        'supplierId': 's1',
        'items': [
          {
            'productId': 'g-rice',
            'productName': 'Rice',
            'quantity': 2,
            'unitsPerPack': 12,
            'unitCostGhs': '102.00',
          },
        ],
      });
      expect(byKey('order-made'), findsOneWidget);
      expect(byKey('order-send'), findsOneWidget);
    });

    testWidgets('a lost answer is looked for, never ordered twice', (
      tester,
    ) async {
      final server = await toTheEnd(tester, of: _Shop()..loseAnswer = true);
      await tapKey(tester, 'order-save');
      expect(server.said, hasLength(1));
      expect(byKey('order-made'), findsOneWidget);
    });

    testWidgets('a refusal stays on the page, with everything typed', (
      tester,
    ) async {
      final server = await toTheEnd(tester);
      server.refuse = (400, 'X', 'Supplier not found.');
      await tapKey(tester, 'order-save');
      expect(_textOf(tester, 'order-error'), contains('Supplier not found'));
      await tapKey(tester, 'order-save');
      expect(byKey('order-made'), findsOneWidget);
    });

    testWidgets('one by one starts from what was paid last time', (
      tester,
    ) async {
      await _show(tester, _Shop(), const StockScreen(businessId: 'biz'));
      await tapKey(tester, 'low-g-rice');
      await typeIn(tester, 'line-many', '3');
      await tapKey(tester, 'line-next');
      expect(find.text('GH₵\u00a025.50 for 3'), findsOneWidget);
    });

    testWidgets('somebody new is added on the way', (tester) async {
      final server = _Shop()..suppliers = [];
      await _show(tester, server, const StockScreen(businessId: 'biz'));
      await tapKey(tester, 'stock-order');
      await tapKey(tester, 'order-add');
      await tapKey(tester, 'pick-g-salt');
      await typeIn(tester, 'line-many', '4');
      await tapKey(tester, 'line-next');
      await tapKey(tester, 'line-save');
      await tapKey(tester, 'order-next');
      await tapKey(tester, 'from-new');
      await typeIn(tester, 'supplier-name', 'Ama Cloth');
      await tapKey(tester, 'supplier-next');
      await tapKey(tester, 'supplier-save');
      expect(server.last.body, {'name': 'Ama Cloth'});
      expect(find.textContaining('from Ama Cloth'), findsOneWidget);
    });

    test('the words to the supplier name the goods and no price', () {
      final o = GoodsOrder.read(
        _order('7', [
          _line('l1', 'g', 'Rice', 5, more: {'unitsPerPack': 24}),
          _line('l2', 'g2', 'Oil', 6),
        ]),
      )!;
      final words = orderMessage(o, 'Kofi Mart');
      expect(words, contains('Hello Makola Traders, Kofi Mart would like'));
      expect(words, contains('• Rice: 5 packs of 24'));
      expect(words, contains('• Oil: 6'));
      expect(words, contains('Thursday 24 December'));
      expect(words, isNot(contains('GH₵')));
    });
  });

  group('a delivery', () {
    Future<_Shop> open(
      WidgetTester tester,
      List<Json> lines, {
      _Shop? of,
    }) async {
      final server = (of ?? _Shop())..orders = [_order('1', lines)];
      await _show(tester, server, const StockScreen(businessId: 'biz'));
      await tapKey(tester, 'order-1');
      await tapKey(tester, 'order-came');
      return server;
    }

    testWidgets('everything came and was paid: two taps and one expense', (
      tester,
    ) async {
      final server = await open(tester, [_line('l1', 'g', 'Rice', 5)]);
      await tapKey(tester, 'receive-everything');
      await tapKey(tester, 'paid-yes');
      await tapKey(tester, 'receive-next');
      expect(server.said.first.body, {'status': 'RECEIVED'});
      expect(server.last.path, '/finance/spending');
      expect(server.last.body, {
        'localId': '1',
        'amountGhs': '50.00',
        'kind': 'GOODS',
        'date': '2026-12-25',
        'note': 'PO-00001, Makola Traders',
      });
      expect(find.text('It is on the shelf.'), findsOneWidget);
    });

    testWidgets('a scan finds one order line without accepting the delivery', (
      tester,
    ) async {
      final server = await open(tester, [
        _line('l1', 'g', 'Rice', 5),
        _line('l2', 'g2', 'Oil', 6),
      ]);
      await tapKey(tester, 'receive-missing');
      server.scan = 'unknown';
      await tapKey(tester, 'receive-scan');
      expect(find.textContaining('does not match'), findsOneWidget);
      server.scan = '00123';
      await tapKey(tester, 'receive-scan');
      await typeIn(tester, 'came-many', '2');
      await tapKey(tester, 'came-save');
      expect(find.text('2 of 5'), findsOneWidget);
      expect(server.said, isEmpty);
    });

    testWidgets('short: only what came is sent and only that is paid', (
      tester,
    ) async {
      final server = await open(tester, [
        _line('l1', 'g', 'Rice', 5),
        _line('l2', 'g2', 'Oil', 6),
      ]);
      await tapKey(tester, 'receive-missing');
      await tapKey(tester, 'came-l1');
      await typeIn(tester, 'came-many', '9');
      expect(find.textContaining('more than you ordered'), findsOneWidget);
      await typeIn(tester, 'came-many', '3');
      await tapKey(tester, 'came-save');
      expect(find.text('3 of 5'), findsOneWidget);
      await tapKey(tester, 'receive-next');
      expect(find.text('Yes, GH₵\u00a090.00'), findsOneWidget);
      await tapKey(tester, 'paid-no');
      await tapKey(tester, 'receive-next');
      expect(server.said, hasLength(1));
      expect(server.last.body, {
        'status': 'RECEIVED',
        'came': {'l1': 3},
      });
    });

    testWidgets('a good counted by size asks which sizes, until they add up', (
      tester,
    ) async {
      final server = await open(tester, [
        _line(
          'l1',
          'g',
          'Tee',
          5,
          more: {
            'sizes': ['S', 'M'],
          },
        ),
      ], of: _Shop(owner: false, rights: ['retail.view', 'retail.manage']));
      await tapKey(tester, 'receive-everything');
      await typeIn(tester, 'size-l1-S', '3');
      await tapKey(tester, 'receive-next');
      expect(server.said, isEmpty);
      expect(find.textContaining('2 still to share out'), findsOneWidget);
      await typeIn(tester, 'size-l1-M', '2');
      await tapKey(tester, 'receive-next');
      // They do not keep the books, so nobody asks them about money.
      expect(server.last.body, {
        'status': 'RECEIVED',
        'sizes': {
          'l1': {'S': 3, 'M': 2},
        },
      });
    });

    testWidgets('a lost answer still writes the payment once', (tester) async {
      final server = await open(tester, [
        _line('l1', 'g', 'Rice', 5),
      ], of: _Shop()..loseAnswer = true);
      await tapKey(tester, 'receive-everything');
      await tapKey(tester, 'paid-yes');
      await tapKey(tester, 'receive-next');
      expect(server.said.map((s) => s.path), [
        '/retail/purchase-orders/1',
        '/finance/spending',
      ]);
      expect(find.text('It is on the shelf.'), findsOneWidget);
    });

    for (final (description, reply) in <(String, Json)>[
      ('wrong order', {'id': 'another'}),
      ('wrong business', {'businessProfileId': 'another'}),
      ('wrong status', {'status': 'CANCELLED'}),
      (
        'short receipt',
        {
          'items': [
            _line('l1', 'g', 'Rice', 5, more: {'receivedQty': 3}),
          ],
        },
      ),
      (
        'other price',
        {
          'items': [
            _line(
              'l1',
              'g',
              'Rice',
              5,
              more: {'receivedQty': 5, 'unitCostGhs': '100'},
            ),
          ],
        },
      ),
    ]) {
      testWidgets(
        'a mismatched receipt never writes an expense: $description',
        (tester) async {
          final server = await open(tester, [_line('l1', 'g', 'Rice', 5)]);
          server.receiptReply = reply;
          await tapKey(tester, 'receive-everything');
          await tapKey(tester, 'paid-yes');
          await tapKey(tester, 'receive-next');
          expect(byKey('receive-error'), findsOneWidget);
          expect(server.said, hasLength(1));
          expect(find.text('It is on the shelf.'), findsNothing);
        },
      );
    }

    testWidgets(
      'a lost response with different quantities cannot book the expected cost',
      (tester) async {
        final server = await open(tester, [_line('l1', 'g', 'Rice', 5)]);
        server.loseAnswer = true;
        server.receiptReply = {
          'items': [
            _line('l1', 'g', 'Rice', 5, more: {'receivedQty': 2}),
          ],
        };
        await tapKey(tester, 'receive-everything');
        await tapKey(tester, 'paid-yes');
        await tapKey(tester, 'receive-next');
        expect(byKey('receive-error'), findsOneWidget);
        expect(server.said, hasLength(1));
      },
    );

    testWidgets(
      'an explicit refusal is not a receipt even when another worker received it',
      (tester) async {
        final server = await open(tester, [_line('l1', 'g', 'Rice', 5)]);
        await tapKey(tester, 'receive-everything');
        await tapKey(tester, 'paid-yes');
        server.orders = [
          _order(
            '1',
            [
              _line('l1', 'g', 'Rice', 5, more: {'receivedQty': 5}),
            ],
            more: {'status': 'RECEIVED'},
          ),
        ];
        server.refuse = (409, 'CHANGED', 'Another worker received it.');
        await tapKey(tester, 'receive-next');
        expect(byKey('receive-error'), findsOneWidget);
        expect(server.said, hasLength(1));
      },
    );

    testWidgets(
      'a different recorded expense asks the member to check Money before retrying',
      (tester) async {
        final server = await open(tester, [_line('l1', 'g', 'Rice', 5)]);
        server.expenseReply = {'amountGhs': '23.00'};
        await tapKey(tester, 'receive-everything');
        await tapKey(tester, 'paid-yes');
        await tapKey(tester, 'receive-next');
        expect(server.said, hasLength(2));
        expect(find.textContaining('Payment unconfirmed'), findsOneWidget);
        expect(find.text('It is on the shelf.'), findsNothing);
      },
    );

    test('unknown order states and invalid quantities are not open stock', () {
      final row = _line('l1', 'g', 'Rice', 5);
      expect(
        GoodsOrder.read(_order('1', [row], more: {'status': 'UNKNOWN'})),
        isNull,
      );
      expect(GoodsOrder.read(_order('1', [row, row])), isNull);
      for (final wrong in [
        {'receivedQty': 1.2},
        {'receivedQty': 6},
        {'quantity': 0},
        {'unitsPerPack': -1},
      ]) {
        expect(
          GoodsOrder.read(
            _order('1', [
              {...row, ...wrong},
            ]),
          ),
          isNull,
        );
      }
    });

    testWidgets('refused: it stays open and says why', (tester) async {
      final server = await open(tester, [_line('l1', 'g', 'Rice', 5)]);
      await tapKey(tester, 'receive-everything');
      await tapKey(tester, 'paid-yes');
      server.refuse = (409, 'X', 'Somebody is changing this order.');
      await tapKey(tester, 'receive-next');
      expect(_textOf(tester, 'receive-error'), contains('changing this order'));
      expect(server.said, hasLength(1));
    });

    testWidgets('cancelling asks first', (tester) async {
      final server = _Shop();
      await _show(
        tester,
        server,
        const GoodsOrderScreen(businessId: 'biz', orderId: '1'),
      );
      await tapKey(tester, 'order-cancel');
      expect(server.said, isEmpty);
      await tapKey(tester, 'order-cancel-yes');
      expect(server.last.body, {'status': 'CANCELLED'});
    });
  });

  group('suppliers', () {
    const supplier = SupplierScreen(businessId: 'biz', supplierId: 's1');

    testWidgets('a manager can add and clear a supplier email', (tester) async {
      final server = _Shop();
      await _show(tester, server, supplier);
      await tapKey(tester, 'supplier-email');
      await typeIn(tester, 'supplier-field', ' orders@example.com ');
      await tapKey(tester, 'supplier-save');
      expect(server.last.body, {'email': 'orders@example.com'});
      expect(find.text('orders@example.com'), findsOneWidget);
      await tapKey(tester, 'supplier-email');
      await typeIn(tester, 'supplier-field', '');
      await tapKey(tester, 'supplier-save');
      expect(server.last.body, {'email': ''});
      expect(find.text('orders@example.com'), findsNothing);
    });

    testWidgets('a viewer can read the email without editing it', (
      tester,
    ) async {
      final server = _Shop(owner: false, rights: ['retail.view'])
        ..suppliers = [
          {..._makola, 'email': 'orders@example.com'},
        ];
      await _show(tester, server, supplier);
      expect(find.text('orders@example.com'), findsOneWidget);
      await tapKey(tester, 'supplier-email');
      expect(byKey('supplier-field'), findsNothing);
      expect(server.said, isEmpty);
    });

    testWidgets('a different supplier or stale email cannot confirm an edit', (
      tester,
    ) async {
      final server = _Shop();
      await _show(tester, server, supplier);
      await tapKey(tester, 'supplier-email');
      await typeIn(tester, 'supplier-field', 'orders@example.com');
      for (final reply in [
        {'id': 's2'},
        {'email': 'old@example.com'},
      ]) {
        server.supplierReply = reply;
        await tapKey(tester, 'supplier-save');
        expect(byKey('supplier-error'), findsOneWidget);
        expect(byKey('supplier-field'), findsOneWidget);
      }
    });

    testWidgets('older orders can be outside the latest 100 purchases', (
      tester,
    ) async {
      final server = _Shop()
        ..suppliers = [
          _makola,
          {'id': 's2', 'name': 'Kwame'},
        ]
        ..orders = List.generate(
          100,
          (i) => _order('$i', [_line('l$i', 'g-rice', 'Rice', 1)]),
        );
      await _show(
        tester,
        server,
        const SupplierScreen(businessId: 'biz', supplierId: 's2'),
      );
      await tapKey(tester, 'supplier-hide');
      expect(server.last.body, {'isActive': false});
      expect(byKey('supplier-show'), findsOneWidget);
    });

    testWidgets('somebody with orders is hidden, somebody without can go', (
      tester,
    ) async {
      final server = _Shop()
        ..suppliers = [
          _makola,
          {'id': 's2', 'name': 'Kwame'},
        ];
      await _show(tester, server, const SuppliersScreen(businessId: 'biz'));
      await tapKey(tester, 'supplier-s1');
      expect(byKey('supplier-remove'), findsNothing);
      await tapKey(tester, 'supplier-hide');
      expect(server.last.body, {'isActive': false});
      expect(byKey('supplier-show'), findsOneWidget);
      await tester.pageBack();
      await settle(tester);
      expect(find.text('Hidden'), findsOneWidget);
      await tapKey(tester, 'supplier-s2');
      await tapKey(tester, 'supplier-remove');
      expect(server.last.method, 'DELETE');
      expect(find.text('Kwame'), findsNothing);
    });

    testWidgets('one detail is put right, and the number is called', (
      tester,
    ) async {
      final server = _Shop();
      final called = <Uri>[];
      await _show(
        tester,
        server,
        SupplierScreen(
          businessId: 'biz',
          supplierId: 's1',
          call: (uri) async {
            called.add(uri);
            return true;
          },
        ),
      );
      await tapKey(tester, 'supplier-call');
      expect(called.single.toString(), 'tel:0244000111');
      await tapKey(tester, 'supplier-notes');
      await typeIn(tester, 'supplier-field', 'Open on Sundays');
      await tapKey(tester, 'supplier-save');
      expect(server.last.body, {'notes': 'Open on Sundays'});
      expect(find.text('Open on Sundays'), findsOneWidget);
    });
  });

  group('counting', () {
    testWidgets(
      'a lost line reply and lost finish reply recover without a second write',
      (tester) async {
        final server = _Shop();
        await _show(tester, server, const StockScreen(businessId: 'biz'));
        await tapKey(tester, 'stock-count');
        await tapKey(tester, 'count-next');
        await typeIn(tester, 'count-field', '0');
        server.loseAnswer = true;
        await tapKey(tester, 'count-keep');
        expect(find.textContaining('2 more are set aside'), findsOneWidget);
        await tapKey(tester, 'count-skip');
        expect(_textOf(tester, 'count-done'), '1 of 2');
        await tapKey(tester, 'count-finish');
        server.loseAnswer = true;
        await tapKey(tester, 'finish-save');
        expect(byKey('stock-low'), findsOneWidget);
        expect(
          server.said.where((r) => r.path.contains('/items/')),
          hasLength(1),
        );
        expect(
          server.said.where((r) => r.path.endsWith('/reconcile')),
          hasLength(1),
        );
      },
    );

    test('only a complete matching closed count is a receipt', () {
      final rice = _counted('a', 'Rice', 12, counted: 0);
      final oil = _counted('b', 'Oil', 6);
      final row = {
        'id': 'c1',
        'status': 'RECONCILED',
        'items': [rice, oil],
      };
      final review = StockCount.read({...row, 'status': 'OPEN'})!;
      expect(StockApi.matchesClosedSheet(review, row), isTrue);
      for (final change in <Json>[
        {'id': 'c2'},
        {'status': 'OPEN'},
        {
          'items': [rice],
        },
        {
          'items': [rice, oil, oil],
        },
        {
          'items': [
            rice,
            {...oil, 'countedQty': 1},
          ],
        },
        {
          'items': [
            {...rice, 'countedQty': null},
            oil,
          ],
        },
        {
          'items': [
            {...rice, 'systemQty': 11},
            oil,
          ],
        },
        {
          'items': [
            rice,
            {...oil}..remove('countedQty'),
          ],
        },
      ]) {
        expect(
          StockApi.matchesClosedSheet(review, {...row, ...change}),
          isFalse,
        );
      }
    });

    testWidgets('one after the other, against what was shown, then finished', (
      tester,
    ) async {
      final server = _Shop();
      await _show(tester, server, const StockScreen(businessId: 'biz'));
      await tapKey(tester, 'stock-count');
      expect(_textOf(tester, 'count-done'), '0 of 2');
      await tapKey(tester, 'count-next');
      expect(find.textContaining('Azaman has 12.'), findsOneWidget);
      await typeIn(tester, 'count-field', '10');
      await tapKey(tester, 'count-keep');
      expect(server.last.body, {
        'countedQty': 10,
        'systemQty': 12,
        'expectedCountedQty': null,
      });
      expect(find.textContaining('2 more are set aside'), findsOneWidget);
      await tapKey(tester, 'count-skip');
      expect(_textOf(tester, 'count-done'), '1 of 2');
      expect(find.text('2 fewer than Azaman had'), findsOneWidget);
      await tapKey(tester, 'count-finish');
      expect(find.text('1 product will change'), findsOneWidget);
      expect(find.textContaining('did not count stays as it is'), findsOne);
      expect(find.text('12 to 10'), findsOneWidget);
      await tapKey(tester, 'finish-save');
      expect(server.last.path, '/retail/stock-counts/c1/reconcile');
      expect(server.last.body['expectedLines'], [
        {'id': 'a', 'systemQty': 12, 'countedQty': 10},
      ]);
      expect(byKey('stock-low'), findsOneWidget);
    });

    testWidgets('sold while it was counted: the new figure is shown', (
      tester,
    ) async {
      final server = _Shop()
        ..counts = [
          {
            'id': 'c1',
            'countNumber': 'SC-1',
            'status': 'OPEN',
            'items': [_counted('a', 'Rice', 12)],
          },
        ];
      await _show(
        tester,
        server,
        const CountScreen(businessId: 'biz', countId: 'c1'),
      );
      await tapKey(tester, 'count-next');
      await typeIn(tester, 'count-field', '12');
      server.refuse = (409, 'STOCK_COUNT_CHANGED', 'Stock moved. Count again.');
      (server.counts.first['items'] as List<Json>)[0] = _counted(
        'a',
        'Rice',
        12,
        more: {'currentQty': 11, 'stockState': 'CHANGED'},
      );
      await tapKey(tester, 'count-keep');
      expect(find.textContaining('Azaman has 11.'), findsOneWidget);
      expect(_textOf(tester, 'count-error'), contains('Count again'));
      await typeIn(tester, 'count-field', '11');
      await tapKey(tester, 'count-keep');
      expect(server.last.body, {
        'countedQty': 11,
        'systemQty': 11,
        'expectedCountedQty': null,
      });
    });

    testWidgets('a colleague counts zero while this field is open', (
      tester,
    ) async {
      final server = _Shop()
        ..counts = [
          {
            'id': 'c1',
            'countNumber': 'SC-1',
            'status': 'OPEN',
            'items': [_counted('a', 'Rice', 12)],
          },
        ];
      await _show(
        tester,
        server,
        const CountScreen(businessId: 'biz', countId: 'c1'),
      );
      await tapKey(tester, 'count-next');
      await typeIn(tester, 'count-field', '12');
      server.refuse = (
        409,
        'STOCK_COUNT_REVIEW_CHANGED',
        'Count changed. Count again.',
      );
      (server.counts.first['items'] as List<Json>)[0] = _counted(
        'a',
        'Rice',
        12,
        counted: 0,
      );
      await tapKey(tester, 'count-keep');
      expect(
        tester
            .widget<EditableText>(
              find.descendant(
                of: byKey('count-field'),
                matching: find.byType(EditableText),
              ),
            )
            .controller
            .text,
        isEmpty,
      );
      expect(_textOf(tester, 'count-error'), contains('Count again'));
      await typeIn(tester, 'count-field', '11');
      await tapKey(tester, 'count-keep');
      expect(server.last.body, {
        'countedQty': 11,
        'systemQty': 12,
        'expectedCountedQty': 0,
      });
    });

    testWidgets('what moved after counting has to be counted again first', (
      tester,
    ) async {
      final server = _Shop()
        ..counts = [
          {
            'id': 'c1',
            'countNumber': 'SC-1',
            'status': 'OPEN',
            'items': [
              _counted(
                'a',
                'Rice',
                12,
                counted: 12,
                more: {'currentQty': 9, 'stockState': 'CHANGED'},
              ),
              _counted('b', 'Oil', 6, counted: 5),
              _counted(
                'c',
                'Gone',
                6,
                counted: 5,
                more: {'stockState': 'MISSING'},
              ),
            ],
          },
        ];
      await _show(
        tester,
        server,
        const CountScreen(businessId: 'biz', countId: 'c1'),
      );
      expect(find.text('Count these again'), findsOneWidget);
      expect(find.text('Gone'), findsNothing);
      await tapKey(tester, 'count-finish');
      await tapKey(tester, 'finish-save');
      expect(server.said, isEmpty);
      await tester.pageBack();
      await settle(tester);
      await tapKey(tester, 'count-next');
      await typeIn(tester, 'count-field', '9');
      await tapKey(tester, 'count-keep');
      await tapKey(tester, 'count-finish');
      await tapKey(tester, 'finish-save');
      expect(server.said[1].body['expectedCountedQty'], 5);
      expect(server.last.body['expectedLines'], hasLength(2));
      // The count of what is gone goes before the rest is put in place.
      expect(server.said.skip(1).map((s) => (s.method, s.path)), [
        ('PATCH', '/retail/stock-counts/c1/items/c'),
        ('POST', '/retail/stock-counts/c1/reconcile'),
      ]);
    });

    testWidgets('nothing to count is said, and no empty count stays open', (
      tester,
    ) async {
      final server = _Shop()..started = [];
      await _show(tester, server, const StockScreen(businessId: 'biz'));
      await tapKey(tester, 'stock-count');
      expect(find.textContaining('do not count any'), findsOneWidget);
      expect(server.last.path, endsWith('/reconcile'));
      expect(server.last.body['expectedLines'], isEmpty);
      expect(byKey('stock-low'), findsOneWidget);
    });
  });
}
