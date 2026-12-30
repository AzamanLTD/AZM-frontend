// Requires the disposable shop server and the preceding portal step.
// SHOP_STEP is sell, correct, restocked or serial-lookup.
import 'dart:async';

import 'package:azaman/models/business_models.dart';
import 'package:azaman/models/user_model.dart';
import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/providers/worker_provider.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/work/shop/stock_transfer_data.dart';
import 'package:azaman/assistant/stock_notebook.dart';
import 'package:azaman/assistant/stock_request.dart';
import 'package:azaman/work/shop/shop_data.dart';
import 'package:azaman/services/business_service.dart';
import 'package:azaman/work/shop/stock_overview.dart';
import 'package:azaman/work/shop/till_branch.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _lab = bool.fromEnvironment('SHOP_LAB');
const _step = String.fromEnvironment('SHOP_STEP');
const _origin = 'http://127.0.0.1:53119';
const _barcode = '6034000000017';
const _keeper = 2;
const _cashier = 3;
const _otherOwner = 4;

class _Switcher extends AuthProvider {
  @override
  User get user => User.fromJson({'id': '5', 'token': 'local'});
}

void main() {
  // Before the test binding replaces the HTTP client.
  final network = _lab ? http.Client() : null;
  TestWidgetsFlutterBinding.ensureInitialized();
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .setMockMethodCallHandler(
        const MethodChannel('plugins.it_nomads.com/flutter_secure_storage'),
        (_) async => null,
      );
  tearDownAll(() => network?.close());

  var worker = _cashier;
  var workplace = 'shop-lab';
  // Widget tests run on a fake clock. Hold their HTTP requests until the
  // test can run the real socket exchange outside that clock.
  final pending = <({http.Request request, Completer<http.Response> reply})>[];
  final api = ApiClient(
    client: MockClient((request) async {
      final uri = Uri.parse(_origin).replace(
        path: request.url.path,
        query: request.url.hasQuery ? request.url.query : null,
      );
      final staff = uri.path.startsWith('/api/business-os/');
      expect(staff, isTrue);
      expect(request.headers['x-azaman-business'], workplace);
      final outgoing = http.Request(request.method, uri)
        ..followRedirects = false
        ..headers.addAll({
          'x-azaman-business': workplace,
          'x-lab-user': '$worker',
          'Content-Type': 'application/json',
        })
        ..bodyBytes = request.bodyBytes;
      if (_step == 'serial-lookup') {
        final reply = Completer<http.Response>();
        pending.add((request: outgoing, reply: reply));
        return reply.future;
      }
      return http.Response.fromStream(await network!.send(outgoing));
    }),
  );
  final till = TillService(api, workplaceId: 'shop-lab');
  setUp(() => worker = _cashier);

  Matcher refused(int status, [String? code]) => throwsA(
    isA<ApiException>()
        .having((e) => e.statusCode, 'statusCode', status)
        .having((e) => e.code, 'code', code ?? anything),
  );
  Future<TillProduct> onShelf() async => (await till.shelf()).single;
  Future<StockItem> scan() async => (await till.lookup(_barcode))!;

  testWidgets(
    'look up a portal receipt only at the shop that took the delivery',
    (tester) async {
      worker = 5;
      SharedPreferences.setMockInitialValues({});
      Future<void> exchange(String path, int status) async {
        await tester.pump();
        final call = pending.single;
        pending.clear();
        expect(call.request.url.path, '/api/business-os/retail/$path');
        final response = await tester.runAsync(() async {
          return http.Response.fromStream(await network!.send(call.request));
        });
        expect(response!.statusCode, status);
        call.reply.complete(response);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));
      }

      for (final store in ['switch-first', 'switch-second']) {
        workplace = store;
        final access = StaffAccess(
          business: BusinessProfile.fromJson({
            'id': store,
            'bizId': 'BIZ-$store',
            'businessName': store,
            'category': 'RETAIL',
          }),
          permissions: {'retail.view'},
        );
        await tester.pumpWidget(
          ProviderScope(
            key: ValueKey(store),
            overrides: [
              themeProvider.overrideWith((_) => ThemeProvider()),
              authProvider.overrideWith((_) => _Switcher()),
              apiClientProvider.overrideWithValue(api),
              workBusinessIdProvider.overrideWithValue(store),
              staffAccessProvider.overrideWith((_) async => access),
              tillBranchProvider.overrideWith((ref, id) async => null),
            ],
            child: MaterialApp(
              home: Scaffold(
                body: SingleChildScrollView(
                  child: WorkStockOverview(store: store),
                ),
              ),
            ),
          ),
        );
        await tester.pump();
        await exchange('stock-overview', 200);
        await tester.tap(find.text('Find a serial number'));
        await tester.pump();
        await tester.enterText(
          find.byKey(const ValueKey('stock-serial-search')),
          'lab 002',
        );
        await tester.testTextInput.receiveAction(TextInputAction.search);
        final receivedHere = store == 'switch-first';
        await exchange('serials/lookup', receivedHere ? 200 : 404);
        if (receivedHere) {
          expect(
            find.textContaining('Black soap 100g · Lab 002'),
            findsOneWidget,
          );
          expect(find.textContaining('Outlet switch-first'), findsOneWidget);
          expect(find.textContaining('Purchase order '), findsOneWidget);
        } else {
          expect(
            find.text('No matching receipt at this shop.'),
            findsOneWidget,
          );
          expect(find.textContaining('Lab 002'), findsNothing);
          expect(find.textContaining('Outlet switch-first'), findsNothing);
        }
        expect(pending, isEmpty);
      }
    },
    skip: !_lab || _step != 'serial-lookup',
  );

  test(
    'confirm one scanned unit and return the other to its original shelf',
    () async {
      workplace = 'switch-first';
      worker = 5;
      final transfers = StockTransferApi(api, workplace);
      final initial = await transfers.load();
      final pendingTransfer = initial.transfers.single;
      expect(pendingTransfer.serialsRequired, isTrue);
      expect(pendingTransfer.remaining, 2);
      final receipt = TransferOrder.action(
        pendingTransfer,
        TransferAction.receive,
        1,
        serialNumbers: ['lab 002'],
      );
      final oneLeft = await transfers.submit(receipt);
      expect(oneLeft.remaining, 1);
      expect((await transfers.submit(receipt)).remaining, 1);
      await expectLater(
        transfers.submit(
          TransferOrder.action(
            oneLeft,
            TransferAction.sendBack,
            1,
            serialNumbers: ['Lab 002'],
          ),
        ),
        refused(409, 'SERIAL_UNAVAILABLE'),
      );
      final completed = await transfers.submit(
        TransferOrder.action(
          oneLeft,
          TransferAction.sendBack,
          1,
          serialNumbers: ['Lab 001'],
        ),
      );
      expect(completed.remaining, 0);
      final finalBoard = await transfers.load();
      expect(
        {for (final item in finalBoard.products) item.sku: item.stock},
        {'SOAP-A': 9, 'SOAP-B': 1},
      );
    },
    skip: !_lab || _step != 'serial-transfer',
  );

  test('sell three of what the portal stocked', () async {
    final product = await onShelf();
    expect(product.pesewas, 1250);
    expect(product.sellable, isTrue);
    expect(product.left, 10);
    final before = await scan();
    expect(before.id, product.id);
    expect(before.stock, 10);
    expect(before.reserved, 0);

    final basket = TillCart();
    addTearDown(basket.dispose);
    for (var i = 0; i < 3; i++) {
      expect(basket.add(product), isTrue);
    }
    final sale = basket.state;
    final terms = await till.cashTerms(sale.pesewas);
    expect(terms.available, isTrue);
    expect(terms.tax, 94);

    await expectLater(
      till.cash(lines: sale.lines, given: 3843, key: 'short-${sale.saleKey}'),
      refused(400, 'POS_INSUFFICIENT_CASH'),
    );
    expect((await scan()).stock, 10);

    final paid = await till.cash(
      lines: sale.lines,
      given: 5000,
      key: sale.saleKey,
    );
    expect(paid.pesewas, sale.pesewas + terms.tax!);
    expect(paid.tax, 94);
    expect(paid.change, 1156);
    final retried = await till.cash(
      lines: sale.lines,
      given: 5000,
      key: sale.saleKey,
    );
    expect(retried.orderRef, paid.orderRef);
    expect((await scan()).stock, 7);
    expect((await onShelf()).left, 7);

    // A cashier rings up; only stock staff read the history or set a figure.
    await expectLater(till.stockMovements(), refused(403));
    await expectLater(
      till.setCount(product.id, 99, expectedStockQty: 7),
      refused(403),
    );
    // Another shop's owner has no way in by naming this one.
    worker = _otherOwner;
    await expectLater(scan(), refused(403, 'BUSINESS_NOT_ALLOWED'));
    await expectLater(
      till.cash(lines: sale.lines, given: 5000, key: 'other-${sale.saleKey}'),
      refused(403, 'BUSINESS_NOT_ALLOWED'),
    );
    worker = _cashier;
    expect((await scan()).stock, 7);
  }, skip: !_lab || _step != 'sell');

  test('correct the figure the portal left, and sell out', () async {
    worker = _keeper;
    final low = (await till.lowStock()).single;
    expect(low.stock, 4);
    await expectLater(
      till.setCount(low.id, 5, expectedStockQty: 6),
      refused(409, 'STOCK_COUNT_CHANGED'),
    );
    expect((await scan()).stock, 4);
    final spoken = parseStockRequest('Shea butter down by one, three left')!;
    final review = StockReview.prepare(spoken, low)!;
    expect(review.after, 3);
    expect((await scan()).stock, 4);
    final saved = await review.confirm(till);
    await expectLater(review.confirm(till), refused(409));
    expect(saved.stock, 3);
    final moved = (await till.stockMovements()).movements;
    expect(
      [for (final m in moved) m.kind],
      ['ADJUST', 'SALE_TILL', 'COUNT', 'SALE_TILL', 'ADJUST'],
    );
    expect(moved.first.by, 'local2');
    expect(moved.first.lines.single.before, 4);
    expect(moved.first.lines.single.after, 3);
    expect(moved[2].lines.single.change, -1);

    worker = _cashier;
    final product = await onShelf();
    expect(product.left, 3);
    final basket = TillCart();
    addTearDown(basket.dispose);
    for (var i = 0; i < 3; i++) {
      expect(basket.add(product), isTrue);
    }
    expect(basket.add(product), isFalse);
    final last = basket.state;
    // A till with an old shelf cannot sell past the count.
    await expectLater(
      till.cash(
        lines: [TillLine(product, 4)],
        given: 10000,
        key: 'over-${last.saleKey}',
      ),
      refused(409, 'POS_INSUFFICIENT_STOCK'),
    );
    expect((await scan()).stock, 3);
    await till.cash(lines: last.lines, given: 5000, key: last.saleKey);
    expect((await scan()).stock, 0);
    final gone = await onShelf();
    expect(gone.soldOut, isTrue);
    expect(gone.sellable, isFalse);
    expect(gone.left, 0);
  }, skip: !_lab || _step != 'correct');

  test('sell again after the portal received a delivery', () async {
    final product = await onShelf();
    expect(product.sellable, isTrue);
    expect((await scan()).stock, 12);
    expect(product.left, 12);
    worker = _keeper;
    expect(await till.lowStock(), isEmpty);
    final received = (await till.stockMovements(
      kind: StockHistoryKind.received,
    )).movements.single;
    expect(received.kind, 'RECEIPT');
    expect(received.supplier, 'Local supplier');
    expect(received.lines.single.change, 12);
    expect(received.lines.single.packs, '2 packs of 6');
    expect(received.lines.single.before, 0);
    expect(received.lines.single.after, 12);

    // Reopen the till after the delivery. A lost checkout response must
    // not take the same unit twice from the newly replenished shelf.
    worker = _cashier;
    final basket = TillCart();
    addTearDown(basket.dispose);
    expect(basket.add(product), isTrue);
    final sale = basket.state;
    final paid = await till.cash(
      lines: sale.lines,
      given: 2000,
      key: sale.saleKey,
    );
    expect(paid.pesewas, 1281);
    expect(paid.change, 719);
    expect((await scan()).stock, 11);
    final again = await till.cash(
      lines: sale.lines,
      given: 2000,
      key: sale.saleKey,
    );
    expect(again.orderRef, paid.orderRef);
    expect((await onShelf()).left, 11);
  }, skip: !_lab || _step != 'restocked');
}
