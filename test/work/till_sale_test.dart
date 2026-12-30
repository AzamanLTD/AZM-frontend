// A sale at the counter: the branch is asked once, a size is chosen, a note is
// written, the sale says all of it, and it can be undone with a reason.

import 'package:azaman/marketplace/shop/shop_fulfilment.dart'
    show shopBranchesProvider;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:azaman/work/shop/shop_data.dart' show tillDoorProvider;
import 'package:azaman/work/shop/till_sales.dart';
import 'package:azaman/work/shop/work_till_tab.dart';
import 'package:azaman/work/work_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/business_page_harness.dart';
import '../support/shop_server.dart';
import '../support/unlock_test_support.dart';

const _shirt = {
  'id': 'shirt',
  'name': 'Kente shirt',
  'priceGhs': '120.00',
  'variants': [
    {
      'name': 'Size',
      'options': ['S', 'M'],
    },
  ],
  'countedGroup': 'Size',
  'stockBySize': [
    {'name': 'S', 'left': 0},
    {'name': 'M', 'left': 2},
  ],
};

class _Shop extends ShopServer {
  _Shop({super.rights, super.owner = false}) {
    goods = [
      _shirt,
      {'id': 'soap', 'name': 'Soap', 'priceGhs': '5.00'},
    ];
  }

  @override
  Json get facts => const {'id': 'b1', 'bizId': 'BIZ-1'};

  @override
  Answer read(String path, Map<String, String> query) =>
      path == '/pos/orders/s1/receipt'
      ? (
          200,
          {
            'receipt': {'url': 'https://azaman.tech/r/abc', 'kept': true},
          },
        )
      : super.read(path, query);
}

class _ScopedShop extends _Shop {
  _ScopedShop(this.assigned) : super(rights: const ['orders.manage']) {
    branches = twoBranches;
  }

  List<Json> assigned;
  @override
  Answer read(String path, Map<String, String> query) {
    final answer = super.read(path, query);
    if (path != '/pos/settlement' || query['includeBranches'] != '1') {
      return answer;
    }
    return (
      answer.$1,
      {...answer.$2, 'branches': assigned, 'branchRequired': true},
    );
  }
}

Future<FakePhone> _show(
  WidgetTester tester,
  ShopServer server, {
  bool sure = true,
  double text = 1,
  Size size = const Size(390, 1500),
  Widget? page,
}) async {
  final phone = FakePhone(answer: sure);
  await showPage(
    tester,
    server,
    page ??
        Scaffold(
          body: SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: WorkTillTab(
              tone: WorkTone.of(null),
              bizId: 'BIZ-1',
              workplaceId: 'b1',
            ),
          ),
        ),
    text: text,
    size: size,
    more: unlockedBy(phone),
  );
  await settle(tester);
  return phone;
}

void main() {
  testWidgets('fresh cash terms reject a revoked branch before cash entry', (
    tester,
  ) async {
    final server = _ScopedShop([twoBranches.last]);
    await _show(tester, server);
    await tapKey(tester, 'till-branch-tema');
    await tapKey(tester, 'till-tile-soap');
    server.assigned = [twoBranches.first];
    await tapKey(tester, 'till-charge');
    expect(byKey('tender-cash'), findsNothing);
    await tester.tap(find.text('Till access changed. Check branches again'));
    await settle(tester);
    expect(byKey('till-branch-tema'), findsNothing);
    expect(byKey('till-branch-osu'), findsOneWidget);
    expect(server.said.where((s) => s.path == '/pos/order'), isEmpty);
  });

  testWidgets(
    'a scoped cashier selects even one assigned outlet before seeing its stock',
    (tester) async {
      final server = _ScopedShop([twoBranches.last]);
      await _show(tester, server);
      expect(byKey('till-branch-osu'), findsNothing);
      expect(byKey('till-branch-tema'), findsOneWidget);
      expect(server.said.where((r) => r.path == '/pos/products'), isEmpty);
      await tapKey(tester, 'till-branch-tema');
      expect(byKey('till-tile-soap'), findsOneWidget);
      await tapKey(tester, 'till-tile-soap');
      await tapKey(tester, 'till-charge');
      await tapKey(tester, 'tender-cash');
      await tapKey(tester, 'cash-chip-Exact');
      server.assigned = [];
      // The till reads permissions from the settlement response itself.
      ProviderScope.containerOf(
        tester.element(find.byType(WorkTillTab)),
        listen: false,
      ).invalidate(tillDoorProvider('b1'));
      await settle(tester);
      await tapKey(tester, 'cash-confirm');
      expect(server.said.where((r) => r.path == '/pos/order'), isEmpty);
    },
  );

  testWidgets('no outlet grant cannot be mistaken for unrestricted access', (
    tester,
  ) async {
    final server = _ScopedShop([]);
    await _show(tester, server);
    expect(find.textContaining('No branch assigned'), findsOneWidget);
    expect(server.said.where((r) => r.path == '/pos/products'), isEmpty);
    expect(byKey('till-which-branch'), findsNothing);
  });

  testWidgets(
    'a duplicate outlet grant does not fall back to all store locations',
    (tester) async {
      final server = _ScopedShop([twoBranches.first, twoBranches.first]);
      await _show(tester, server);
      expect(find.textContaining('Could not check branches'), findsOneWidget);
      expect(server.said.where((r) => r.path == '/pos/products'), isEmpty);
    },
  );

  for (final owner in [true, false]) {
    testWidgets(
      'a removed branch cannot take a sale from an open cash sheet (owner: $owner)',
      (tester) async {
        final server = _Shop(owner: owner, rights: const ['orders.manage'])
          ..branches = twoBranches;
        await _show(tester, server);
        await tapKey(tester, 'till-branch-tema');
        final scope = ProviderScope.containerOf(
          tester.element(find.byType(WorkTillTab)),
          listen: false,
        );
        await tapKey(tester, 'till-tile-soap');
        await tapKey(tester, 'till-charge');
        await tapKey(tester, 'tender-cash');
        await tapKey(tester, 'cash-chip-Exact');
        server.branches = [twoBranches.first];
        scope.invalidate(shopBranchesProvider('b1'));
        await settle(tester);
        await tapKey(tester, 'cash-confirm');
        expect(find.textContaining('The till changed'), findsOneWidget);
        expect(server.said.where((r) => r.path == '/pos/order'), isEmpty);
        Navigator.of(tester.element(byKey('cash-confirm'))).pop();
        await settle(tester);
        expect(byKey('till-which-branch'), findsOneWidget);
        expect(byKey('till-branch-tema'), findsNothing);
        await tapKey(tester, 'till-branch-osu');
        expect(byKey('till-line-soap'), findsNothing);
        expect(byKey('till-tile-soap'), findsOneWidget);
      },
    );
  }
  testWidgets('the branch, the size and the note reach the sale', (
    tester,
  ) async {
    final server = _Shop(rights: const ['orders.manage'])
      ..branches = twoBranches;
    await _show(tester, server);
    expect(byKey('till-which-branch'), findsOneWidget);
    expect(byKey('till-tile-shirt'), findsNothing);
    await tapKey(tester, 'till-branch-tema');
    expect(find.text('Selling at Tema'), findsOneWidget);
    expect(server.reads.last, contains('tema'));

    await tapKey(tester, 'till-tile-shirt');
    expect(find.text('Sold out'), findsOneWidget);
    await tapKey(tester, 'choice-S');
    expect(find.text('Which size?'), findsOneWidget, reason: 'S is gone');
    await tapKey(tester, 'choice-M');
    expect(byKey('till-line-shirt-M'), findsOneWidget);
    await tapKey(tester, 'till-note-shirt-M');
    await typeIn(tester, 'line-note', 'Fold it as a gift');
    await tapKey(tester, 'line-note-save');
    expect(find.textContaining('Fold it as a gift'), findsOneWidget);

    await tapKey(tester, 'till-charge');
    await tapKey(tester, 'tender-cash');
    await tapKey(tester, 'cash-chip-Exact');
    server.answer = {
      'order': {'id': 's1', 'orderRef': 'POS-1', 'status': 'COMPLETED'},
      'currency': 'GHS',
      'computedGrand': '120.00',
      'change': '0.00',
    };
    await tapKey(tester, 'cash-confirm');
    expect(server.said, hasLength(1));
    expect(server.last.path, '/pos/order');
    expect(server.last.body..remove('idempotencyKey'), {
      'items': [
        {
          'productId': 'shirt',
          'qty': 1,
          'variants': {'Size': 'M'},
          'note': 'Fold it as a gift',
        },
      ],
      'paymentMethod': 'CASH',
      'cashGiven': '120.00',
      'locationId': 'tema',
    });
    expect(byKey('receipt-new'), findsOneWidget);
    expect(byKey('receipt-undo'), findsNothing, reason: 'no right to refund');
  });

  testWidgets('no more is sold than is left of a size', (tester) async {
    final server = _Shop(rights: const ['orders.manage']);
    await _show(tester, server);
    for (var i = 0; i < 3; i++) {
      await tapKey(tester, 'till-tile-shirt');
      await tapKey(tester, 'choice-M');
    }
    expect(find.text('Kente shirt ×2'), findsOneWidget);
    expect(find.textContaining('all the shelf has'), findsOneWidget);
  });

  group('an earlier sale', () {
    _Shop shop(List<String> rights) => _Shop(rights: rights)
      ..sales = [
        {
          'id': 's1',
          'orderRef': 'POS-1',
          'currency': 'GHS',
          'amountGhs': '240',
          'createdAt': '2026-12-25T10:00:00Z',
          'tillCustomer': {'name': 'Ama', 'pictureUrl': null},
          'items': [
            {'name': 'Kente shirt', 'quantity': 2},
          ],
        },
        {'id': 'o1', 'orderRef': 'ORD-1', 'items': <Json>[]},
      ];

    testWidgets('is undone with a reason and proof, once', (tester) async {
      final server = shop(const ['orders.manage', 'orders.refund']);
      final phone = await _show(tester, server);
      await tapKey(tester, 'till-sales');
      expect(byKey('till-sale-o1'), findsNothing, reason: 'not a till sale');
      await tapKey(tester, 'till-sale-s1');
      await tapKey(tester, 'sale-undo');
      await tapKey(tester, 'undo-why-Wrong price');
      server.answer = {
        'order': {'id': 's1', 'status': 'CANCELLED'},
        'giveBackGhs': '240.00',
        'putBack': [
          {'name': 'Kente shirt', 'size': 'M', 'units': 2},
        ],
        'countByHand': [
          {'name': 'Ribbon', 'units': 1},
        ],
      };
      await tester.tap(byKey('undo-do'));
      await tester.tap(byKey('undo-do'), warnIfMissed: false);
      await settle(tester);
      expect(phone.asked, 1);
      expect(server.said, hasLength(1));
      expect(server.last.path, '/pos/orders/s1/undo');
      expect(server.last.body, {'reason': 'Wrong price'});
      expect(find.textContaining('240.00 back'), findsOneWidget);
      expect(find.text('2 × Kente shirt, M'), findsOneWidget);
      expect(find.text('1 × Ribbon'), findsOneWidget);
      await tapKey(tester, 'undo-close');
      expect(byKey('till-sale-s1'), findsNothing);
    });

    testWidgets('a refusal is said and the sale stays', (tester) async {
      final server = shop(const ['orders.manage', 'orders.refund']);
      await _show(tester, server, page: const TillSalesPage(workplaceId: 'b1'));
      await tapKey(tester, 'till-sale-s1');
      await tapKey(tester, 'sale-undo');
      await tapKey(tester, 'undo-why-Wrong price');
      server.refuse = (409, 'SALE_NOT_UNDOABLE', 'This sale cannot be undone.');
      await tapKey(tester, 'undo-do');
      expect(find.text('This sale cannot be undone.'), findsOneWidget);
    });

    testWidgets('who may not give money back only looks', (tester) async {
      final server = shop(const ['orders.manage']);
      await _show(tester, server, page: const TillSalesPage(workplaceId: 'b1'));
      await tapKey(tester, 'till-sale-s1');
      expect(byKey('receipt-on-phone'), findsOneWidget);
      expect(find.text('The receipt is on Ama’s phone.'), findsOneWidget);
      expect(byKey('sale-undo'), findsNothing);
    });
  });

  testWidgets('it fits a small phone with large text', (tester) async {
    final server = _Shop(rights: const ['*'])..branches = twoBranches;
    await _show(tester, server, text: 1.6, size: const Size(320, 700));
    await tapKey(tester, 'till-branch-osu');
    await tapKey(tester, 'till-tile-shirt');
    await tapKey(tester, 'choice-M');
    await tapKey(tester, 'till-sales');
    expect(tester.takeException(), isNull);
  });
}
