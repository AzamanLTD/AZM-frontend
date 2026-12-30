// A shop's stock on the phone: ordering what runs low, a delivery that came
// whole or short, who it was bought from, and counting the shelves.

import 'dart:async';

import 'package:azaman/business_kit/business_api.dart' show cedis;
import 'package:azaman/business_people/people_data.dart' show handsProvider;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:azaman/business_stock/count_screen.dart';
import 'package:azaman/business_stock/order_screen.dart';
import 'package:azaman/business_stock/stock_data.dart';
import 'package:azaman/business_stock/stock_screen.dart';
import 'package:azaman/business_stock/suppliers_screen.dart';
import 'package:azaman/screens/settings/settings_kit.dart'
    show SettingsButton, SettingsRow;
import 'package:azaman/work/duty_handovers.dart';
import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/models/user_model.dart' show User;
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
  bool refuseSupplierList = false;
  bool refuseOrders = false;
  String? nextOpen;
  final earlier = <String, Answer>{};
  final earlierReads = <String>[];

  Answer _olderOrders(String before) {
    earlierReads.add(before);
    return earlier[before] ??
        (400, {'success': false, 'message': 'Bad cursor.'});
  }

  List<Json> counts = [];
  final handoverReads = <String?>[];

  /// The next write happens, and its answer is lost on the way back.
  bool loseAnswer = false;
  Json receiptReply = {};
  Json receiptTraceReply = {};
  Json supplierReply = {};
  Json expenseReply = {};
  final statementReads = <String>[];
  Json statement = {};
  Json entryReply = {};
  final cursors = <String>[];
  Json older = {};
  Answer? olderFailure;
  Answer? firstFailure;

  Answer _statement(String supplierId, String? cursor) {
    statementReads.add(supplierId);
    if (cursor == null && firstFailure != null) return firstFailure!;
    if (cursor != null) {
      cursors.add(cursor);
      if (olderFailure != null) return olderFailure!;
    }
    return (
      200,
      {
        'success': true,
        'statement': {
          'supplierId': supplierId,
          'billedGhs': '0.00',
          'paidGhs': '0.00',
          'outstandingGhs': '0.00',
          'entries': [],
          'hasMore': false,
          ...(cursor == null ? statement : older),
        },
      },
    );
  }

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
    '/retail/purchase-orders' when refuseOrders => (
      403,
      {'success': false, 'message': 'No stock access.'},
    ),
    '/retail/purchase-orders' when query.containsKey('openBefore') =>
      _olderOrders(query['openBefore']!),
    '/retail/purchase-orders' => (
      200,
      {
        'success': true,
        'purchaseOrders': orders,
        if (nextOpen != null) 'olderOpenCursor': nextOpen,
        if (incomingUnits != null) 'incomingUnits': incomingUnits,
      },
    ),
    '/retail/suppliers' when refuseSupplierList => (
      403,
      {'success': false, 'message': 'Access denied'},
    ),
    '/retail/suppliers' => (200, {'success': true, 'suppliers': suppliers}),
    _
        when path.startsWith('/retail/suppliers/') &&
            path.endsWith('/statement') =>
      _statement(path.split('/')[3], query['cursor']),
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
      return _lost((
        200,
        {
          'success': true,
          'purchaseOrder': orders[at],
          if (body.containsKey('receiptTrace'))
            'receiptTrace': body['receiptTrace'],
          ...receiptTraceReply,
        },
      ));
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
    if (method == 'POST' && path == '/retail/suppliers/s1/statement') {
      return _lost((
        201,
        {
          'success': true,
          'entry': {
            'id': 'entry1',
            'supplierId': 's1',
            'createdAt': _now.toIso8601String(),
            ...body,
            ...entryReply,
          },
        },
      ));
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

/// The server has accepted the entry. Its confirmation can arrive after
/// a worker has lost access or left this account.
class _DelayedStock extends StockApi {
  _DelayedStock(_Shop server) : super(server.client, 'biz');
  final release = Completer<void>();

  @override
  Future<void> recordSupplierEntry(
    String id, {
    required SupplierEntryKind kind,
    required int pesewas,
    required String reference,
    required SupplierStatement reviewed,
    required String requestId,
  }) async {
    await super.recordSupplierEntry(
      id,
      kind: kind,
      pesewas: pesewas,
      reference: reference,
      reviewed: reviewed,
      requestId: requestId,
    );
    await release.future;
  }
}

class _DelayedReceipt extends StockApi {
  _DelayedReceipt(_Shop server) : super(server.client, 'biz');
  final release = Completer<void>();

  @override
  Future<GoodsOrder> receive(
    String id, {
    Map<String, int> came = const {},
    Map<String, Map<String, int>> sizes = const {},
    Json receiptTrace = const {},
  }) async {
    final saved = await super.receive(
      id,
      came: came,
      sizes: sizes,
      receiptTrace: receiptTrace,
    );
    await release.future;
    return saved;
  }
}

class _CounterStaff extends SignedInMember {
  String account = '7';

  @override
  User get user => super.user!.copyWith(id: account);

  void switchTo(String id) {
    account = id;
    notifyListeners();
  }
}

Future<void> _show(WidgetTester tester, _Shop server, Widget page) => showPage(
  tester,
  server,
  page,
  more: [
    authProvider.overrideWith((_) => SignedInMember()),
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

    testWidgets('draft packs stay visible without promising a delivery', (
      tester,
    ) async {
      final server = _Shop();
      server.low[0]['lowStockThreshold'] = 121;
      server.orders.single['status'] = 'DRAFT';
      await _show(tester, server, const StockScreen(businessId: 'biz'));
      expect(find.textContaining('Draft'), findsOneWidget);
      expect(find.text('Open orders'), findsOneWidget);
      expect(find.text('120 units to clear low stock'), findsOneWidget);
      await tapKey(tester, 'low-g-rice');
      expect(find.text('Use 120 units'), findsOneWidget);
      expect(server.said, isEmpty);
    });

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

    const firstCursor = 'before a+b/c?d=4&v';
    Json earlier(String id, [String state = 'SUBMITTED']) => _order(
      id,
      [_line('line-$id', 'g-rice', 'Rice', 3)],
      more: {'status': state},
    );

    Answer prior(List<Json> rows, [String? next]) => (
      200,
      {'success': true, 'purchaseOrders': rows, 'olderOpenCursor': next},
    );

    Future<_Shop> pages(WidgetTester t) async {
      final shop = _Shop();
      shop.low.first['lowStockThreshold'] = 8;
      shop.orders = List.generate(100, (i) => earlier('closed$i', 'RECEIVED'));
      shop.nextOpen = firstCursor;
      shop.incomingUnits = {'g-rice': 3};
      shop.earlier[firstCursor] = prior([earlier('old')], 'next');
      shop.earlier['next'] = prior([earlier('draft', 'DRAFT')]);
      await _show(t, shop, const StockScreen(businessId: 'biz'));
      return shop;
    }

    testWidgets(
      'earlier orders load only on demand and leave full ledger totals intact',
      (t) async {
        final shop = await pages(t);
        expect(shop.earlierReads, isEmpty);
        expect(find.textContaining('3 on the way'), findsOneWidget);
        await tapKey(t, 'stock-older-open');
        expect(shop.earlierReads, [firstCursor]);
        expect(byKey('order-old'), findsOneWidget);
        expect(byKey('order-draft'), findsNothing);
        await tapKey(t, 'stock-older-open');
        expect(shop.earlierReads, [firstCursor, 'next']);
        expect(byKey('order-old'), findsOneWidget);
        expect(byKey('order-draft'), findsOneWidget);
        expect(byKey('stock-older-open'), findsNothing);
        expect(find.textContaining('3 on the way'), findsOneWidget);
        expect(shop.said, isEmpty);
      },
    );

    testWidgets(
      'an older delivery opens against its own page and can be received',
      (t) async {
        final shop = await pages(t);
        await tapKey(t, 'stock-older-open');
        await tapKey(t, 'order-old');
        expect(shop.earlierReads, [firstCursor, firstCursor]);
        expect(find.text('PO-0000old'), findsOneWidget);
        await tapKey(t, 'order-came');
        await tapKey(t, 'receive-everything');
        await tapKey(t, 'paid-no');
        // The receipt becomes visible on the refreshed first page.
        shop.orders = [earlier('old')];
        shop.nextOpen = null;
        await tapKey(t, 'receive-next');
        expect(shop.last.path, '/retail/purchase-orders/old');
        expect(shop.last.body, {'status': 'RECEIVED'});
        expect(byKey('order-old'), findsNothing);
      },
    );

    testWidgets(
      'a denied continuation withdraws older orders and first-page actions',
      (t) async {
        final shop = await pages(t);
        await tapKey(t, 'stock-older-open');
        shop.earlier['next'] = (
          403,
          {'success': false, 'message': 'Access denied'},
        );
        await tapKey(t, 'stock-older-open');
        expect(byKey('order-old'), findsNothing);
        expect(byKey('stock-order'), findsNothing);
        expect(byKey('stock-older-open'), findsNothing);
        expect(find.textContaining('3 on the way'), findsNothing);
        expect(shop.said, isEmpty);
      },
    );

    testWidgets(
      'a revoked worker cannot open a cached delivery from an older page',
      (t) async {
        final shop = await pages(t);
        await tapKey(t, 'stock-older-open');
        shop.earlier[firstCursor] = (
          403,
          {'success': false, 'message': 'Access denied'},
        );
        await tapKey(t, 'order-old');
        expect(byKey('order-came'), findsNothing);
        expect(byKey('order-send'), findsNothing);
        expect(find.text('PO-0000old'), findsNothing);
        expect(shop.said, isEmpty);
      },
    );

    testWidgets(
      'the app rejects overlapping pages, closed rows and repeated cursors',
      (t) async {
        final shop = await pages(t);
        final api = StockApi(shop.client, 'biz');
        for (final invalid in [
          prior([earlier('old', 'RECEIVED')]),
          prior([earlier('old')], firstCursor),
          prior([earlier('old'), earlier('old')]),
          prior([], 'next'),
        ]) {
          shop.earlier[firstCursor] = invalid;
          await expectLater(
            api.orders(openBefore: firstCursor),
            throwsFormatException,
          );
        }
        shop.earlier[firstCursor] = prior([earlier('closed0')]);
        await tapKey(t, 'stock-older-open');
        expect(byKey('order-closed0'), findsNothing);
        expect(find.text('Refresh orders'), findsOneWidget);
        expect(shop.said, isEmpty);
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

    test('draft stock is visible but cannot cancel a reorder suggestion', () {
      final draft = GoodsOrder.read(
        _order(
          'draft',
          [_line('x', 'g-rice', 'Rice', 7)],
          more: {'status': 'DRAFT'},
        ),
      )!;
      final sent = GoodsOrder.read(
        _order('sent', [_line('s', 'g-rice', 'Rice', 3)]),
      )!;
      expect(draft.state, OrderState.draft);
      expect(GoodsOrders([draft, sent], null).incomingUnits, {'g-rice': 3});
      final page = [
        draft,
        sent,
        for (int i = 0; i < 98; i++)
          GoodsOrder.read(_order('p$i', [], more: {'status': 'RECEIVED'}))!,
      ];
      const all = {'g-rice': 14};
      expect(GoodsOrders(page, all).incomingUnits, isNull);
      expect(
        GoodsOrders(
          page,
          all,
          submitted: {'g-rice': 6},
          hasSubmitted: true,
        ).incomingUnits,
        {'g-rice': 6},
      );
      for (final invalid in [
        null,
        {'g-rice': 2},
        {'g-rice': 8},
        {'g-rice': 14},
        {'g-other': 5},
      ]) {
        expect(
          GoodsOrders(
            page,
            all,
            submitted: invalid,
            hasSubmitted: true,
          ).incomingUnits,
          isNull,
        );
      }
    });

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
    Future<void> openShared(
      WidgetTester tester,
      _Shop shop,
      _CounterStaff staff, {
      StockApi? api,
      Future<String?> Function(BuildContext)? scan,
    }) async {
      shop.orders = [
        _order('1', [_line('l1', 'g', 'Rice', 5)]),
      ];
      await showPage(
        tester,
        shop,
        const StockScreen(businessId: 'biz'),
        more: [
          authProvider.overrideWith((_) => staff),
          azClockProvider.overrideWithValue(() => _now),
          if (scan != null) receivingScannerProvider.overrideWithValue(scan),
          if (api != null) stockApiProvider('biz').overrideWith((_) => api),
        ],
      );
      await tapKey(tester, 'order-1');
      await tapKey(tester, 'order-came');
    }

    testWidgets('a late receipt cannot add an expense as the next worker', (
      tester,
    ) async {
      final shop = _Shop();
      final staff = _CounterStaff();
      final api = _DelayedReceipt(shop);
      await openShared(tester, shop, staff, api: api);
      await tapKey(tester, 'receive-everything');
      await tapKey(tester, 'paid-yes');
      await tapKey(tester, 'receive-next');
      expect(shop.said, hasLength(1));
      expect(shop.last.body, {'status': 'RECEIVED'});
      staff.switchTo('8');
      await settle(tester);
      expect(find.textContaining('Access changed.'), findsOneWidget);
      expect(byKey('paid-yes'), findsNothing);
      staff.switchTo('7');
      await settle(tester);
      api.release.complete();
      await settle(tester);
      expect(shop.said, hasLength(1));
      expect(find.text('It is on the shelf.'), findsNothing);
      expect(byKey('receive-next'), findsNothing);
    });

    testWidgets('a scan cannot select a delivery line for a second worker', (
      tester,
    ) async {
      final shop = _Shop();
      final staff = _CounterStaff();
      final camera = Completer<String?>();
      await openShared(tester, shop, staff, scan: (_) => camera.future);
      await tapKey(tester, 'receive-missing');
      await tapKey(tester, 'receive-scan');
      staff.switchTo('8');
      await settle(tester);
      camera.complete('00123');
      await settle(tester);
      expect(find.textContaining('Access changed.'), findsOneWidget);
      expect(byKey('came-many'), findsNothing);
      expect(byKey('receive-scan'), findsNothing);
      expect(shop.said, isEmpty);
    });

    testWidgets('a replaced grant also closes the separate quantity form', (
      tester,
    ) async {
      final shop = _Shop(
        owner: false,
        rights: ['retail.view', 'retail.manage'],
      );
      await openShared(tester, shop, _CounterStaff());
      await tapKey(tester, 'receive-missing');
      await tapKey(tester, 'came-l1');
      await typeIn(tester, 'came-many', '3');
      final scope = ProviderScope.containerOf(
        tester.element(byKey('came-many')),
        listen: false,
      );
      shop.rights.remove('retail.manage');
      scope.invalidate(handsProvider('biz'));
      await settle(tester);
      expect(find.textContaining('Access changed.'), findsOneWidget);
      expect(byKey('came-many'), findsNothing);
      expect(byKey('came-save'), findsNothing);
      shop.rights.add('retail.manage');
      scope.invalidate(handsProvider('biz'));
      await settle(tester);
      await tester.pageBack();
      await settle(tester);
      expect(byKey('receive-next'), findsNothing);
      expect(shop.said, isEmpty);
    });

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

    const outlet = {'locationId': 'loc-1', 'locationName': 'Osu'};
    Json traced([Json more = const {}]) =>
        _line('l1', 'g', 'Rice', 5, more: {'receiptTrace': outlet, ...more});

    for (final swapped in [true, false]) {
      testWidgets('confirm serial order before expense, swapped=$swapped', (
        t,
      ) async {
        final shop = await open(t, [
          _line(
            'l1',
            'g1',
            'Audio set',
            1,
            more: {
              'unitsPerPack': 2,
              'receiptTrace': {...outlet, 'serialsAllowed': true},
            },
          ),
        ]);
        await tapKey(t, 'receive-line-l1');
        await typeIn(t, 'receive-serials-l1', ' 002\n\n A-3 ');
        await tapKey(t, 'receive-everything');
        await tapKey(t, 'paid-yes');
        if (swapped) {
          shop.receiptTraceReply = {
            'receiptTrace': {
              'l1': {
                'locationId': 'loc-1',
                'serialNumbers': ['A-3', '002'],
              },
            },
          };
        }
        await tapKey(t, 'receive-next');
        expect(shop.said.first.body['receiptTrace'], {
          'l1': {
            'locationId': 'loc-1',
            'serialNumbers': ['002', 'A-3'],
          },
        });
        expect(shop.said.map((s) => s.path), [
          '/retail/purchase-orders/1',
          if (!swapped) '/finance/spending',
        ]);
        expect(byKey('receive-error'), swapped ? findsOneWidget : findsNothing);
      });
    }

    testWidgets('repeated or missing serials cannot credit stock', (t) async {
      final shop = await open(t, [
        for (final id in ['l1', 'l2'])
          _line(
            id,
            'g$id',
            'Phone $id',
            1,
            more: {
              'receiptTrace': {...outlet, 'serialsAllowed': true},
            },
          ),
      ]);
      for (final id in ['l1', 'l2']) {
        await tapKey(t, 'receive-line-$id');
        await typeIn(
          t,
          'receive-serials-$id',
          id == 'l1' ? 'Leading-0' : 'leading-0',
        );
      }
      await tapKey(t, 'receive-everything');
      expect(find.textContaining('more than once'), findsOneWidget);
      await typeIn(t, 'receive-serials-l2', '01\n02');
      await tapKey(t, 'receive-everything');
      expect(find.textContaining('Enter one serial'), findsOneWidget);
      expect(shop.said, isEmpty);
    });

    testWidgets('only location-bound goods offer optional batch entry', (
      t,
    ) async {
      final shop = await open(t, [
        traced(),
        _line('l2', 'g2', 'Oil', 4),
        _line(
          'l3',
          'g3',
          'Bread',
          1,
          more: {
            'receiptTrace': {'locationId': '', 'locationName': 'Osu'},
          },
        ),
      ]);
      expect(find.textContaining('Add batch or best-before'), findsOneWidget);
      expect(byKey('receive-batch-l1'), findsNothing);
      await tapKey(t, 'receive-line-l1');
      expect(byKey('receive-serials-l1'), findsNothing);
      await typeIn(t, 'receive-batch-l1', '  ');
      await tapKey(t, 'receive-everything');
      await tapKey(t, 'paid-no');
      await tapKey(t, 'receive-next');
      expect(shop.last.body, {'status': 'RECEIVED'});
    });

    testWidgets('only delivered packs contribute units to the named batch', (
      t,
    ) async {
      final shop = await open(t, [
        traced({'unitsPerPack': 24}),
        _line('l2', 'g2', 'Oil', 4, more: {'receiptTrace': outlet}),
      ]);
      await tapKey(t, 'receive-line-l1');
      await typeIn(t, 'receive-batch-l1', ' az-19 ');
      await typeIn(t, 'receive-date-l1', '2028-02-29');
      await tapKey(t, 'receive-line-l1');
      await tapKey(t, 'receive-line-l2');
      await typeIn(t, 'receive-batch-l2', 'Not delivered');
      await tapKey(t, 'receive-missing');
      for (final (line, n) in [('l1', '3'), ('l2', '0')]) {
        await tapKey(t, 'came-$line');
        await typeIn(t, 'came-many', n);
        await tapKey(t, 'came-save');
      }
      await tapKey(t, 'receive-next');
      await tapKey(t, 'paid-yes');
      await tapKey(t, 'receive-next');
      expect(shop.said.first.body, {
        'status': 'RECEIVED',
        'came': {'l1': 3, 'l2': 0},
        'receiptTrace': {
          'l1': {
            'locationId': 'loc-1',
            'batches': [
              {'quantity': 72, 'batch': 'az-19', 'bestBefore': '2028-02-29'},
            ],
          },
        },
      });
      expect(shop.last.body['amountGhs'], '30.00');
      expect(find.text('It is on the shelf.'), findsOneWidget);
    });

    testWidgets('the batch follows the exact positive size allocations', (
      t,
    ) async {
      final shop = await open(t, [
        traced({
          'unitsPerPack': 2,
          'sizes': ['Small', 'M', 'XL'],
        }),
      ], of: _Shop(owner: false, rights: ['retail.view', 'retail.manage']));
      await tapKey(t, 'receive-line-l1');
      await typeIn(t, 'receive-batch-l1', 'Lot 9');
      await tapKey(t, 'receive-everything');
      await typeIn(t, 'size-l1-Small', '3');
      await typeIn(t, 'size-l1-XL', '7');
      await tapKey(t, 'receive-next');
      expect(shop.last.body['receiptTrace'], {
        'l1': {
          'locationId': 'loc-1',
          'batches': [
            {'quantity': 3, 'size': 'Small', 'batch': 'Lot 9'},
            {'quantity': 7, 'size': 'XL', 'batch': 'Lot 9'},
          ],
        },
      });
      expect(find.text('It is on the shelf.'), findsOneWidget);
    });

    for (final response in ['same', 'swapped', 'reordered', 'duplicate']) {
      final rejected = response == 'swapped' || response == 'duplicate';
      testWidgets(
        'different batches by size require an exact receipt ($response)',
        (t) async {
          final shop = await open(t, [
            traced({
              'unitsPerPack': 2,
              'sizes': ['S', 'M', 'XL'],
            }),
          ]);
          await tapKey(t, 'receive-everything');
          await typeIn(t, 'size-l1-S', '5');
          await typeIn(t, 'size-l1-M', '5');
          expect(byKey('receive-size-details-l1-XL'), findsNothing);
          for (final (size, code, day) in [
            ('S', 'S-21', '2028-02-29'),
            ('M', 'M-42', '2028-03-19'),
          ]) {
            await tapKey(t, 'receive-size-details-l1-$size');
            await typeIn(t, 'receive-batch-l1-$size', ' $code ');
            await typeIn(t, 'receive-date-l1-$size', day);
            await tapKey(t, 'receive-size-details-l1-$size');
          }
          await tapKey(t, 'receive-next');
          await tapKey(t, 'paid-yes');
          Json trace({required bool reverse}) => {
            'l1': {
              'locationId': 'loc-1',
              'batches': [
                {
                  'quantity': 5,
                  'size': 'S',
                  'batch': reverse ? 'M-42' : 'S-21',
                  'bestBefore': reverse ? '2028-03-19' : '2028-02-29',
                },
                {
                  'quantity': 5,
                  'size': 'M',
                  'batch': reverse ? 'S-21' : 'M-42',
                  'bestBefore': reverse ? '2028-02-29' : '2028-03-19',
                },
              ],
            },
          };
          if (response != 'same') {
            final reply = trace(reverse: response == 'swapped');
            final batches = reply['l1']['batches'] as List;
            if (response == 'reordered') {
              reply['l1']['batches'] = batches.reversed.toList();
            }
            if (response == 'duplicate') batches[1] = batches.first;
            shop.receiptTraceReply = {'receiptTrace': reply};
          }
          await tapKey(t, 'receive-next');
          expect(shop.said.first.body, {
            'status': 'RECEIVED',
            'sizes': {
              'l1': {'S': 5, 'M': 5},
            },
            'receiptTrace': trace(reverse: false),
          });
          expect(shop.said.map((s) => s.path), [
            '/retail/purchase-orders/1',
            if (!rejected) '/finance/spending',
          ]);
          expect(
            byKey('receive-error'),
            rejected ? findsOneWidget : findsNothing,
          );
          expect(
            find.text('It is on the shelf.'),
            rejected ? findsNothing : findsOneWidget,
          );
        },
      );
    }

    testWidgets(
      'a changed batch never inherits a date and clearing it restores both line defaults',
      (t) async {
        final shop = await open(t, [
          traced({
            'sizes': ['S', 'M', 'L'],
          }),
        ]);
        await tapKey(t, 'receive-line-l1');
        await typeIn(t, 'receive-batch-l1', 'Shared');
        await typeIn(t, 'receive-date-l1', '2029-01-01');
        await tapKey(t, 'receive-everything');
        await typeIn(t, 'size-l1-S', '1');
        await typeIn(t, 'size-l1-M', '2');
        await typeIn(t, 'size-l1-L', '2');
        await tapKey(t, 'receive-size-details-l1-M');
        await typeIn(t, 'receive-batch-l1-M', 'Medium');
        await tapKey(t, 'receive-size-details-l1-M');
        await tapKey(t, 'receive-size-details-l1-L');
        await typeIn(t, 'receive-date-l1-L', '2029-03-02');
        await typeIn(t, 'receive-date-l1-L', '');
        await tapKey(t, 'receive-next');
        await tapKey(t, 'paid-no');
        await tapKey(t, 'receive-next');
        expect(shop.last.body['receiptTrace'], {
          'l1': {
            'locationId': 'loc-1',
            'batches': [
              {
                'quantity': 1,
                'size': 'S',
                'batch': 'Shared',
                'bestBefore': '2029-01-01',
              },
              {'quantity': 2, 'size': 'M', 'batch': 'Medium'},
              {
                'quantity': 2,
                'size': 'L',
                'batch': 'Shared',
                'bestBefore': '2029-01-01',
              },
            ],
          },
        });
      },
    );

    testWidgets(
      'all received sizes need valid details once one size is traced',
      (t) async {
        final shop = await open(t, [
          traced({
            'sizes': ['S', 'M'],
          }),
        ]);
        await tapKey(t, 'receive-everything');
        await typeIn(t, 'size-l1-S', '2');
        await typeIn(t, 'size-l1-M', '3');
        await tapKey(t, 'receive-size-details-l1-S');
        await typeIn(t, 'receive-date-l1-S', '2027-02-29');
        await settle(t);
        await tapKey(t, 'receive-size-details-l1-S');
        expect(byKey('receive-date-l1-S'), findsNothing);
        await tapKey(t, 'receive-next');
        expect(find.textContaining('real best-before date'), findsOneWidget);
        await typeIn(t, 'receive-date-l1-S', '2027-02-28');
        await settle(t);
        await tapKey(t, 'receive-size-details-l1-S');
        expect(byKey('receive-date-l1-S'), findsNothing);
        await tapKey(t, 'receive-next');
        expect(find.textContaining('every received size'), findsOneWidget);
        expect(byKey('paid-yes'), findsNothing);
        expect(shop.said, isEmpty);
        await typeIn(t, 'receive-batch-l1-M', 'Unused');
        await typeIn(t, 'size-l1-M', '0');
        await typeIn(t, 'size-l1-S', '5');
        expect(byKey('receive-size-details-l1-M'), findsNothing);
        await settle(t);
        await tapKey(t, 'receive-next');
        await tapKey(t, 'paid-no');
        await tapKey(t, 'receive-next');
        expect(shop.last.body['receiptTrace'], {
          'l1': {
            'locationId': 'loc-1',
            'batches': [
              {'quantity': 5, 'size': 'S', 'bestBefore': '2027-02-28'},
            ],
          },
        });
      },
    );

    testWidgets(
      'invalid dates and oversized lot codes are never silently changed',
      (t) async {
        final shop = await open(t, [traced()]);
        await tapKey(t, 'receive-line-l1');
        await typeIn(t, 'receive-batch-l1', 'A' * 65);
        await tapKey(t, 'receive-everything');
        expect(byKey('receive-error'), findsOneWidget);
        await typeIn(t, 'receive-batch-l1', 'Lot\u202e15');
        await tapKey(t, 'receive-everything');
        expect(byKey('receive-error'), findsOneWidget);
        expect(shop.said, isEmpty);
        await typeIn(t, 'receive-batch-l1', '');
        await typeIn(t, 'receive-date-l1', '2027-02-29');
        await tapKey(t, 'receive-everything');
        expect(byKey('receive-error'), findsOneWidget);
        expect(shop.said, isEmpty);
        await typeIn(t, 'receive-date-l1', '2027-02-28');
        await tapKey(t, 'receive-everything');
        await tapKey(t, 'paid-no');
        await tapKey(t, 'receive-next');
        expect(shop.last.body['receiptTrace'], {
          'l1': {
            'locationId': 'loc-1',
            'batches': [
              {'quantity': 5, 'bestBefore': '2027-02-28'},
            ],
          },
        });
      },
    );

    for (final state in ['lost', 'missing', 'mismatched']) {
      testWidgets('a $state batch receipt cannot authorize a payment', (
        t,
      ) async {
        final shop = await open(t, [traced()]);
        await tapKey(t, 'receive-line-l1');
        await typeIn(t, 'receive-batch-l1', 'Lot 7');
        await tapKey(t, 'receive-everything');
        await tapKey(t, 'paid-yes');
        shop.loseAnswer = state == 'lost';
        shop.receiptTraceReply = {
          'receiptTrace': state == 'missing'
              ? null
              : {
                  'l1': {
                    'locationId': 'loc-1',
                    'batches': [
                      {'quantity': 5, 'batch': 'Lot 8'},
                    ],
                  },
                },
        };
        await tapKey(t, 'receive-next');
        expect(shop.said, hasLength(1));
        expect(shop.last.path, '/retail/purchase-orders/1');
        expect(byKey('receive-error'), findsOneWidget);
        expect(find.text('It is on the shelf.'), findsNothing);
      });
    }

    testWidgets(
      'denying a receipt withdraws the pending review and prevents an expense',
      (t) async {
        final shop = await open(t, [traced()]);
        await tapKey(t, 'receive-line-l1');
        await typeIn(t, 'receive-batch-l1', 'Lot 8');
        await tapKey(t, 'receive-everything');
        await tapKey(t, 'paid-yes');
        shop.refuse = (403, 'FORBIDDEN', 'You cannot receive this delivery.');
        await tapKey(t, 'receive-next');
        expect(shop.said, hasLength(1));
        expect(find.textContaining('Access changed.'), findsOneWidget);
        expect(find.textContaining('Makola Traders'), findsNothing);
        expect(byKey('receive-next'), findsNothing);
        expect(byKey('paid-yes'), findsNothing);
      },
    );

    testWidgets(
      'a denied recovery read cannot confirm a lost receipt or book an expense',
      (t) async {
        final shop = await open(t, [_line('l1', 'g', 'Rice', 5)]);
        await tapKey(t, 'receive-everything');
        await tapKey(t, 'paid-yes');
        shop.loseAnswer = true;
        shop.refuseOrders = true;
        await tapKey(t, 'receive-next');
        expect(shop.said, hasLength(1));
        expect(find.textContaining('Access changed.'), findsOneWidget);
        expect(byKey('receive-next'), findsNothing);
        expect(find.text('It is on the shelf.'), findsNothing);
      },
    );

    testWidgets(
      'a denied order refresh hides the open batch form, order and stock list',
      (t) async {
        final shop = await open(t, [traced()]);
        await tapKey(t, 'receive-line-l1');
        await typeIn(t, 'receive-batch-l1', 'Lot 8');
        final scope = ProviderScope.containerOf(
          t.element(find.byType(ReceiveSteps)),
          listen: false,
        );
        shop.refuseOrders = true;
        scope.invalidate(goodsOrdersProvider('biz'));
        await settle(t);
        expect(byKey('receive-batch-l1'), findsNothing);
        expect(byKey('receive-everything'), findsNothing);
        expect(find.textContaining('Lot 8'), findsNothing);
        expect(find.textContaining('Access changed.'), findsOneWidget);
        await t.pageBack();
        await settle(t);
        expect(byKey('order-came'), findsNothing);
        expect(byKey('order-send'), findsNothing);
        expect(find.textContaining('Makola Traders'), findsNothing);
        await t.pageBack();
        await settle(t);
        expect(byKey('order-1'), findsNothing);
        expect(shop.said, isEmpty);
      },
    );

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

    const invoice = {
      'id': 'bill1',
      'kind': 'INVOICE',
      'amountGhs': '12.00',
      'reference': 'INV-3',
      'createdAt': '2026-12-25T12:00:00.000Z',
    };
    const payment = {
      'id': 'paid1',
      'kind': 'PAYMENT',
      'amountGhs': '5.00',
      'reference': 'PAY-1',
      'createdAt': '2026-12-26T12:00:00.000Z',
    };
    const totals = {
      'billedGhs': '12.00',
      'paidGhs': '5.00',
      'outstandingGhs': '7.00',
    };
    const balance = {
      ...totals,
      'entries': [payment, invoice],
    };

    const partial = {
      ...totals,
      'entries': [payment],
      'hasMore': true,
      'nextCursor': 'paid1',
    };
    const previous = {
      ...totals,
      'entries': [invoice],
      'hasMore': false,
      'nextCursor': null,
    };

    testWidgets(
      'older entries retry without discarding the current page or comparison',
      (tester) async {
        final server = _Shop()
          ..statement = partial
          ..older = previous
          ..olderFailure = (503, {'success': false, 'message': 'Try later'});
        await _show(tester, server, supplier);
        await tapKey(tester, 'statement-compare');
        await typeIn(tester, 'statement-supplier-balance', '7');
        await tapKey(tester, 'statement-history');
        expect(server.cursors, isEmpty);
        await tapKey(tester, 'statement-older');
        expect(
          find.text('Older entries could not be verified.'),
          findsOneWidget,
        );
        expect(find.text('PAY-1'), findsOneWidget);
        expect(find.text('INV-3'), findsNothing);
        expect(find.textContaining('Balances match'), findsOneWidget);
        server.olderFailure = null;
        await tapKey(tester, 'statement-older');
        expect(server.cursors, isNotEmpty);
        expect(server.cursors.every((id) => id == 'paid1'), isTrue);
        expect(find.text('INV-3'), findsOneWidget);
        expect(find.text('PAY-1'), findsOneWidget);
        expect(find.textContaining('Balances match'), findsOneWidget);
        expect(byKey('statement-older'), findsNothing);
        await tapKey(tester, 'statement-history');
        await tapKey(tester, 'statement-history');
        expect(find.text('INV-3'), findsOneWidget);
        expect(server.said, isEmpty);
      },
    );

    for (final invalidCursor in [false, true]) {
      testWidgets(
        'pagination restarts on ${invalidCursor ? "invalid cursor" : "changed totals"}',
        (tester) async {
          final server = _Shop()..statement = partial;
          await _show(tester, server, supplier);
          await tapKey(tester, 'statement-history');
          server.statement = balance;
          if (invalidCursor) {
            server.olderFailure = (
              400,
              {
                'success': false,
                'code': 'INVALID_STATEMENT_CURSOR',
                'message': 'Invalid cursor',
              },
            );
          } else {
            server.older = {
              ...previous,
              'billedGhs': '13.00',
              'outstandingGhs': '8.00',
            };
          }
          await tapKey(tester, 'statement-older');
          expect(server.statementReads, ['s1', 's1', 's1']);
          expect(byKey('statement-entry-paid1'), findsNothing);
          expect(byKey('statement-older'), findsNothing);
          await tapKey(tester, 'statement-history');
          expect(find.text('PAY-1'), findsOneWidget);
          expect(find.text('INV-3'), findsOneWidget);
        },
      );
    }

    testWidgets(
      'losing management access hides existing entries during pagination',
      (tester) async {
        final server = _Shop(owner: false, rights: ['retail.manage'])
          ..statement = partial;
        await _show(tester, server, supplier);
        await tapKey(tester, 'statement-history');
        server.rights.clear();
        server.olderFailure = (
          403,
          {
            'success': false,
            'code': 'FORBIDDEN',
            'message': 'No longer allowed',
          },
        );
        await tapKey(tester, 'statement-older');
        expect(byKey('statement-outstanding'), findsNothing);
        expect(find.text('PAY-1'), findsNothing);
        expect(byKey('statement-older'), findsNothing);
      },
    );

    test(
      'pagination rejects overlap, a future entry, invalid totals and a misplaced cursor',
      () {
        final page = SupplierStatement.read({
          'supplierId': 's1',
          ...partial,
        }, 's1');
        for (final bad in <Json>[
          {
            'entries': [
              {...invoice, 'id': 'paid1'},
            ],
          },
          {
            'entries': [
              {...invoice, 'createdAt': '2027-01-01T00:00:00.000Z'},
            ],
          },
          {
            'entries': [
              {...invoice, 'createdAt': payment['createdAt'], 'id': 'zz'},
            ],
          },
          {
            'entries': [
              {...invoice, 'amountGhs': '11.00'},
            ],
          },
          {'entries': []},
          {'hasMore': true, 'nextCursor': 'incorrect'},
          {'hasMore': false, 'nextCursor': 'bill1'},
        ]) {
          expect(
            () => SupplierStatement.read(
              {'supplierId': 's1', ...previous, ...bad},
              's1',
              previous: page,
            ),
            throwsFormatException,
          );
        }
        expect(page.entries.single.id, 'paid1');
        final sameTime = SupplierStatement.read(
          {
            'supplierId': 's1',
            ...previous,
            'entries': [
              {...invoice, 'createdAt': payment['createdAt']},
            ],
          },
          's1',
          previous: page,
        );
        expect(sameTime.entries.map((entry) => entry.id), ['paid1', 'bill1']);
        expect(sameTime.outstanding, 700);
      },
    );

    test(
      'the last page reconciles the full ledger across a fifty-entry boundary',
      () {
        Json row(int number) => {
          ...invoice,
          'id': 'entry$number',
          'amountGhs': '1.00',
        };
        final totals = {
          'supplierId': 's1',
          'billedGhs': '51.00',
          'paidGhs': '0.00',
          'outstandingGhs': '51.00',
        };
        final first = SupplierStatement.read({
          ...totals,
          'entries': [for (var n = 99; n >= 50; n--) row(n)],
          'hasMore': true,
          'nextCursor': 'entry50',
        }, 's1');
        final all = SupplierStatement.read(
          {
            ...totals,
            'entries': [row(49)],
            'hasMore': false,
            'nextCursor': null,
          },
          's1',
          previous: first,
        );
        expect(first.entries.length, 50);
        expect(all.entries.length, 51);
        expect(all.outstanding, 5100);
        expect(all.nextCursor, isNull);
      },
    );

    testWidgets('viewers never request the supplier statement', (tester) async {
      final server = _Shop(owner: false, rights: ['retail.view']);
      await _show(tester, server, supplier);
      expect(server.statementReads, isEmpty);
      expect(find.text('Supplier statement'), findsNothing);
      expect(byKey('statement-invoice'), findsNothing);
      expect(byKey('statement-compare'), findsNothing);
    });

    testWidgets(
      'the supplier balance compares full totals without changing the ledger',
      (tester) async {
        final server = _Shop()
          ..statement = {
            ...balance,
            'hasMore': true,
            'entries': [payment],
          };
        await _show(tester, server, supplier);
        await tapKey(tester, 'statement-compare');
        const field = 'statement-supplier-balance';
        expect(find.textContaining('Nothing is saved or paid'), findsOneWidget);
        await typeIn(tester, field, '7.01');
        expect(
          find.textContaining('${cedis('0.01')} more due'),
          findsOneWidget,
        );
        await typeIn(tester, field, '6.99');
        expect(
          find.textContaining('${cedis('0.01')} less due'),
          findsOneWidget,
        );
        await typeIn(tester, field, '0');
        expect(
          find.textContaining('${cedis('7.00')} less due'),
          findsOneWidget,
        );
        await typeIn(tester, field, '7.0');
        expect(find.textContaining('Balances match'), findsOneWidget);
        for (final bad in ['-7', '7.005', '7e0', '70000000000000000']) {
          await typeIn(tester, field, bad);
          expect(find.textContaining('Balances match'), findsNothing);
          expect(find.textContaining('Enter zero'), findsOneWidget);
        }
        await tapKey(tester, 'statement-compare');
        expect(byKey(field), findsNothing);
        await tapKey(tester, 'statement-compare');
        expect(find.textContaining('Nothing is saved or paid'), findsOneWidget);
        expect(server.statementReads, ['s1']);
        expect(server.said, isEmpty);
      },
    );

    testWidgets('a refreshed statement clears the previous comparison', (
      tester,
    ) async {
      final server = _Shop()..statement = balance;
      await _show(tester, server, supplier);
      await tapKey(tester, 'statement-compare');
      await typeIn(tester, 'statement-supplier-balance', '7');
      expect(find.textContaining('Balances match'), findsOneWidget);
      server.statement = {};
      final refresh = find.byTooltip('Refresh statement');
      await tester.ensureVisible(refresh);
      await tester.pump();
      await tester.tap(refresh);
      await settle(tester);
      expect(server.statementReads, ['s1', 's1']);
      expect(byKey('statement-supplier-balance'), findsNothing);
      expect(find.textContaining('Balances match'), findsNothing);
      expect(find.text('No entries yet'), findsOneWidget);
      expect(server.said, isEmpty);
    });

    testWidgets(
      'no supplier history is read without an active worker account',
      (tester) async {
        final shop = _Shop()..statement = balance;
        await showPage(tester, shop, supplier);
        expect(shop.statementReads, isEmpty);
        expect(byKey('supplier-hide'), findsNothing);
        expect(byKey('statement-payment'), findsNothing);
        expect(find.text('Makola Traders'), findsNothing);
      },
    );

    for (final status in [401, 403]) {
      testWidgets(
        'denied first-page refresh ($status) locks supplier actions without a retry loop',
        (tester) async {
          final shop = _Shop(owner: false, rights: ['retail.manage'])
            ..statement = balance;
          await _show(tester, shop, supplier);
          expect(byKey('supplier-hide'), findsOneWidget);
          await tapKey(tester, 'statement-history');
          expect(find.text('PAY-1'), findsOneWidget);
          // A lagging /business/me can continue to report the old grant.
          shop.firstFailure = (
            status,
            {
              'success': false,
              'code': 'SUPPLIER_ACCESS',
              'message': 'Permission denied',
            },
          );
          final refresh = find.byTooltip('Refresh statement');
          await Scrollable.ensureVisible(
            tester.element(refresh),
            alignment: 0.5,
          );
          await tester.pump();
          expect(refresh.hitTestable(), findsOneWidget);
          await tester.tap(refresh);
          await settle(tester);
          expect(byKey('statement-outstanding'), findsNothing);
          expect(find.text('PAY-1'), findsNothing);
          expect(byKey('supplier-hide'), findsNothing);
          expect(byKey('supplier-name'), findsNothing);
          expect(find.textContaining('Reopen the supplier'), findsOneWidget);
          expect(shop.statementReads, ['s1', 's1']);
          expect(shop.said, isEmpty);
        },
      );
    }

    for (final switched in [true, false]) {
      testWidgets(
        'a late payment confirmation cannot unlock a review after ${switched ? "account change" : "revocation"}',
        (tester) async {
          final shop = _Shop(owner: false, rights: ['retail.manage'])
            ..statement = balance;
          final api = _DelayedStock(shop);
          var signedIn = true;
          await showPage(
            tester,
            shop,
            supplier,
            more: [
              stockApiProvider('biz').overrideWith((ref) => api),
              authProvider.overrideWith(
                (ref) => signedIn ? SignedInMember() : AuthProvider(),
              ),
            ],
          );
          final scope = ProviderScope.containerOf(
            tester.element(find.byType(SupplierScreen)),
            listen: false,
          );
          await tapKey(tester, 'statement-payment');
          await typeIn(tester, 'entry-amount', '7');
          await typeIn(tester, 'entry-reference', 'PAY-2');
          await tapKey(tester, 'entry-review');
          await tapKey(tester, 'entry-confirm');
          expect(shop.said, hasLength(1));
          if (switched) {
            signedIn = false;
            scope.invalidate(authProvider);
          } else {
            shop.rights.clear();
            scope.invalidate(handsProvider('biz'));
          }
          await settle(tester);
          expect(byKey('entry-confirm'), findsNothing);
          api.release.complete();
          await settle(tester);
          expect(find.text('Payment recorded.'), findsNothing);
          expect(
            find.textContaining('You need permission to record entries'),
            findsOneWidget,
          );
          expect(find.text('PAY-2'), findsNothing);
          if (!switched) {
            shop.rights.add('retail.manage');
            scope.invalidate(handsProvider('biz'));
            await settle(tester);
            expect(byKey('entry-confirm'), findsNothing);
            expect(find.text('PAY-2'), findsNothing);
          }
          expect(shop.said, hasLength(1));
        },
      );
    }

    testWidgets(
      'equal outstanding after another invoice and payment requires a fresh review',
      (tester) async {
        final shop = _Shop()..statement = balance;
        await _show(tester, shop, supplier);
        await tapKey(tester, 'statement-payment');
        await typeIn(tester, 'entry-amount', '7');
        await typeIn(tester, 'entry-reference', 'PAY-2');
        await tapKey(tester, 'entry-review');
        shop.statement = {
          'billedGhs': '22.00',
          'paidGhs': '15.00',
          'outstandingGhs': '7.00',
          'hasMore': true,
          'entries': [
            {
              ...payment,
              'id': 'paid2',
              'amountGhs': '10.00',
              'reference': 'PAY-3',
            },
          ],
        };
        shop.refuse = (409, 'BALANCE_CHANGED', 'Check the statement.');
        await tapKey(tester, 'entry-confirm');
        expect(shop.last.body['expectedBilledGhs'], '12.00');
        expect(shop.last.body['expectedPaidGhs'], '5.00');
        expect(shop.last.body['expectedOutstandingGhs'], '7.00');
        expect(find.text('Check statement'), findsOneWidget);
        await tapKey(tester, 'entry-confirm');
        expect(shop.said, hasLength(1));
        await tapKey(tester, 'statement-history');
        expect(find.text('PAY-3'), findsOneWidget);
      },
    );

    testWidgets('a denied list refresh removes names and supplier actions', (
      tester,
    ) async {
      final shop = _Shop(owner: false, rights: ['retail.manage']);
      await _show(tester, shop, const SuppliersScreen(businessId: 'biz'));
      expect(byKey('supplier-s1'), findsOneWidget);
      expect(byKey('supplier-add'), findsOneWidget);
      final scope = ProviderScope.containerOf(
        tester.element(find.byType(SuppliersScreen)),
      );
      shop.refuseSupplierList = true;
      scope.invalidate(suppliersProvider('biz'));
      await settle(tester);
      expect(byKey('supplier-s1'), findsNothing);
      expect(byKey('supplier-add'), findsNothing);
    });

    testWidgets('revoked access closes the review and hides the statement', (
      tester,
    ) async {
      final server = _Shop(owner: false, rights: ['retail.manage'])
        ..statement = balance;
      await _show(tester, server, supplier);
      await tapKey(tester, 'statement-payment');
      await typeIn(tester, 'entry-amount', '7');
      await typeIn(tester, 'entry-reference', 'PAY-2');
      await tapKey(tester, 'entry-review');
      server.rights.clear();
      server.refuse = (403, 'FORBIDDEN', 'You cannot record this payment.');
      await tapKey(tester, 'entry-confirm');
      expect(byKey('entry-confirm'), findsNothing);
      expect(find.text('Payment recorded.'), findsNothing);
      await tester.pageBack();
      await settle(tester);
      expect(byKey('statement-outstanding'), findsNothing);
      expect(server.said, hasLength(1));
    });

    testWidgets(
      'hidden suppliers keep their statement even without recent orders',
      (tester) async {
        final server = _Shop()
          ..suppliers = [
            {..._makola, 'isActive': false},
          ]
          ..orders = []
          ..statement = balance;
        await _show(tester, server, supplier);
        expect(server.statementReads, ['s1']);
        expect(find.text(cedis('7.00')), findsOneWidget);
        expect(
          find.text('Billed ${cedis('12.00')}\nPaid ${cedis('5.00')}'),
          findsOneWidget,
        );
        await tapKey(tester, 'statement-history');
        expect(find.text('INV-3'), findsOneWidget);
        expect(find.text('PAY-1'), findsOneWidget);
        expect(byKey('supplier-show'), findsOneWidget);
        expect(byKey('supplier-remove'), findsNothing);
      },
    );

    testWidgets('a received order alone is neither an invoice nor a payment', (
      tester,
    ) async {
      final server = _Shop();
      server.orders.single['status'] = 'RECEIVED';
      await _show(tester, server, supplier);
      expect(find.text('No entries yet'), findsOneWidget);
      expect(byKey('statement-payment'), findsNothing);
      expect(byKey('statement-history'), findsNothing);
      await tapKey(tester, 'statement-invoice');
      await typeIn(tester, 'entry-reference', ' INV-3 ');
      for (final invalid in ['0', '-3', '12.005', '10000000000']) {
        await typeIn(tester, 'entry-amount', invalid);
        expect(
          tester.widget<SettingsButton>(byKey('entry-review')).onTap,
          isNull,
        );
        expect(byKey('entry-confirm'), findsNothing);
      }
      await typeIn(tester, 'entry-amount', '12');
      await settle(tester);
      await tapKey(tester, 'entry-review');
      expect(server.said, isEmpty);
      expect(find.text('INV-3'), findsOneWidget);
      expect(find.textContaining('No money will be sent.'), findsOneWidget);
      server.statement = {
        'billedGhs': '12.00',
        'outstandingGhs': '12.00',
        'entries': [invoice],
      };
      await tapKey(tester, 'entry-confirm');
      expect(server.said, hasLength(1));
      expect(server.last.method, 'POST');
      expect(server.last.path, '/retail/suppliers/s1/statement');
      expect(server.last.body, {
        'kind': 'INVOICE',
        'amountGhs': '12.00',
        'reference': 'INV-3',
        'expectedOutstandingGhs': '0.00',
        'expectedBilledGhs': '0.00',
        'expectedPaidGhs': '0.00',
        'requestId': matches(
          RegExp(
            r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$',
          ),
        ),
      });
      expect(server.statementReads, ['s1', 's1']);
      expect(find.text(cedis('12.00')), findsOneWidget);
      expect(byKey('statement-payment'), findsOneWidget);
    });

    testWidgets(
      'a payment is capped at the reviewed balance and a retry keeps its ID',
      (tester) async {
        final server = _Shop()..statement = balance;
        await _show(tester, server, supplier);
        await tapKey(tester, 'statement-payment');
        await typeIn(tester, 'entry-amount', '7.01');
        await typeIn(tester, 'entry-reference', 'PAY-2');
        expect(
          tester.widget<SettingsButton>(byKey('entry-review')).onTap,
          isNull,
        );
        expect(
          find.textContaining('exceeds the outstanding balance'),
          findsOneWidget,
        );
        expect(byKey('entry-confirm'), findsNothing);
        await typeIn(tester, 'entry-amount', '6.99');
        await settle(tester);
        await tapKey(tester, 'entry-review');
        expect(find.text(cedis('0.01')), findsOneWidget);
        expect(server.said, isEmpty);
        server.loseAnswer = true;
        await tapKey(tester, 'entry-confirm');
        expect(byKey('entry-error'), findsOneWidget);
        expect(find.text('Payment recorded.'), findsNothing);
        final request = server.last.body;
        expect(request['kind'], 'PAYMENT');
        expect(request['amountGhs'], '6.99');
        expect(request['expectedOutstandingGhs'], '7.00');
        expect(request['expectedBilledGhs'], '12.00');
        expect(request['expectedPaidGhs'], '5.00');
        expect(request['reference'], 'PAY-2');
        server.statement = {
          ...balance,
          'paidGhs': '11.99',
          'outstandingGhs': '0.01',
          'entries': [
            {
              ...payment,
              'id': 'entry1',
              'reference': 'PAY-2',
              'amountGhs': '6.99',
            },
            payment,
            invoice,
          ],
        };
        await tapKey(tester, 'entry-confirm');
        expect(server.said, hasLength(2));
        expect(server.last.body, request);
        expect(byKey('entry-confirm'), findsNothing);
        expect(find.text(cedis('0.01')), findsOneWidget);
      },
    );

    testWidgets(
      'an unconfirmed entry stays on review and a conflict requires a fresh statement',
      (tester) async {
        final server = _Shop()..statement = balance;
        await _show(tester, server, supplier);
        await tapKey(tester, 'statement-payment');
        await typeIn(tester, 'entry-amount', '7');
        await typeIn(tester, 'entry-reference', 'PAY-2');
        await tapKey(tester, 'entry-review');
        for (final wrong in [
          {'kind': 'INVOICE'},
          {'supplierId': 's2'},
          {'requestId': 'old'},
          {'reference': 'old'},
          {'amountGhs': '6.99'},
        ]) {
          server.entryReply = wrong;
          await tapKey(tester, 'entry-confirm');
          expect(byKey('entry-error'), findsOneWidget);
          expect(find.text('Payment recorded.'), findsNothing);
        }
        server.refuse = (409, 'BALANCE_CHANGED', 'Check the balance again.');
        await tapKey(tester, 'entry-confirm');
        expect(find.text('Check statement'), findsOneWidget);
        await tapKey(tester, 'entry-confirm');
        expect(server.said, hasLength(6));
        expect(byKey('statement-outstanding'), findsOneWidget);
      },
    );

    testWidgets('an unavailable statement cannot enable recording or removal', (
      tester,
    ) async {
      final server = _Shop()
        ..orders = []
        ..statement = {...balance, 'outstandingGhs': null};
      await _show(tester, server, supplier);
      expect(byKey('statement-invoice'), findsNothing);
      expect(byKey('statement-compare'), findsNothing);
      expect(byKey('supplier-remove'), findsNothing);
      expect(byKey('supplier-hide'), findsOneWidget);
      expect(find.text(cedis('0.00')), findsNothing);
    });

    test(
      'full totals survive a partial history, but malformed statements are rejected',
      () {
        final statement = {'supplierId': 's1', ...balance, 'hasMore': false};
        final partial = SupplierStatement.read({
          ...statement,
          'hasMore': true,
          'entries': [payment],
        }, 's1');
        expect(partial.outstanding, 700);
        expect(partial.hasMore, isTrue);
        for (final wrong in <Json>[
          {'supplierId': 's2'},
          {'outstandingGhs': '17.00'},
          {
            'entries': [payment],
          },
          {
            'entries': [
              invoice,
              {...payment, 'id': 'bill1'},
            ],
          },
          {
            'entries': [
              invoice,
              {...payment, 'kind': 'OTHER'},
            ],
          },
          {
            'entries': [
              invoice,
              {...payment, 'supplierId': 'another'},
            ],
          },
          {
            'entries': [
              invoice,
              {...payment, 'reference': 'PAY\t1'},
            ],
          },
        ]) {
          expect(
            () => SupplierStatement.read({...statement, ...wrong}, 's1'),
            throwsFormatException,
          );
        }
      },
    );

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
      final email = byKey('supplier-email');
      expect(tester.widget<SettingsRow>(email).onTap, isNull);
      await tester.ensureVisible(email);
      await tester.tapAt(tester.getCenter(email));
      await settle(tester);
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
