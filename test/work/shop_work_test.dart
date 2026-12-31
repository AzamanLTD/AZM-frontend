// Work mode, Shop: the phone till, the stock list and the count, against the
// demo store (one set of products and counts, so the three screens agree).
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:azaman/demo/demo_server.dart';
import 'package:azaman/demo/demo_state.dart';
import 'package:azaman/demo/handlers/work_shop_handlers.dart';
import 'package:azaman/models/business_models.dart';
import 'package:azaman/models/user_model.dart';
import 'package:azaman/providers/auth_provider.dart';
import '../support/pickup_staff.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/providers/worker_provider.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/services/business_service.dart';
import 'package:azaman/services/socket_service.dart';
import 'package:azaman/work/shop/shop_data.dart';
import 'package:azaman/work/shop/work_pickups_tab.dart';
import 'package:azaman/work/shop/work_shop_tab.dart';
import 'package:azaman/work/shop/work_stock_tab.dart';
import 'package:azaman/work/shop/work_till_tab.dart';
import 'package:azaman/work/shop/till_branch.dart';
import 'package:azaman/work/work_tabs.dart';
import 'package:azaman/work/work_ui.dart';

ApiClient _demoApi() => ApiClient(
  client: MockClient((req) async {
    final path = req.url.path.replaceFirst(RegExp(r'^.*/api'), '');
    final endpoint = req.url.hasQuery ? '$path?${req.url.query}' : path;
    final body = req.body.isEmpty
        ? <String, dynamic>{}
        : Map<String, dynamic>.from(jsonDecode(req.body) as Map);
    final http.Response? res = switch (req.method) {
      'GET' => await DemoServer.get(endpoint),
      'POST' => await DemoServer.post(endpoint, body),
      'PATCH' => await DemoServer.patch(endpoint, body),
      _ => null,
    };
    return res ?? http.Response('{"success":false}', 404);
  }),
);

const _biz = 'AZB-SHOP01';

TillService _svc() => TillService(_demoApi());

Future<void> _frames(WidgetTester tester, [int n = 8]) async {
  for (var i = 0; i < n; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

Future<void> _real(WidgetTester tester, [int ms = 250]) =>
    tester.runAsync(() => Future<void>.delayed(Duration(milliseconds: ms)));

class _StockMember extends AuthProvider {
  @override
  User? user;

  void select(String id) {
    user = User.fromJson({
      'id': id,
      'username': id,
      'email': '$id@example.com',
      'role': 'USER',
    });
    notifyListeners();
  }
}

StaffAccess _access(Set<String> rights, {String shop = 'b1'}) => StaffAccess(
  business: BusinessProfile.fromJson({
    'id': shop,
    'bizId': _biz,
    'businessName': 'Madina Mart',
    'category': 'RETAIL',
  }),
  permissions: rights,
);

void main() {
  test(
    'cashiers sharing one shop tablet get separate outlets and baskets',
    () async {
      SharedPreferences.setMockInitialValues({
        'till_branch_b1': 'unattributed',
      });
      final member = _StockMember()..select('1');
      final scope = ProviderContainer(
        overrides: [authProvider.overrideWith((_) => member)],
      );
      addTearDown(scope.dispose);
      final branch = tillBranchProvider('b1');
      final cart = tillCartProvider('b1');
      scope.listen(branch, (_, _) {});
      scope.listen(cart, (_, _) {});
      expect(await scope.read(branch.future), isNull);
      await rememberTillBranch('b1', 'osu', operatorId: '1');
      scope.invalidate(branch);
      expect(await scope.read(branch.future), 'osu');
      final first = scope.read(cart.notifier);
      member.select('2');
      expect(await scope.read(branch.future), isNull);
      expect(scope.read(cart.notifier), isNot(same(first)));
      await rememberTillBranch('b1', 'tema', operatorId: '2');
      member.select('1');
      expect(await scope.read(branch.future), 'osu');
      expect(scope.read(cart.notifier), isNot(same(first)));
    },
  );

  test('reservations are already deducted and unknown holds stay unknown', () {
    StockItem row(int? held, {int? stock = 3}) =>
        StockItem.fromJson({'id': 'a', 'stockQty': stock, 'reservedQty': held});
    expect(row(5).stock, 3);
    expect(row(5).reservationLabel, 'Set aside for orders: 5');
    expect(row(0).reserved, 0);
    expect(row(null).reserved, isNull);
    expect(row(5, stock: null).reserved, isNull);
    expect(row(-1).reserved, isNull);
  });
  TestWidgetsFlutterBinding.ensureInitialized();
  const secureStorage = MethodChannel(
    'plugins.it_nomads.com/flutter_secure_storage',
  );
  setUp(() {
    DemoState.instance.reset();
    DemoState.instance.workMode = true;
    demoApproveAfter = const Duration(seconds: 7);
    SocketService.instance.disconnect();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(secureStorage, (call) async => null);
  });

  group('money and the basket', () {
    test('cedis are read exactly and unknown shows a dash', () {
      expect(pesewasOf('52.50'), 5250);
      expect(pesewasOf('5'), isNull);
      expect(pesewasOf(null), isNull);
      expect(ghsText(5250), contains('52.50'));
      expect(ghsText(null), '—');
      expect(ghsText(0), contains('0.00'));
    });

    test('add, count up, count down and the sale key', () {
      const water = TillProduct(
        id: 'a',
        name: 'Water',
        pesewas: 500,
        soldOut: false,
      );
      const gari = TillProduct(
        id: 'b',
        name: 'Gari',
        pesewas: 1800,
        soldOut: false,
        left: 2,
      );
      final cart = TillCart();
      expect(cart.add(water), isTrue);
      final k1 = cart.state.saleKey;
      expect(cart.add(water), isTrue);
      expect(
        cart.state.saleKey,
        isNot(k1),
        reason: 'a changed basket is a new sale',
      );
      expect(cart.state.pesewas, 1000);
      expect(cart.add(gari), isTrue);
      expect(cart.add(gari), isTrue);
      expect(cart.add(gari), isFalse, reason: 'only 2 left on the shelf');
      expect(cart.state.count, 4);
      cart.change(const TillLine(water, 1), -1);
      cart.change(const TillLine(water, 1), -1);
      expect(cart.state.lines.length, 1);
      cart.clear();
      expect(cart.state.isEmpty, isTrue);
    });

    test('a sold-out product and one with no cedi price are never added', () {
      const out = TillProduct(
        id: 'a',
        name: 'Bread',
        pesewas: 1200,
        soldOut: true,
      );
      const nope = TillProduct(
        id: 'b',
        name: 'Tin',
        pesewas: null,
        soldOut: false,
      );
      final cart = TillCart();
      expect(cart.add(out), isFalse);
      expect(cart.add(nope), isFalse);
      expect(cart.state.isEmpty, isTrue);
    });
  });

  group('the demo store', () {
    test('the shelf, a lookup and low stock agree', () async {
      final shelf = await _svc().shelf();
      expect(shelf.length, 12);
      expect(shelf.firstWhere((p) => p.name == 'Bread').soldOut, isTrue);
      final found = await _svc().lookup('6001002');
      expect(found?.name, 'Gari 1kg');
      expect(await _svc().lookup('0000000'), isNull);
      final low = await _svc().lowStock();
      expect(
        low.map((e) => e.name),
        containsAll(['Gari 1kg', 'Coke 50cl', 'Cooking oil 1l', 'Bread']),
      );
      expect(
        low.length,
        4,
        reason: 'Bread is out; Tin tomato is uncounted, not low',
      );
      final tin = await _svc().lookup('6001005');
      expect(tin?.stock, isNull, reason: 'not counted yet is unknown, never 0');
    });

    test(
      'a cash sale gives change, takes stock off, and a retry is the same sale',
      () async {
        final shelf = await _svc().shelf();
        final water = shelf.firstWhere((p) => p.name == 'Bottled water 75cl');
        final lines = [TillLine(water, 2)];
        final r = await _svc().cash(lines: lines, given: 2000, key: 'k1');
        expect(r.pesewas, 1000);
        expect(r.change, 1000);
        expect(r.orderRef, startsWith('POS-'));
        final again = await _svc().cash(lines: lines, given: 2000, key: 'k1');
        expect(again.orderRef, r.orderRef);
        final after = await _svc().lookup('6001001');
        expect(after?.stock, 46, reason: 'taken off once, not twice');
      },
    );

    test('short cash and too many units are refused in words', () async {
      final shelf = await _svc().shelf();
      final milo = shelf.firstWhere((p) => p.name == 'Milo 400g');
      final gari = shelf.firstWhere((p) => p.name == 'Gari 1kg');
      await expectLater(
        _svc().cash(lines: [TillLine(milo, 1)], given: 1000, key: 'k2'),
        throwsA(
          isA<ApiException>().having(
            (e) => e.message,
            'message',
            contains('Insufficient'),
          ),
        ),
      );
      await expectLater(
        _svc().cash(lines: [TillLine(gari, 5)], given: 99999, key: 'k3'),
        throwsA(
          isA<ApiException>().having(
            (e) => e.message,
            'message',
            contains('Only 4'),
          ),
        ),
      );
    });

    test(
      'a Mobile Money prompt waits, and only a server PAID is a sale',
      () async {
        demoApproveAfter = const Duration(milliseconds: 300);
        final shelf = await _svc().shelf();
        final rice = shelf.firstWhere((p) => p.name == 'Rice 5kg');
        await expectLater(
          _svc().startIntent(
            lines: [TillLine(rice, 1)],
            method: 'MOMO',
            phone: '12',
            key: 'x',
          ),
          throwsA(isA<ApiException>()),
        );
        final i = await _svc().startIntent(
          lines: [TillLine(rice, 1)],
          method: 'MOMO',
          phone: '0244123456',
          key: 'x1',
        );
        expect(i.waiting, isTrue);
        expect(i.customerLabel, contains('024 *** 3456'));
        expect((await _svc().intent(i.id)).waiting, isTrue);
        expect(
          (await _svc().lookup('6001006'))?.stock,
          15,
          reason: 'nothing is taken before payment',
        );
        await Future<void>.delayed(const Duration(milliseconds: 400));
        final paid = await _svc().intent(i.id);
        expect(paid.paid, isTrue);
        expect(paid.orderRef, startsWith('POS-'));
        expect((await _svc().lookup('6001006'))?.stock, 14);
        await expectLater(
          _svc().cancelIntent(i.id),
          throwsA(isA<ApiException>()),
        );
      },
    );

    test(
      'a waiting prompt can be cancelled and shows in the end-of-shift items',
      () async {
        final shelf = await _svc().shelf();
        final sugar = shelf.firstWhere((p) => p.name == 'Sugar 1kg');
        final i = await _svc().startIntent(
          lines: [TillLine(sugar, 1)],
          method: 'AZAMAN_CODE',
          key: 'x2',
        );
        expect(
          workShopOpenItems(DemoState.instance).join(' '),
          contains('1 payment prompt'),
        );
        await _svc().cancelIntent(i.id);
        expect((await _svc().intent(i.id)).status, 'CANCELLED');
        expect(
          workShopOpenItems(
            DemoState.instance,
          ).where((x) => x.contains('payment prompt')),
          isEmpty,
        );
      },
    );

    test(
      'a count is applied with the right, and sent to a manager without it',
      () async {
        final saved = await _svc().setCount('sp5', 12, expectedStockQty: null);
        expect(saved.stock, 12);
        expect((await _svc().lowStock()).length, 4);
        await _svc().sendCount('sp2', 20);
        expect(
          (await _svc().lookup('6001002'))?.stock,
          4,
          reason: 'a request changes nothing',
        );
      },
    );

    test('Shop access: rights decide which views a role sees', () {
      expect(
        shopViewsFor(_access({'orders.manage', 'retail.view', 'orders.view'})),
        [ShopView.till, ShopView.stock, ShopView.pickups],
      );
      expect(shopViewsFor(_access({'retail.view'})), [ShopView.stock]);
      expect(shopViewsFor(_access({'shifts.view'})), isEmpty);
    });
  });

  group('screens', () {
    Future<void> pump(WidgetTester tester, Widget child) async {
      tester.view.physicalSize = const Size(390, 2200);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      SharedPreferences.setMockInitialValues({});
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            themeProvider.overrideWith((ref) => ThemeProvider()),
            apiClientProvider.overrideWithValue(_demoApi()),
            if (child is WorkPickupsTab && child.canWork)
              authProvider.overrideWith((_) => PickupStaff()),
          ],
          child: MaterialApp(
            home: Scaffold(body: SingleChildScrollView(child: child)),
          ),
        ),
      );
      await _real(tester);
      await _frames(tester, 6);
    }

    testWidgets('a stock manager can look up counts without opening orders', (
      tester,
    ) async {
      final access = _access({'retail.view', 'retail.manage'});
      expect(shopViewsFor(access), [ShopView.stock]);
      await pump(
        tester,
        WorkShopSection(access: access, tone: WorkTone.of(null)),
      );
      final tab = tester.widget<WorkStockTab>(find.byType(WorkStockTab));
      expect(tab.canLookup, isTrue);
      expect(tab.canCount, isTrue);
      expect(find.text('Count'), findsOneWidget);
    });

    for (final change in ['permission', 'shop', 'account']) {
      testWidgets('stock: a changed $change invalidates an open count', (
        tester,
      ) async {
        final member = _StockMember()..select('1');
        final manager = _access({'retail.view', 'retail.manage'});
        final rights = StateProvider<StaffAccess>((_) => manager);
        SharedPreferences.setMockInitialValues({});
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              themeProvider.overrideWith((_) => ThemeProvider()),
              apiClientProvider.overrideWithValue(_demoApi()),
              authProvider.overrideWith((_) => member),
              staffAccessProvider.overrideWith(
                (ref) async => ref.watch(rights),
              ),
            ],
            child: MaterialApp(
              home: Scaffold(
                body: SingleChildScrollView(
                  child: Consumer(
                    builder: (_, ref, _) {
                      ref.watch(staffAccessProvider);
                      return WorkStockTab(
                        workplaceId: 'b1',
                        tone: WorkTone.of(null),
                        canCount: true,
                      );
                    },
                  ),
                ),
              ),
            ),
          ),
        );
        await _real(tester);
        await _frames(tester);
        final row = find.byKey(const ValueKey('stock-row-sp2'));
        final scope = ProviderScope.containerOf(
          tester.element(row),
          listen: false,
        );
        await tester.tap(row);
        await _frames(tester);
        expect(find.byKey(const ValueKey('count-save')), findsOneWidget);
        if (change == 'account') {
          member.select('2');
        } else {
          scope.read(rights.notifier).state = change == 'permission'
              ? _access({'retail.view'})
              : _access({'retail.view', 'retail.manage'}, shop: 'b2');
        }
        await _frames(tester);
        expect(find.byKey(const ValueKey('count-save')), findsNothing);
        expect(find.byKey(const ValueKey('count-value')), findsNothing);
        member.select('1');
        scope.read(rights.notifier).state = manager;
        await _frames(tester);
        expect(
          find.text('Access changed. Close and reopen Stock.'),
          findsOneWidget,
        );
        expect(find.byKey(const ValueKey('count-save')), findsNothing);
      });
    }

    testWidgets('till: search finds an item outside the rendered tiles', (
      tester,
    ) async {
      await pump(
        tester,
        ProviderScope(
          overrides: [
            workShelfProvider.overrideWith(
              (ref, key) async => [
                for (var i = 1; i <= 51; i++)
                  TillProduct(
                    id: 'item$i',
                    name: 'Food $i',
                    pesewas: 1500,
                    soldOut: false,
                  ),
              ],
            ),
          ],
          child: WorkTillTab(tone: WorkTone.of(null), bizId: _biz),
        ),
      );
      expect(find.text('Show more (24 of 51)'), findsOneWidget);
      expect(find.byKey(const ValueKey('till-tile-item51')), findsNothing);
      await tester.tap(find.text('Show more (24 of 51)'));
      await tester.pump();
      expect(find.text('Show more (48 of 51)'), findsOneWidget);
      await tester.enterText(
        find.byKey(const ValueKey('till-search')),
        'Food 51',
      );
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('till-tile-item51')));
      await tester.pump();
      expect(find.byKey(const ValueKey('till-line-item51')), findsOneWidget);
    });
    testWidgets(
      'till: tiles add to the basket and cash records a sale with change',
      (tester) async {
        await pump(
          tester,
          WorkTillTab(demo: true, tone: WorkTone.of(null), bizId: _biz),
        );
        expect(find.text('Bottled water 75cl'), findsOneWidget);
        await tester.tap(find.byKey(const ValueKey('till-tile-sp1')));
        await tester.tap(find.byKey(const ValueKey('till-tile-sp1')));
        await tester.tap(find.byKey(const ValueKey('till-tile-sp3')));
        await tester.pump();
        expect(find.byKey(const ValueKey('till-total')), findsOneWidget);
        expect(
          tester.widget<Text>(find.byKey(const ValueKey('till-total'))).data,
          contains('52.50'),
        );
        await tester.tap(find.byKey(const ValueKey('till-charge')));
        await _frames(tester);
        expect(find.byKey(const ValueKey('tender-total')), findsOneWidget);
        await tester.tap(find.byKey(const ValueKey('tender-cash')));
        await _frames(tester);
        await tester.tap(find.byKey(const ValueKey('cash-chip-GH₵ 100')));
        await tester.pump();
        expect(
          tester.widget<Text>(find.byKey(const ValueKey('cash-change'))).data,
          contains('47.50'),
        );
        await tester.tap(find.byKey(const ValueKey('cash-confirm')));
        await _real(tester);
        await _frames(tester);
        expect(find.byKey(const ValueKey('intent-paid')), findsOneWidget);
        expect(find.byKey(const ValueKey('receipt-ref')), findsOneWidget);
        expect(
          tester.widget<Text>(find.byKey(const ValueKey('receipt-cash'))).data,
          contains('47.50'),
        );
        await tester.tap(find.byKey(const ValueKey('receipt-new')));
        await _frames(tester);
        expect(
          find.byKey(const ValueKey('till-total')),
          findsNothing,
          reason: 'a new sale starts empty',
        );
      },
    );

    testWidgets(
      'till: a sold-out product and an unknown code say so and add nothing',
      (tester) async {
        await pump(
          tester,
          WorkTillTab(demo: true, tone: WorkTone.of(null), bizId: _biz),
        );
        await tester.tap(find.byKey(const ValueKey('till-tile-sp12')));
        await tester.pump();
        expect(find.text('Bread is sold out.'), findsOneWidget);
        await tester.enterText(
          find.byKey(const ValueKey('till-search')),
          '9999999',
        );
        await tester.testTextInput.receiveAction(TextInputAction.search);
        await _real(tester);
        await _frames(tester, 3);
        expect(
          find.textContaining('No product in this store has the code 9999999'),
          findsOneWidget,
        );
        expect(find.byKey(const ValueKey('till-total')), findsNothing);
      },
    );

    testWidgets('till: a typed barcode adds the product', (tester) async {
      await pump(
        tester,
        WorkTillTab(demo: true, tone: WorkTone.of(null), bizId: _biz),
      );
      await tester.enterText(
        find.byKey(const ValueKey('till-search')),
        '6001003',
      );
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await _real(tester);
      await _frames(tester, 3);
      expect(find.byKey(const ValueKey('till-line-sp3')), findsOneWidget);
    });

    testWidgets(
      'till: icon-only controls have spoken names and steppers are 48 points',
      (tester) async {
        final semantics = tester.ensureSemantics();
        await pump(
          tester,
          WorkTillTab(demo: true, tone: WorkTone.of(null), bizId: _biz),
        );
        // The scan button is only an icon, so it must say what it does.
        expect(find.bySemanticsLabel('Scan a barcode'), findsOneWidget);
        // A tile reads as one phrase: the name, then the price or the reason.
        expect(
          find.bySemanticsLabel('Bottled water 75cl, GH\u20B5\u00A05.00'),
          findsOneWidget,
        );
        expect(find.bySemanticsLabel('Bread, sold out'), findsOneWidget);

        await tester.tap(find.byKey(const ValueKey('till-tile-sp1')));
        await tester.pump();
        expect(
          find.bySemanticsLabel('Add one Bottled water 75cl'),
          findsOneWidget,
        );
        expect(
          find.bySemanticsLabel('Remove one Bottled water 75cl'),
          findsOneWidget,
        );
        for (final key in const ['till-minus-sp1', 'till-plus-sp1']) {
          final size = tester.getSize(find.byKey(ValueKey(key)));
          expect(size.width, greaterThanOrEqualTo(kMinInteractiveDimension));
          expect(size.height, greaterThanOrEqualTo(kMinInteractiveDimension));
        }
        await tester.tap(find.byKey(const ValueKey('till-plus-sp1')));
        await tester.pump();
        expect(find.text('Bottled water 75cl ×2'), findsOneWidget);
        await tester.tap(find.byKey(const ValueKey('till-minus-sp1')));
        await tester.pump();
        expect(find.text('Bottled water 75cl ×1'), findsOneWidget);

        // The tender sheet's close and back arrows say where they go.
        await tester.tap(find.byKey(const ValueKey('till-charge')));
        await _frames(tester);
        expect(find.byTooltip('Close, keep the basket'), findsOneWidget);
        await tester.tap(find.byKey(const ValueKey('tender-cash')));
        await _frames(tester);
        expect(find.byTooltip('Back to payment methods'), findsOneWidget);
        semantics.dispose();
      },
    );

    testWidgets(
      'till: a MoMo prompt waits (not paid) and turns to Paid only when the server says',
      (tester) async {
        demoApproveAfter = const Duration(milliseconds: 600);
        await pump(
          tester,
          WorkTillTab(
            demo: true,
            tone: WorkTone.of(null),
            bizId: _biz,
            poll: const Duration(milliseconds: 100),
          ),
        );
        await tester.tap(find.byKey(const ValueKey('till-tile-sp6')));
        await tester.pump();
        await tester.tap(find.byKey(const ValueKey('till-charge')));
        await _frames(tester);
        await tester.tap(find.byKey(const ValueKey('tender-momo')));
        await _frames(tester, 3);
        await tester.enterText(
          find.byKey(const ValueKey('momo-phone')),
          '0244123456',
        );
        await tester.tap(find.byKey(const ValueKey('momo-send')));
        await _real(tester, 100);
        await _frames(tester, 3);
        expect(find.byKey(const ValueKey('intent-waiting')), findsOneWidget);
        expect(find.byKey(const ValueKey('intent-paid')), findsNothing);
        await _real(tester, 800);
        await tester.pump(const Duration(milliseconds: 150));
        await _real(tester, 200);
        await _frames(tester, 4);
        expect(find.byKey(const ValueKey('intent-paid')), findsOneWidget);
        expect(find.byKey(const ValueKey('intent-waiting')), findsNothing);
      },
    );

    testWidgets('till: cancelling a prompt charges nothing', (tester) async {
      await pump(
        tester,
        WorkTillTab(demo: true, tone: WorkTone.of(null), bizId: _biz),
      );
      await tester.tap(find.byKey(const ValueKey('till-tile-sp9')));
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('till-charge')));
      await _frames(tester);
      await tester.tap(find.byKey(const ValueKey('tender-azaman')));
      await _real(tester, 100);
      await _frames(tester, 3);
      expect(find.byKey(const ValueKey('intent-qr')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('intent-cancel')));
      await _real(tester, 100);
      await _frames(tester, 3);
      expect(find.textContaining('Nothing was charged'), findsOneWidget);
      expect(find.byKey(const ValueKey('intent-paid')), findsNothing);
    });

    testWidgets(
      'stock: the low list, an uncounted product as a dash, and a saved count',
      (tester) async {
        await pump(
          tester,
          WorkStockTab(demo: true, tone: WorkTone.of(null), canCount: true),
        );
        expect(find.text('Low 4'), findsOneWidget);
        expect(
          tester.widget<Text>(find.byKey(const ValueKey('stock-qty-sp2'))).data,
          '4',
        );
        await tester.tap(find.byKey(const ValueKey('stock-row-sp2')));
        await _frames(tester);
        await tester.tap(find.byKey(const ValueKey('count-plus')));
        await tester.tap(find.byKey(const ValueKey('count-plus')));
        await tester.tap(find.byKey(const ValueKey('count-plus')));
        await tester.tap(find.byKey(const ValueKey('count-plus')));
        await tester.tap(find.byKey(const ValueKey('count-plus')));
        await tester.tap(find.byKey(const ValueKey('count-plus')));
        await tester.tap(find.byKey(const ValueKey('count-plus')));
        await tester.pump();
        await tester.tap(find.byKey(const ValueKey('count-save')));
        await _real(tester);
        await _frames(tester);
        expect(
          find.text('Low 3'),
          findsOneWidget,
          reason: 'Gari is now 4+7 and no longer low',
        );
        await tester.tap(find.byKey(const ValueKey('stock-seg-count')));
        await tester.pump();
        await tester.enterText(
          find.byKey(const ValueKey('stock-code')),
          '6001005',
        );
        await tester.tap(find.byKey(const ValueKey('stock-find')));
        await _real(tester);
        await _frames(tester, 3);
        expect(find.text('Not counted yet'), findsOneWidget);
        await tester.tap(find.byKey(const ValueKey('stock-found')));
        await _frames(tester);
        final field = find.byKey(const ValueKey('count-value'));
        expect(tester.widget<TextField>(field).controller!.text, isEmpty);
        await tester.enterText(field, '1000001');
        await tester.pump();
        expect(find.text('Up to 1,000,000'), findsOneWidget);
        await tester.enterText(field, '120');
        await tester.pump();
        expect(tester.widget<TextField>(field).controller!.text, '120');
        await tester.tap(find.byKey(const ValueKey('count-minus')));
        await tester.pump();
        expect(tester.widget<TextField>(field).controller!.text, '119');
        Navigator.of(tester.element(field)).pop();
        await _frames(tester);
        expect(
          tester.widget<Text>(find.byKey(const ValueKey('stock-qty-sp5'))).data,
          '—',
        );
      },
    );

    testWidgets(
      'stock: without the right the count goes to a manager and says so',
      (tester) async {
        await pump(
          tester,
          WorkStockTab(demo: true, tone: WorkTone.of(null), canCount: false),
        );
        await tester.tap(find.byKey(const ValueKey('stock-row-sp4')));
        await _frames(tester);
        expect(find.text('Send count to manager'), findsOneWidget);
        await tester.tap(find.byKey(const ValueKey('count-save')));
        await _real(tester);
        await _frames(tester);
        expect(find.textContaining('sent to a manager'), findsOneWidget);
      },
    );

    testWidgets(
      'the Shop Work tab shows Till, Stock and Pickups for a role with all three',
      (tester) async {
        tester.view.physicalSize = const Size(390, 2200);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);
        SharedPreferences.setMockInitialValues({});
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              themeProvider.overrideWith((ref) => ThemeProvider()),
              apiClientProvider.overrideWithValue(_demoApi()),
              staffAccessProvider.overrideWith(
                (ref) async =>
                    _access({'orders.manage', 'orders.view', 'retail.view'}),
              ),
            ],
            child: MaterialApp(
              home: Scaffold(
                body: SizedBox(
                  height: 2000,
                  child: WorkToolsTab(
                    workplace: const Workplace(
                      id: 'shop',
                      businessName: 'Madina Mart',
                      vertical: 'Shop',
                      roleLabel: 'Cashier',
                    ),
                    tone: WorkTone.of(null),
                    bottomInset: 0,
                  ),
                ),
              ),
            ),
          ),
        );
        await _real(tester);
        await _frames(tester);
        expect(find.byKey(const ValueKey('shop-view-till')), findsOneWidget);
        expect(find.byKey(const ValueKey('shop-view-stock')), findsOneWidget);
        expect(find.byKey(const ValueKey('shop-view-pickups')), findsOneWidget);
        await tester.tap(find.byKey(const ValueKey('shop-view-pickups')));
        await _real(tester);
        await _frames(tester);
        expect(
          find.byKey(const ValueKey('pickups-seg-collect')),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'pickups: seeded orders, a wrong code is refused, the right code hands over',
      (tester) async {
        await pump(
          tester,
          WorkPickupsTab(tone: WorkTone.of(null), canWork: true),
        );
        expect(find.text('To collect 3'), findsOneWidget);
        expect(find.text('Packing 2'), findsOneWidget);
        await tester.tap(
          find.byKey(const ValueKey('pickup-handover-ord-mm-mm-2217')),
        );
        await _frames(tester);
        await tester.enterText(
          find.byKey(const ValueKey('handover-code')),
          '000000',
        );
        await tester.tap(find.byKey(const ValueKey('handover-confirm')));
        await _real(tester);
        await _frames(tester, 3);
        expect(find.byKey(const ValueKey('handover-error')), findsOneWidget);
        await tester.enterText(
          find.byKey(const ValueKey('handover-code')),
          '482915',
        );
        await tester.tap(find.byKey(const ValueKey('handover-confirm')));
        await _real(tester);
        await _frames(tester);
        await _real(tester);
        await _frames(tester, 3);
        expect(
          find.text('To collect 2'),
          findsOneWidget,
          reason: 'collected only after the server accepted the code',
        );
      },
    );

    testWidgets('pickups: packing moves one step at a time', (tester) async {
      await pump(
        tester,
        WorkPickupsTab(tone: WorkTone.of(null), canWork: true),
      );
      await tester.tap(find.byKey(const ValueKey('pickups-seg-packing')));
      await tester.pump();
      expect(find.text('Accept'), findsOneWidget);
      expect(find.text('Mark packed'), findsOneWidget);
      await tester.tap(find.text('Mark packed'));
      await _real(tester);
      await _frames(tester, 4);
      expect(find.text('Mark ready'), findsOneWidget);
    });

    testWidgets('pickups: the segments read the store orders', (tester) async {
      await pump(
        tester,
        WorkPickupsTab(tone: WorkTone.of(null), canWork: true),
      );
      expect(find.byKey(const ValueKey('pickups-seg-collect')), findsOneWidget);
      expect(find.byKey(const ValueKey('pickups-seg-packing')), findsOneWidget);
      expect(find.byKey(const ValueKey('pickups-seg-done')), findsOneWidget);
    });
  });
}
