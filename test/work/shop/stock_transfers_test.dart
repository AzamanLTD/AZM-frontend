import 'dart:convert';

import 'package:azaman/models/business_models.dart';
import 'package:azaman/models/user_model.dart';
import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/providers/worker_provider.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/services/business_service.dart';
import 'package:azaman/work/shop/shop_data.dart';
import 'package:azaman/work/shop/stock_transfer_data.dart';
import 'package:azaman/work/shop/till_branch.dart';
import 'package:azaman/work/shop/work_stock_tab.dart';
import 'package:azaman/work/work_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

const _a = {
  'id': 'origin',
  'locationId': 'town',
  'locationLabel': 'Town',
  'name': 'Shirt',
  'sku': 'A1',
  'barcode': '0123',
  'sizeGroup': 'tops',
  'stockQty': 8,
  'sizes': [
    {'name': 'M', 'left': 3},
    {'name': 'S', 'left': 5},
  ],
};
const _b = {
  'name': 'Shirt',
  'barcode': '0123',
  'sizeGroup': 'tops',
  'id': 'target',
  'locationId': 'hill',
  'locationLabel': 'Hill',
  'sku': 'B1',
  'stockQty': 0,
  'sizes': [
    {'name': 'S', 'left': 0},
    {'name': 'M', 'left': 0},
  ],
};
const _transfer = {
  'id': 'move',
  'productName': 'Shirt',
  'fromLocationId': 'town',
  'toLocationId': 'hill',
  'fromLabel': 'Town',
  'toLabel': 'Hill',
  'fromProductId': 'origin',
  'toProductId': 'target',
  'fromSku': 'A1',
  'toSku': 'B1',
  'barcode': '0123',
  'sizeGroup': 'tops',
  'size': 'M',
  'quantity': 3,
  'receivedQty': 0,
  'returnedQty': 0,
  'remainingQty': 3,
  'createdAt': '2026-12-12T09:30:00Z',
  'updatedAt': '2026-12-12T09:30:00Z',
};
typedef _Map = Map<String, dynamic>;
http.Response _ok(_Map data) => http.Response.bytes(
  utf8.encode(
    jsonEncode({'success': true, 'businessProfileId': 'shop', ...data}),
  ),
  200,
);

class _Api extends ApiClient {
  int loads = 0;
  final lookups = <Uri>[];
  int? lookupError;
  _Map product = _a;
  int? fail;
  _Map? transfer;
  String store = 'shop';
  final calls = <({String path, _Map body, String? key, String? store})>[];
  @override
  Future<http.Response> get(
    String endpoint, {
    Map<String, String>? headers,
    bool requireAuth = true,
  }) async {
    final uri = Uri.parse(endpoint);
    if (uri.path.endsWith('/products/lookup')) {
      lookups.add(uri);
      expect(headers?['x-azaman-business'], 'shop');
      if (uri.queryParameters.containsKey('barcode') && lookupError != null) {
        throw ApiException(
          statusCode: lookupError!,
          message: 'failed',
          code: 'AMBIGUOUS_BARCODE',
        );
      }
      return _ok(product);
    }
    if (endpoint != StockTransferApi.path) return _ok({'items': []});
    loads++;
    expect(headers?['x-azaman-business'], 'shop');
    return _ok({
      'businessProfileId': store,
      'products': [_a, _b],
      'transfers': [?transfer],
    });
  }

  @override
  Future<http.Response> post(
    String endpoint,
    _Map body, {
    Map<String, String>? headers,
    bool requireAuth = true,
    String? idempotencyKey,
  }) async {
    calls.add((
      path: endpoint,
      body: body,
      key: idempotencyKey,
      store: headers?['x-azaman-business'],
    ));
    if (fail != null) throw ApiException(statusCode: fail!, message: 'failed');
    return _ok({
      'transfer': transfer,
      'requestId': body['requestId'],
      'replayed': calls.length > 1,
    });
  }
}

class _Auth extends AuthProvider {
  @override
  User get user => User.fromJson({'id': 'staff', 'token': 'test'});
}

StaffAccess _access({bool allowed = true, String store = 'shop'}) =>
    StaffAccess(
      business: BusinessProfile.fromJson({
        'id': store,
        'bizId': 'BIZ-$store',
        'businessName': store,
        'category': 'RETAIL',
      }),
      permissions: {'retail.view', if (allowed) 'retail.manage'},
    );

final _accessState = StateProvider((ref) => _access());
final _currentStore = StateProvider((ref) => 'shop');
final _branch = StateProvider((ref) => 'town');

Future<void> _pump(WidgetTester tester, _Api api) async {
  tester.view.physicalSize = const Size(320, 2400);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  SharedPreferences.setMockInitialValues({});
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        themeProvider.overrideWith((_) => ThemeProvider()),
        authProvider.overrideWith((_) => _Auth()),
        apiClientProvider.overrideWithValue(api),
        workBusinessIdProvider.overrideWith((ref) => ref.watch(_currentStore)),
        staffAccessProvider.overrideWith(
          (ref) async => ref.watch(_accessState),
        ),
        tillBranchProvider.overrideWith((ref, id) async => ref.watch(_branch)),
      ],
      child: MaterialApp(
        home: Scaffold(
          body: MediaQuery(
            data: const MediaQueryData(
              textScaler: TextScaler.linear(2),
              size: Size(320, 2400),
            ),
            child: SingleChildScrollView(
              child: WorkStockTab(
                tone: WorkTone.of(null),
                workplaceId: 'shop',
                canCount: true,
              ),
            ),
          ),
        ),
      ),
    ),
  );
  await _frames(tester);
}

Future<void> _frames(WidgetTester tester) async {
  for (var i = 0; i < 6; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

Future<void> _tap(WidgetTester tester, String label) async {
  await tester.tap(find.text(label));
  await _frames(tester);
}

ProviderContainer _root(WidgetTester tester) => ProviderScope.containerOf(
  tester.element(find.byType(WorkStockTab)),
  listen: false,
);

void main() {
  test(
    'only a missed barcode falls back to SKU, always in the same branch',
    () async {
      final client = _Api()..lookupError = 404;
      final till = TillService(client, workplaceId: 'shop');
      expect((await till.lookup('A1', locationId: 'town'))?.id, 'origin');
      expect(client.lookups.map((u) => u.queryParameters), [
        {'barcode': 'A1', 'locationId': 'town'},
        {'sku': 'A1', 'locationId': 'town'},
      ]);
      for (final status in [403, 409, 503]) {
        client.lookups.clear();
        client.lookupError = status;
        await expectLater(
          till.lookup('0123', locationId: 'town'),
          throwsA(isA<ApiException>()),
        );
        expect(client.lookups.single.queryParameters, {
          'barcode': '0123',
          'locationId': 'town',
        });
      }
      client.lookupError = null;
      client.product = _b;
      await expectLater(
        till.lookup('0123', locationId: 'town'),
        throwsFormatException,
      );
      await expectLater(
        till.lookup('A1', locationId: 'hill', exactSku: true),
        throwsFormatException,
      );
    },
  );

  testWidgets(
    'a count can use an exact SKU after ambiguity and clears on branch change',
    (tester) async {
      final client = _Api()..lookupError = 409;
      await _pump(tester, client);
      await _tap(tester, 'Count');
      final code = find.byKey(const ValueKey('stock-code'));
      final findStock = find.byKey(const ValueKey('stock-find'));
      await tester.enterText(code, '0123');
      await tester.tap(findStock);
      await _frames(tester);
      expect(find.textContaining('Several items'), findsOneWidget);
      expect(client.lookups, hasLength(1));
      await tester.enterText(code, 'SKU:A1');
      await tester.tap(findStock);
      await _frames(tester);
      expect(client.lookups.last.queryParameters, {
        'sku': 'A1',
        'locationId': 'town',
      });
      expect(find.byKey(const ValueKey('stock-found')), findsOneWidget);
      _root(tester).read(_branch.notifier).state = 'hill';
      await _frames(tester);
      expect(find.byKey(const ValueKey('stock-found')), findsNothing);
    },
  );
  test(
    'match branches by identical barcode and size keys, including unsized goods',
    () {
      final a = BranchStock.read(_a), b = BranchStock.read(_b);
      expect(a.matches(b), isTrue);
      for (final bad in [
        {'barcode': '123'},
        {'locationId': 'town'},
        {'sku': 'A1'},
        {'sizeGroup': 'shoes'},
        {
          'sizes': [
            {'name': 'M', 'left': 1},
          ],
        },
      ]) {
        expect(a.matches(BranchStock.read({..._b, ...bad})), isFalse);
      }
      for (final count in [0, 4, 1000001]) {
        expect(
          () => TransferOrder.dispatch(a, b, quantity: count, size: 'M'),
          throwsFormatException,
        );
      }
      expect(
        () => TransferOrder.dispatch(a, b, quantity: 1),
        throwsFormatException,
      );
      expect(
        TransferOrder.dispatch(a, b, quantity: 3, size: 'M').body,
        containsPair('sizeGroup', 'tops'),
      );
      BranchStock plain(_Map row) =>
          BranchStock.read({...row, 'sizeGroup': null, 'sizes': null});
      expect(
        TransferOrder.dispatch(plain(_a), plain(_b), quantity: 2).body['size'],
        isNull,
      );
      expect(
        () => TransferOrder.dispatch(
          plain(_a),
          plain(_b),
          quantity: 2,
          size: 'M',
        ),
        throwsFormatException,
      );
    },
  );

  test(
    'refuses mismatched shop, inconsistent totals or an unrelated acknowledgement',
    () async {
      final client = _Api()..store = 'wrong';
      final api = StockTransferApi(client, 'shop');
      await expectLater(api.load(), throwsFormatException);
      expect(
        () => BranchTransfer.read({..._transfer, 'receivedQty': 1}),
        throwsFormatException,
      );
      final prior = BranchTransfer.read(_transfer);
      final order = TransferOrder.action(prior, TransferAction.receive, 2);
      client.transfer = {
        ..._transfer,
        'receivedQty': 2,
        'remainingQty': 1,
        'id': 'other',
      };
      await expectLater(api.submit(order), throwsFormatException);
      client.transfer = {
        ..._transfer,
        'receivedQty': 2,
        'returnedQty': 1,
        'remainingQty': 0,
      };
      expect((await api.submit(order)).state, 'Received and returned');
      expect(
        () => TransferOrder.action(
          BranchTransfer.read(client.transfer!),
          TransferAction.sendBack,
          1,
        ),
        throwsFormatException,
      );
    },
  );

  testWidgets(
    'manager reviews a sized dispatch and retries one exact intent after switching views',
    (tester) async {
      final api = _Api()..fail = 503;
      await _pump(tester, api);
      expect(api.loads, 0);
      await _tap(tester, 'Transfers');
      await _tap(tester, 'New transfer');
      for (final choice in [
        ('From branch and item', 'Town · Shirt (A1)'),
        ('To branch', 'Hill · Shirt (B1)'),
        ('Size', 'M · 3 left'),
      ]) {
        await tester.tap(find.byKey(ValueKey(choice.$1)));
        await _frames(tester);
        await tester.tap(find.text(choice.$2).last);
        await _frames(tester);
      }
      await tester.enterText(find.byType(TextField), '4');
      await _frames(tester);
      expect(
        tester
            .widget<WorkButton>(find.widgetWithText(WorkButton, 'Review'))
            .onTap,
        isNull,
      );
      await tester.enterText(find.byType(TextField), '3');
      await _frames(tester);
      await _tap(tester, 'Review');
      expect(find.text('Town (A1) → Hill (B1)'), findsOneWidget);
      expect(api.calls, isEmpty);
      await _tap(tester, 'Confirm dispatch');
      expect(find.text('Retry transfer'), findsOneWidget);
      expect(api.calls.single.body, {
        'fromProductId': 'origin',
        'toProductId': 'target',
        'fromSku': 'A1',
        'toSku': 'B1',
        'barcode': '0123',
        'quantity': 3,
        'fromLocationId': 'town',
        'toLocationId': 'hill',
        'size': 'M',
        'sizeGroup': 'tops',
        'requestId': api.calls.single.key,
      });
      expect(api.calls.single.key, isNotEmpty);
      expect(api.calls.single.store, 'shop');
      expect(api.calls.single.path, StockTransferApi.path);
      await tester.tap(find.byKey(const ValueKey('stock-seg-low')));
      await _frames(tester);
      await _tap(tester, 'Transfers');
      api.fail = null;
      api.transfer = _transfer;
      await _tap(tester, 'Retry transfer');
      expect(api.calls, hasLength(2));
      expect(api.calls.first.body, api.calls.last.body);
      expect(api.calls.first.key, api.calls.last.key);
      expect(find.text('3 sent · 0 received · 0 returned'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'a changed branch discards the review and only receives at the destination',
    (tester) async {
      final api = _Api()..transfer = _transfer;
      await _pump(tester, api);
      await _tap(tester, 'Transfers');
      expect(find.text('Receive'), findsNothing);
      await _tap(tester, 'Return');
      await tester.enterText(find.byType(TextField), '1');
      await _frames(tester);
      await _tap(tester, 'Review');
      expect(find.text('Confirm return'), findsOneWidget);
      final root = _root(tester);
      root.read(_branch.notifier).state = 'hill';
      await _frames(tester);
      expect(find.text('Confirm return'), findsNothing);
      expect(find.text('Return'), findsNothing);
      expect(api.calls, isEmpty);
      await _tap(tester, 'Receive');
      await tester.enterText(find.byType(TextField), '2');
      await _frames(tester);
      await _tap(tester, 'Review');
      api.transfer = {..._transfer, 'remainingQty': 1, 'receivedQty': 2};
      await _tap(tester, 'Confirm receive');
      expect(api.calls.single.path, '${StockTransferApi.path}/move/actions');
      expect(api.calls.single.body, {
        'kind': 'RECEIVE',
        'quantity': 2,
        'expectedRemaining': 3,
        'requestId': api.calls.single.key,
      });
      expect(find.text('3 sent · 2 received · 0 returned'), findsOneWidget);
      root.read(_branch.notifier).state = 'town';
      await _frames(tester);
      await _tap(tester, 'Return');
      await tester.enterText(find.byType(TextField), '1');
      await _frames(tester);
      await _tap(tester, 'Review');
      api.transfer = {
        ..._transfer,
        'remainingQty': 0,
        'receivedQty': 2,
        'returnedQty': 1,
      };
      await _tap(tester, 'Confirm return');
      expect(api.calls.last.body['expectedRemaining'], 1);
      expect(api.calls.last.body['kind'], 'RETURN');
      expect(find.text('3 sent · 2 received · 1 returned'), findsOneWidget);
      expect(find.text('Return'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'denied rights never load branch data and changing shops hides it',
    (tester) async {
      final api = _Api()..transfer = _transfer;
      await _pump(tester, api);
      final root = _root(tester);
      root.read(_accessState.notifier).state = _access(allowed: false);
      await _tap(tester, 'Transfers');
      expect(api.loads, 0);
      root.read(_accessState.notifier).state = _access();
      await _frames(tester);
      expect(find.text('Shirt · M'), findsOneWidget);
      root.read(_currentStore.notifier).state = 'another';
      await _frames(tester);
      expect(find.text('Shirt · M'), findsNothing);
      expect(api.calls, isEmpty);
    },
  );
}
