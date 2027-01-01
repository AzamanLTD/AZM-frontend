import 'dart:async';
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
import 'package:azaman/work/shop/stock_transfer_recovery.dart';
import 'package:azaman/work/shop/stock_transfers.dart';
import 'package:azaman/work/shop/till_branch.dart';
import 'package:azaman/work/shop/till_scan_page.dart';
import 'package:azaman/work/shop/work_stock_tab.dart';
import 'package:azaman/work/work_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:mobile_scanner/mobile_scanner.dart'
    show Barcode, BarcodeCapture;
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
  bool serialsAllowed = false;
  final lookups = <Uri>[];
  int? lookupError;
  _Map product = _a;
  List<_Map> products = [_a, _b];
  int? fail;
  Completer<void>? submitting;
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
      if (serialsAllowed) 'serialsAllowed': true,
      'products': products,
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
    if (submitting != null) await submitting!.future;
    if (fail != null) throw ApiException(statusCode: fail!, message: 'failed');
    return _ok({
      'transfer': transfer,
      'requestId': body['requestId'],
      'replayed': calls.length > 1,
    });
  }
}

class _Auth extends AuthProvider {
  _Auth(this.worker);
  final String worker;
  @override
  User get user => User.fromJson({'id': worker, 'token': 'test'});
}

class _Storage implements TransferStorage {
  final values = <String, String>{};
  Completer<void>? saving;
  bool failWrite = false;
  bool failRead = false;
  bool failDelete = false;

  @override
  Future<String?> read(String key) async {
    if (failRead) throw StateError('Locked');
    return values[key];
  }

  @override
  Future<void> write(String key, String value) async {
    if (saving != null) await saving!.future;
    if (failWrite) throw StateError('Full');
    values[key] = value;
  }

  @override
  Future<void> delete(String key) async {
    if (failDelete) throw StateError('Unavailable');
    values.remove(key);
  }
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

Future<void> _pump(
  WidgetTester tester,
  _Api api, {
  Future<String?> Function(BuildContext)? scan,
  _Storage? storage,
  String worker = 'staff',
}) async {
  tester.view.physicalSize = const Size(320, 2400);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  SharedPreferences.setMockInitialValues({});
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        themeProvider.overrideWith((_) => ThemeProvider()),
        authProvider.overrideWith((_) => _Auth(worker)),
        transferStorageProvider.overrideWithValue(storage ?? _Storage()),
        apiClientProvider.overrideWithValue(api),
        if (scan != null) transferScannerProvider.overrideWithValue(scan),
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
  Future<void> reopen(
    WidgetTester tester,
    _Api api,
    _Storage storage, {
    String worker = 'staff',
  }) async {
    await tester.pumpWidget(const SizedBox.shrink());
    await _frames(tester);
    await _pump(tester, api, storage: storage, worker: worker);
    await _tap(tester, 'Transfers');
  }

  Future<void> sendReturn(WidgetTester tester) async {
    await _tap(tester, 'Return');
    await tester.enterText(find.byType(TextField), '1');
    await _frames(tester);
    await _tap(tester, 'Review');
    await _tap(tester, 'Confirm return');
  }

  testWidgets(
    'a lost reply survives restart only for the original worker on an authorized board',
    (tester) async {
      final storage = _Storage();
      final api = _Api()
        ..transfer = _transfer
        ..fail = 503;
      await reopen(tester, api, storage);
      await sendReturn(tester);
      final first = api.calls.single;
      expect(storage.values.values.single, contains(first.key!));
      for (final sensitive in [
        'Town',
        'Hill',
        'Shirt',
        'A1',
        'B1',
        '0123',
        'staff',
        'test',
      ]) {
        expect(
          storage.values.values.single,
          isNot(contains(jsonEncode(sensitive))),
        );
      }
      await reopen(tester, api, storage, worker: 'other');
      expect(find.text('Retry transfer'), findsNothing);
      api.transfer = null;
      await reopen(tester, api, storage);
      expect(find.text('Retry transfer'), findsNothing);
      // A colleague has received another unit since the first submission.
      api.transfer = {
        ..._transfer,
        'receivedQty': 1,
        'returnedQty': 1,
        'remainingQty': 1,
      };
      api.fail = null;
      await reopen(tester, api, storage);
      expect(find.text('Retry transfer'), findsOneWidget);
      expect(api.calls, hasLength(1));
      storage.failDelete = true;
      await _tap(tester, 'Retry transfer');
      expect(api.calls.last.key, first.key);
      expect(api.calls.last.path, first.path);
      expect(api.calls.last.body, first.body);
      expect(api.calls.last.body['expectedRemaining'], 3);
      await reopen(tester, api, storage);
      expect(find.text('Retry transfer'), findsNothing);
      expect(api.calls, hasLength(2));
    },
  );

  testWidgets(
    'a grant replacement during persistence cancels the unsent transfer',
    (tester) async {
      final storage = _Storage()..saving = Completer<void>();
      final api = _Api()..transfer = _transfer;
      await reopen(tester, api, storage);
      await sendReturn(tester);
      expect(api.calls, isEmpty);
      _root(tester).read(_accessState.notifier).state = _access();
      await _frames(tester);
      storage.saving!.complete();
      await _frames(tester);
      expect(api.calls, isEmpty);
      await reopen(tester, api, storage);
      expect(find.text('Retry transfer'), findsNothing);
      expect(api.calls, isEmpty);
    },
  );

  testWidgets(
    'unreadable or unwritable secure storage never sends an untracked transfer',
    (tester) async {
      final storage = _Storage()..failRead = true;
      final api = _Api()..transfer = _transfer;
      await reopen(tester, api, storage);
      expect(find.text('Retry transfers'), findsOneWidget);
      expect(find.text('Return'), findsNothing);
      storage.failRead = false;
      storage.failWrite = true;
      await _tap(tester, 'Retry transfers');
      await sendReturn(tester);
      expect(api.calls, isEmpty);
      expect(find.textContaining('Transfer not sent'), findsOneWidget);
      expect(find.text('Retry transfer'), findsNothing);
      expect(storage.values, isEmpty);
    },
  );

  test(
    'the same sold-out dispatch is restored only within its exact scope',
    () async {
      final storage = _Storage();
      const scope = (
        user: 'staff',
        store: 'shop',
        profile: 'BIZ-shop',
        branch: 'town',
      );
      final original = TransferRecovery(storage, scope);
      final source = BranchStock.read(_a), destination = BranchStock.read(_b);
      final order = TransferOrder.dispatch(
        source,
        destination,
        quantity: 3,
        size: 'M',
      );
      await original.load();
      await original.prepare(order);
      final empty = BranchStock.read({
        ..._a,
        'stockQty': 0,
        'sizes': [
          {'name': 'M', 'left': 0},
          {'name': 'S', 'left': 0},
        ],
      });
      final TransferBoard board = (
        products: [empty, destination],
        transfers: [],
      );
      for (final selection in <TransferScope>[
        (user: 'other', store: 'shop', profile: 'BIZ-shop', branch: 'town'),
        (user: 'staff', store: 'other', profile: 'BIZ-shop', branch: 'town'),
        (user: 'staff', store: 'shop', profile: 'other', branch: 'town'),
        (user: 'staff', store: 'shop', profile: 'BIZ-shop', branch: 'hill'),
        (user: 'staff', store: 'shop', profile: 'BIZ-shop', branch: null),
      ]) {
        final different = TransferRecovery(storage, selection);
        await different.load();
        expect(different.visible(board), isNull);
      }
      final restored = TransferRecovery(storage, scope);
      await restored.load();
      expect(restored.visible((products: [empty], transfers: [])), isNull);
      expect(restored.visible(board)!.body, order.body);
      await restored.retire(order);
      expect(storage.values, isEmpty);
    },
  );

  test('the stock camera requires exactly one readable label', () {
    String? scan(List<String?> codes) => singleStockCode(
      BarcodeCapture(
        barcodes: [for (final code in codes) Barcode(rawValue: code)],
      ),
    );
    expect(scan(['001A']), '001A');
    expect(scan([]), isNull);
    expect(scan([null]), isNull);
    expect(scan(['001A', '001A']), isNull);
    expect(scan(['001A', '001B']), isNull);
    expect(scan(['001A', null]), isNull);
    expect(scan(['001A\n']), isNull);
    expect(scan(['0\u00001A']), isNull);
    expect(scan(['1' * 129]), isNull);
  });

  String units(WidgetTester tester) =>
      tester.widget<TextField>(find.byType(TextField)).controller!.text;

  _Map plainStock(_Map row) => {...row, 'sizeGroup': null, 'sizes': null};
  final tracked = <String, dynamic>{
    ..._transfer,
    'size': null,
    'sizeGroup': null,
    'serialsRequired': true,
  };

  test(
    'serials need enabled unsized stock and exact handover evidence',
    () async {
      final api = _Api()..products = [plainStock(_a), plainStock(_b)];
      final service = StockTransferApi(api, 'shop');
      var board = await service.load();
      TransferOrder send(List<String> labels) => TransferOrder.dispatch(
        board.products.first,
        board.products.last,
        quantity: 3,
        serialNumbers: labels,
      );
      final labels = ['0001', 'Ab-2', 'X Y'];
      expect(() => send(labels), throwsFormatException);
      api.serialsAllowed = true;
      board = await service.load();
      expect(send([]).body.containsKey('serialNumbers'), isFalse);
      for (final bad in [
        ['A', 'a', 'b'],
        ['a', 'b'],
        ['a', 'b', '\tc'],
        ['a', 'b', '🤔'],
        ['a', 'b', 'c' * 65],
      ]) {
        expect(() => send(bad), throwsFormatException);
      }
      expect(
        transferSerialError(List.generate(101, (i) => '$i'), 101),
        isNotNull,
      );
      final order = send(labels);
      labels.clear();
      expect(order.body['serialNumbers'], ['0001', 'Ab-2', 'X Y']);
      final stale = {...tracked}..remove('serialsRequired');
      api.transfer = stale;
      await expectLater(service.submit(order), throwsFormatException);
      api.transfer = tracked;
      expect((await service.submit(order)).serialsRequired, isTrue);
      final record = order.recoveryRecord;
      expect(TransferOrder.restore(record, board, 'town')?.body, order.body);
      expect(TransferOrder.restore(record, board, 'hill'), isNull);
      expect(
        TransferOrder.restore(
          {
            ...record,
            'serials': jsonEncode(['0001', 'Ab-2', 'X Z']),
          },
          board,
          'town',
        ),
        isNull,
      );
      api.serialsAllowed = false;
      board = await service.load();
      expect(order.visibleOn(board), isFalse);
      expect(TransferOrder.restore(record, board, 'town'), isNull);
      for (final kind in [TransferAction.receive, TransferAction.sendBack]) {
        expect(
          () => TransferOrder.action(BranchTransfer.read(tracked), kind, 1),
          throwsFormatException,
        );
        expect(
          () => TransferOrder.action(
            BranchTransfer.read(stale),
            kind,
            1,
            serialNumbers: ['0001'],
          ),
          throwsFormatException,
        );
      }
      expect(
        () => BranchTransfer.read({..._transfer, 'serialsRequired': true}),
        throwsFormatException,
      );
    },
  );

  final serialField = find.byKey(const ValueKey('transfer-serials'));
  bool canReview(WidgetTester tester) =>
      tester
          .widget<WorkButton>(find.widgetWithText(WorkButton, 'Review'))
          .onTap !=
      null;

  testWidgets('a branch dispatch checks unique labels before review', (
    tester,
  ) async {
    final api = _Api()
      ..serialsAllowed = true
      ..products = [plainStock(_a), plainStock(_b)];
    await _pump(tester, api);
    await _tap(tester, 'Transfers');
    await _tap(tester, 'New transfer');
    for (final choice in [
      ('From branch and item', 'Town · Shirt (A1)'),
      ('To branch', 'Hill · Shirt (B1)'),
    ]) {
      await tester.tap(find.byKey(ValueKey(choice.$1)));
      await _frames(tester);
      await tester.tap(find.text(choice.$2).last);
      await _frames(tester);
    }
    await tester.enterText(find.byType(TextField).first, '3');
    await _frames(tester);
    expect(canReview(tester), isTrue);
    await tester.enterText(serialField, 'X\nx\nY');
    await _frames(tester);
    expect(canReview(tester), isFalse);
    await tester.enterText(serialField, ' X-1 \n0002\nA B');
    await _frames(tester);
    await _tap(tester, 'Review');
    expect(find.text('Serial numbers checked · 3'), findsOneWidget);
    expect(api.calls, isEmpty);
    api.transfer = tracked;
    await _tap(tester, 'Confirm dispatch');
    expect(api.calls.single.body['serialNumbers'], ['X-1', '0002', 'A B']);
  });

  for (final receiving in [true, false]) {
    final label = receiving ? 'Receive' : 'Return';
    testWidgets(
      '$label checks only physical serials and retains them across restart',
      (tester) async {
        final storage = _Storage();
        final api = _Api()
          ..serialsAllowed = true
          ..transfer = {
            ...tracked,
            'serialNumbers': ['never show'],
          }
          ..fail = 503;
        Future<void> open() async {
          await reopen(tester, api, storage);
          if (receiving) {
            _root(tester).read(_branch.notifier).state = 'hill';
            await _frames(tester);
          }
        }

        await open();
        await _tap(tester, label);
        expect(tester.widget<TextField>(serialField).controller!.text, isEmpty);
        await tester.enterText(find.byType(TextField).first, '1');
        await _frames(tester);
        expect(canReview(tester), isFalse);
        await tester.enterText(serialField, '001-A');
        await _frames(tester);
        await _tap(tester, 'Review');
        await _tap(tester, 'Confirm ${label.toLowerCase()}');
        final first = api.calls.single;
        expect(first.body['serialNumbers'], ['001-A']);
        expect(first.body['kind'], receiving ? 'RECEIVE' : 'RETURN');
        api.transfer = {
          ...tracked,
          'receivedQty': receiving ? 1 : 0,
          'returnedQty': receiving ? 0 : 1,
          'remainingQty': 2,
        };
        api.fail = null;
        await open();
        await _tap(tester, 'Retry transfer');
        expect(api.calls, hasLength(2));
        expect(api.calls.last.key, first.key);
        expect(api.calls.last.body, first.body);
        expect(find.text('Retry transfer'), findsNothing);
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets('dispatch counts matching units of the chosen size only', (
    tester,
  ) async {
    final api = _Api();
    final codes = <String?>['123', 'A1', '0123', null, '0123', '0123'];
    await _pump(tester, api, scan: (_) async => codes.removeAt(0));
    await _tap(tester, 'Transfers');
    await _tap(tester, 'New transfer');
    for (final choice in [
      ('From branch and item', 'Town · Shirt (A1)'),
      ('To branch', 'Hill · Shirt (B1)'),
      ('Size', 'M · 3 left'),
    ]) {
      expect(find.text('Scan one unit'), findsNothing);
      await tester.tap(find.byKey(ValueKey(choice.$1)));
      await _frames(tester);
      await tester.tap(find.text(choice.$2).last);
      await _frames(tester);
    }
    for (var i = 0; i < 2; i++) {
      await _tap(tester, 'Scan one unit');
      expect(units(tester), isEmpty);
      expect(find.textContaining('does not match'), findsOneWidget);
    }
    for (final expected in ['1', '1', '2', '3']) {
      await _tap(tester, 'Scan one unit');
      expect(units(tester), expected);
    }
    expect(codes, isEmpty);
    expect(
      tester
          .widget<WorkButton>(find.widgetWithText(WorkButton, 'Scan one unit'))
          .onTap,
      isNull,
    );
    await _tap(tester, 'Review');
    expect(find.text('Dispatch 3 × Shirt · M'), findsOneWidget);
    expect(api.calls, isEmpty);
    api.transfer = _transfer;
    await _tap(tester, 'Confirm dispatch');
    expect(api.calls.single.body['quantity'], 3);
    expect(api.calls.single.body['size'], 'M');
    expect(api.calls.single.body['barcode'], '0123');
  });

  testWidgets('partial returns and receipts count locally before review', (
    tester,
  ) async {
    final api = _Api()..transfer = _transfer;
    await _pump(tester, api, scan: (_) async => '0123');
    await _tap(tester, 'Transfers');
    await _tap(tester, 'Return');
    await _tap(tester, 'Scan one unit');
    expect(units(tester), '1');
    await _tap(tester, 'Review');
    expect(api.calls, isEmpty);
    api.transfer = {..._transfer, 'remainingQty': 2, 'returnedQty': 1};
    await _tap(tester, 'Confirm return');
    expect(api.calls.single.body['kind'], 'RETURN');
    expect(api.calls.single.body['quantity'], 1);
    _root(tester).read(_branch.notifier).state = 'hill';
    await _frames(tester);
    await _tap(tester, 'Receive');
    expect(units(tester), isEmpty);
    await tester.enterText(find.byType(TextField), '1');
    await _tap(tester, 'Scan one unit');
    expect(units(tester), '2');
    await _tap(tester, 'Review');
    expect(api.calls, hasLength(1));
    api.transfer = {...api.transfer!, 'remainingQty': 0, 'receivedQty': 2};
    await _tap(tester, 'Confirm receive');
    expect(api.calls.last.body['kind'], 'RECEIVE');
    expect(api.calls.last.body['quantity'], 2);
    expect(api.calls.last.body['expectedRemaining'], 2);
  });

  testWidgets('ambiguous codes at one branch keep manual counting available', (
    tester,
  ) async {
    final api = _Api()
      ..transfer = _transfer
      ..products.add({..._a, 'id': 'other', 'sku': 'A2'});
    await _pump(tester, api);
    await _tap(tester, 'Transfers');
    await _tap(tester, 'Return');
    expect(find.text('Scan one unit'), findsNothing);
    expect(find.textContaining('count by hand'), findsOneWidget);
    await tester.enterText(find.byType(TextField), '1');
    await _frames(tester);
    await _tap(tester, 'Review');
    expect(find.text('Confirm return'), findsOneWidget);
    expect(api.calls, isEmpty);
  });

  testWidgets('a covered route and a branch switch both discard late scans', (
    tester,
  ) async {
    final api = _Api()..transfer = _transfer;
    var camera = Completer<String?>();
    await _pump(tester, api, scan: (_) => camera.future);
    await _tap(tester, 'Transfers');
    await _tap(tester, 'Return');
    await _tap(tester, 'Scan one unit');
    final navigator = tester.state<NavigatorState>(find.byType(Navigator));
    unawaited(
      navigator.push<void>(MaterialPageRoute(builder: (_) => const Scaffold())),
    );
    await _frames(tester);
    camera.complete('0123');
    await _frames(tester);
    navigator.pop();
    await _frames(tester);
    expect(units(tester), isEmpty);
    camera = Completer<String?>();
    await _tap(tester, 'Scan one unit');
    _root(tester).read(_branch.notifier).state = 'hill';
    await _frames(tester);
    camera.complete('0123');
    await _frames(tester);
    expect(find.text('Return'), findsNothing);
    await _tap(tester, 'Receive');
    expect(units(tester), isEmpty);
    expect(api.calls, isEmpty);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a grant restored while scanning cannot revive an old draft', (
    tester,
  ) async {
    final api = _Api()..transfer = _transfer;
    final camera = Completer<String?>();
    await _pump(tester, api, scan: (_) => camera.future);
    await _tap(tester, 'Transfers');
    await _tap(tester, 'Return');
    await tester.enterText(find.byType(TextField), '1');
    await _tap(tester, 'Scan one unit');
    final root = _root(tester);
    root.read(_accessState.notifier).state = _access(allowed: false);
    await _frames(tester);
    expect(find.byType(TextField), findsNothing);
    expect(find.text('Scan one unit'), findsNothing);
    root.read(_accessState.notifier).state = _access();
    await _frames(tester);
    camera.complete('0123');
    await _frames(tester);
    await _tap(tester, 'Return');
    expect(units(tester), isEmpty);
    expect(api.calls, isEmpty);
    expect(tester.takeException(), isNull);
  });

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

  test('receipt and return retries stay with the reviewed shipment', () {
    BranchTransfer row(int received, int returned, {String? created}) =>
        BranchTransfer.read({
          ..._transfer,
          'receivedQty': received,
          'returnedQty': returned,
          'remainingQty': 3 - received - returned,
          if (created != null) 'createdAt': created,
        });
    for (final action in [TransferAction.receive, TransferAction.sendBack]) {
      final order = TransferOrder.action(row(1, 1), action, 1);
      bool visible(BranchTransfer item) =>
          order.visibleOn((products: const [], transfers: [item]));
      expect(visible(row(0, 1)), isFalse);
      expect(visible(row(1, 0)), isFalse);
      final receive = action == TransferAction.receive;
      BranchTransfer done(String date) =>
          row(receive ? 2 : 1, receive ? 1 : 2, created: date);
      final other = done('2026-12-12T09:29:00Z');
      final same = done('2026-12-12T10:30:00+01:00');
      expect(visible(other), isFalse);
      expect(visible(same), isTrue);
      for (final replay in [false, true]) {
        expect(order.confirms(other, replay), isFalse);
        expect(order.confirms(same, replay), isTrue);
      }
    }
  });

  test(
    'dispatch retries require both reviewed products, even after selling out',
    () {
      final from = BranchStock.read(_a), to = BranchStock.read(_b);
      final dispatch = TransferOrder.dispatch(from, to, quantity: 3, size: 'M');
      TransferBoard board(List<BranchStock> products) =>
          (products: products, transfers: const []);
      final empty = BranchStock.read({
        ..._a,
        'stockQty': 0,
        'sizes': [
          {'name': 'M', 'left': 0},
          {'name': 'S', 'left': 0},
        ],
      });
      expect(dispatch.visibleOn(board([empty, to])), isTrue);
      expect(dispatch.visibleOn(board([to])), isFalse);
      expect(dispatch.visibleOn(board([from])), isFalse);
      for (final change in [
        {'id': 'different'},
        {'locationId': 'other'},
        {'sku': 'different'},
        {'barcode': 'different'},
        {'sizeGroup': 'shoes'},
        {
          'sizes': [
            {'name': 'S', 'left': 0},
          ],
        },
      ]) {
        final changed = BranchStock.read({..._b, ...change});
        expect(dispatch.visibleOn(board([from, changed])), isFalse);
      }
    },
  );

  testWidgets(
    'a narrowed grant hides a lost return and preserves its retry key',
    (tester) async {
      final api = _Api()
        ..transfer = _transfer
        ..fail = 503;
      await _pump(tester, api);
      await _tap(tester, 'Transfers');
      await _tap(tester, 'Return');
      await tester.enterText(find.byType(TextField), '1');
      await _frames(tester);
      await _tap(tester, 'Review');
      await _tap(tester, 'Confirm return');
      final retry = tester
          .widget<WorkButton>(find.widgetWithText(WorkButton, 'Retry transfer'))
          .onTap!;
      final first = api.calls.single;
      final root = _root(tester);
      // The worker is still in Town and can still manage stock, but the new
      // grant covers Lake instead of Hill.
      final lake = {
        ..._transfer,
        'id': 'lake-delivery',
        'toProductId': 'lake-shirt',
        'toLocationId': 'lake',
        'toLabel': 'Lake',
        'toSku': 'C1',
      };
      api.products = [_a];
      api.transfer = lake;
      root.read(_accessState.notifier).state = _access();
      await _frames(tester);
      expect(find.textContaining('Hill'), findsNothing);
      expect(find.textContaining('B1'), findsNothing);
      expect(find.text('Retry transfer'), findsNothing);
      expect(find.textContaining('Lake'), findsOneWidget);
      retry();
      await _frames(tester);
      expect(api.calls, hasLength(1));
      // The earlier request cannot block authorized work or inherit its ID.
      await _tap(tester, 'Return');
      await tester.enterText(find.byType(TextField), '2');
      await _frames(tester);
      await _tap(tester, 'Review');
      api.fail = null;
      api.transfer = {...lake, 'returnedQty': 2, 'remainingQty': 1};
      await _tap(tester, 'Confirm return');
      expect(api.calls.last.key, isNot(first.key));
      expect(api.calls.last.path, endsWith('/lake-delivery/actions'));
      api.products = [_a, _b];
      api.transfer = {..._transfer, 'returnedQty': 1, 'remainingQty': 2};
      root.read(_accessState.notifier).state = _access();
      await _frames(tester);
      expect(find.text('Retry transfer'), findsOneWidget);
      expect(api.calls, hasLength(2));
      await _tap(tester, 'Retry transfer');
      expect(api.calls, hasLength(3));
      expect(api.calls.last.key, first.key);
      expect(api.calls.last.path, first.path);
      expect(api.calls.last.body, first.body);
      expect(api.calls.last.store, first.store);
      expect(find.text('Retry transfer'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'a late failed receipt cannot revive a transfer after a filtered read',
    (tester) async {
      final api = _Api()
        ..transfer = _transfer
        ..fail = 503
        ..submitting = Completer<void>();
      await _pump(tester, api);
      final root = _root(tester);
      root.read(_branch.notifier).state = 'hill';
      await _tap(tester, 'Transfers');
      await _tap(tester, 'Receive');
      await tester.enterText(find.byType(TextField), '1');
      await _frames(tester);
      await _tap(tester, 'Review');
      await _tap(tester, 'Confirm receive');
      expect(api.calls, hasLength(1));
      api.transfer = null;
      api.products = [_b];
      root.invalidate(stockTransfersProvider('shop'));
      await _frames(tester);
      api.submitting!.complete();
      await _frames(tester);
      expect(find.textContaining('Town'), findsNothing);
      expect(find.text('Retry transfer'), findsNothing);
      expect(find.text('No transfers here yet.'), findsOneWidget);
      expect(api.calls, hasLength(1));
      expect(tester.takeException(), isNull);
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
