import 'dart:async';
import 'dart:convert';

import 'package:azaman/models/business_models.dart';
import 'package:azaman/models/user_model.dart';
import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/providers/worker_provider.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/services/business_service.dart';
import 'package:azaman/work/shop/stock_overview.dart';
import 'package:azaman/work/shop/till_branch.dart';
import 'package:azaman/work/shop/work_shop_tab.dart';
import 'package:azaman/work/shop/work_stock_tab.dart';
import 'package:azaman/work/work_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

const _item = {
  'id': 'rice',
  'name': 'Rice',
  'sku': 'R1',
  'stockQty': 2,
  'reservedQty': 3,
  'incomingQty': 8,
};

Map<String, dynamic> _page({
  String? next,
  String store = 'shop',
  List<Object> items = const [_item],
}) => {
  'success': true,
  'businessProfileId': store,
  'items': items,
  'nextCursor': next,
};

class _Api extends ApiClient {
  final posts = <String>[];
  Future<Map<String, dynamic>> Function(String) lookup = (_) async => {};
  @override
  Future<http.Response> post(
    String endpoint,
    Map<String, dynamic> body, {
    Map<String, String>? headers,
    bool requireAuth = true,
    String? idempotencyKey,
  }) async {
    final number = body['serialNumber'] as String;
    posts.add('$endpoint:${headers?['x-azaman-business']}:$number');
    return http.Response.bytes(
      utf8.encode(jsonEncode(await lookup(number))),
      200,
    );
  }

  final calls = <({Uri uri, String? shop})>[];
  Future<Map<String, dynamic>> Function(Uri) reply = (_) async => _page();

  @override
  Future<http.Response> get(
    String endpoint, {
    Map<String, String>? headers,
    bool requireAuth = true,
  }) async {
    final uri = Uri.parse(endpoint);
    if (uri.path == '/business-os/retail/stock-overview') {
      calls.add((uri: uri, shop: headers?['x-azaman-business']));
      return http.Response.bytes(
        utf8.encode(jsonEncode(await reply(uri))),
        200,
      );
    }
    return http.Response('{"success":true,"items":[]}', 200);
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
      permissions: {if (allowed) 'retail.view'},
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

Future<void> _submit(WidgetTester tester, String query) async {
  await tester.enterText(
    find.byKey(const ValueKey('stock-overview-search')),
    query,
  );
  await tester.testTextInput.receiveAction(TextInputAction.search);
  await _frames(tester);
}

ProviderContainer _root(WidgetTester tester) => ProviderScope.containerOf(
  tester.element(find.byType(WorkStockTab)),
  listen: false,
);

void main() {
  testWidgets(
    'serial lookup keeps receipt evidence tied to the query and workplace',
    (tester) async {
      final api = _Api();
      final pending = Completer<Map<String, dynamic>>();
      Map<String, dynamic> receipt(String number, String store) => {
        'success': true,
        'businessProfileId': store,
        'receipt': {
          'serialNumber': number,
          'productId': 'p',
          'productName': 'Mixer',
          'locationId': 'l',
          'locationName': 'Osu',
          'poNumber': 'PO-98',
          'receivedAt': '2026-12-19T18:00:00Z',
        },
      };
      api.lookup = (n) async => n == 'OLD'
          ? pending.future
          : receipt(
              n == 'wrong' ? 'another' : n.toUpperCase(),
              n == 'foreign' ? 'other' : 'shop',
            );
      await _pump(tester, api);
      await _tap(tester, 'All stock');
      await _tap(tester, 'Find a serial number');
      Future<void> search(String input) async {
        await tester.enterText(
          find.byKey(const ValueKey('stock-serial-search')),
          input,
        );
        await tester.testTextInput.receiveAction(TextInputAction.search);
        await _frames(tester);
      }

      await search('X-9\t');
      expect(find.textContaining('Enter one serial'), findsOneWidget);
      expect(api.posts, isEmpty);
      await search('OLD');
      await search('a-02');
      pending.complete(receipt('OLD', 'shop'));
      await _frames(tester);
      expect(find.textContaining('Mixer · A-02'), findsOneWidget);
      expect(find.textContaining('PO-98'), findsOneWidget);
      expect(api.posts.last, '/business-os/retail/serials/lookup:shop:a-02');
      expect(api.calls, hasLength(1));
      for (final value in ['wrong', 'foreign']) {
        await search(value);
        expect(find.textContaining('Could not verify'), findsOneWidget);
        expect(find.textContaining('PO-98'), findsNothing);
      }
      await search('A-04');
      _root(tester).read(_branch.notifier).state = 'airport';
      await _frames(tester);
      expect(find.textContaining('PO-98'), findsNothing);
      expect(find.byKey(const ValueKey('stock-serial-search')), findsNothing);
    },
  );

  test('shelf total needs both known counts and ignores incoming units', () {
    expect(StockOverviewItem.fromJson(_item).onShelf, 5);
    for (final field in ['reservedQty', 'stockQty']) {
      expect(
        StockOverviewItem.fromJson({..._item, field: null}).onShelf,
        isNull,
      );
    }
    for (final qty in [-1, 0.5, '1', true]) {
      expect(
        () => StockOverviewItem.fromJson({..._item, 'stockQty': qty}),
        throwsFormatException,
      );
    }
  });

  test(
    'missing or contradictory incoming details never imply on-time delivery',
    () {
      StockOverviewItem item(Map<String, dynamic> fields) =>
          StockOverviewItem.fromJson({..._item, ...fields});
      for (final details in <Map<String, dynamic>>[
        {},
        {
          'draftIncomingQty': 0,
          'overdueIncomingQty': 0,
          'undatedIncomingQty': 0,
        },
        {
          'draftIncomingQty': null,
          'overdueIncomingQty': null,
          'undatedIncomingQty': null,
        },
        {
          'draftIncomingQty': -1,
          'overdueIncomingQty': 2.5,
          'undatedIncomingQty': '4',
        },
        {'draftIncomingQty': 9},
        {
          'draftIncomingQty': 4,
          'overdueIncomingQty': 3,
          'undatedIncomingQty': 2,
        },
        {'incomingQty': null, 'overdueIncomingQty': 2},
      ]) {
        final stock = item(details);
        expect(stock.incomingExceptions, isNull);
        expect(stock.onShelf, 5);
      }
      final partial = item({
        'overdueIncomingQty': 3,
        'draftIncomingQty': 0,
        'undatedIncomingQty': null,
      });
      expect(partial.incomingExceptions, '3 overdue');
      expect(partial.incoming, 8);
      expect(partial.draftIncoming, 0);
      expect(partial.undatedIncoming, isNull);
    },
  );

  testWidgets(
    'incoming exceptions are subsets and disappear on a legacy result',
    (tester) async {
      final api = _Api()
        ..reply = (_) async => _page(
          items: [
            {
              ..._item,
              'draftIncomingQty': 2,
              'overdueIncomingQty': 3,
              'undatedIncomingQty': 1,
            },
          ],
        );
      await _pump(tester, api);
      await _tap(tester, 'All stock');
      expect(find.text('Incoming 8'), findsOneWidget);
      expect(find.text('On shelf 5'), findsOneWidget);
      expect(
        find.text('2 in draft · 3 overdue · 1 without a delivery date'),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
      api.reply = (_) async => _page();
      await _submit(tester, 'Rice');
      expect(find.text('Incoming 8'), findsOneWidget);
      expect(find.byKey(const ValueKey('stock-incoming-rice')), findsNothing);
    },
  );

  testWidgets(
    'opens on demand and pages a scoped search at 320 with large text',
    (tester) async {
      final api = _Api();
      await _pump(tester, api);
      expect(api.calls, isEmpty);
      await _tap(tester, 'All stock');
      expect(api.calls.single.shop, 'shop');
      expect(api.calls.single.uri.queryParameters, {'limit': '25'});
      expect(find.text('On shelf 5'), findsOneWidget);
      expect(find.text('Incoming 8'), findsOneWidget);
      expect(find.text('Set aside 3'), findsOneWidget);
      expect(find.text('Available 2'), findsOneWidget);
      const cursor = 'next+page/2=';
      const code = 'ABC+1 & #123';
      api.reply = (uri) async => uri.queryParameters.containsKey('cursor')
          ? _page(
              items: [
                {
                  ..._item,
                  'name': 'Beans',
                  'stockQty': 0,
                  'reservedQty': null,
                  'incomingQty': null,
                },
              ],
            )
          : _page(next: cursor);
      await _submit(tester, '  $code  ');
      expect(api.calls.last.uri.queryParameters, {'q': code, 'limit': '25'});
      await _tap(tester, 'Next');
      expect(api.calls.last.uri.queryParameters, {
        'q': code,
        'limit': '25',
        'cursor': cursor,
      });
      expect(find.text('On shelf —'), findsOneWidget);
      expect(find.text('Set aside —'), findsOneWidget);
      expect(find.text('Incoming —'), findsOneWidget);
      expect(find.text('Available 0'), findsOneWidget);
      await _tap(tester, 'Previous');
      expect(api.calls.last.uri.queryParameters, {'q': code, 'limit': '25'});
      expect(find.text('Rice'), findsOneWidget);
      await refreshShopWork(
        tester.element(find.byType(WorkStockTab)),
        _access(),
      );
      await _frames(tester);
      expect(api.calls, hasLength(5));
      expect(api.calls.last.uri.queryParameters, {'q': code, 'limit': '25'});
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'rejects mismatched, duplicate and malformed pages and retries without stale rows',
    (tester) async {
      final api = _Api();
      await _pump(tester, api);
      await _tap(tester, 'All stock');
      for (final bad in [
        _page(store: 'elsewhere'),
        _page(items: [_item, _item]),
        _page()..remove('nextCursor'),
        _page(next: ''),
        _page(
          items: [
            {..._item, 'incomingQty': 1.5},
          ],
        ),
      ]) {
        api.reply = (_) async => bad;
        await _submit(tester, 'bad');
        expect(
          find.text('Could not load stock for this store.'),
          findsOneWidget,
        );
        expect(find.text('Rice'), findsNothing);
        expect(find.text('No matching products.'), findsNothing);
      }
      api.reply = (_) async => _page(items: []);
      await _tap(tester, 'Retry');
      expect(find.text('No matching products.'), findsOneWidget);
    },
  );

  testWidgets(
    'drops late responses and search terms after branch or permission changes',
    (tester) async {
      final api = _Api();
      await _pump(tester, api);
      await _tap(tester, 'All stock');
      final pending = Completer<Map<String, dynamic>>();
      api.reply = (uri) async {
        if (uri.queryParameters.containsKey('q')) return pending.future;
        return _page(items: []);
      };
      await _submit(tester, 'old search');
      final root = _root(tester);
      root.read(_branch.notifier).state = 'hill';
      await _frames(tester);
      pending.complete(_page());
      await _frames(tester);
      expect(find.text('Rice'), findsNothing);
      expect(find.text('old search'), findsNothing);
      expect(find.text('No stock items here.'), findsOneWidget);
      final count = api.calls.length;
      root.read(_accessState.notifier).state = _access(allowed: false);
      await _frames(tester);
      expect(find.byType(TextField), findsNothing);
      root.read(_currentStore.notifier).state = 'other';
      root.read(_accessState.notifier).state = _access(store: 'other');
      await _frames(tester);
      expect(find.byType(TextField), findsNothing);
      expect(api.calls.length, count);
    },
  );
}
