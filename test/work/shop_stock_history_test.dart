// Work mode, Shop: the stock history. Units, pictures, one store at a time, and
// never more than the server proved.
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import 'package:azaman/models/business_models.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/services/business_service.dart';
import 'package:azaman/work/shop/shop_data.dart';
import 'package:azaman/work/shop/work_shop_tab.dart';
import 'package:azaman/work/shop/work_stock_history.dart';
import 'package:azaman/work/work_ui.dart';

Map<String, dynamic> _line([Map<String, dynamic> extra = const {}]) => {
  'productId': 'p1',
  'name': 'Rice 5kg',
  'photoUrl': null,
  'change': -2,
  'before': null,
  'after': null,
  'effect': 'APPLIED',
  ...extra,
};

Map<String, dynamic> _move(
  String id, [
  Map<String, dynamic> extra = const {},
]) => {
  'id': id,
  'kind': 'SALE_TILL',
  'at': '2026-12-21T09:05:00.000Z',
  'ref': 'POS-$id',
  'held': false,
  'supplier': null,
  'by': null,
  'lineCount': 1,
  'lines': [_line()],
  ...extra,
};

class _Api extends ApiClient {
  final calls = <({Uri uri, String? store})>[];
  Object? historyError;
  Map<String, dynamic> Function(Uri uri, String? store) history = (_, _) =>
      const {'success': true, 'movements': <Object>[], 'nextCursor': null};

  Iterable<({Uri uri, String? store})> get historyCalls =>
      calls.where((c) => c.uri.path.endsWith('/stock-movements'));

  @override
  Future<http.Response> get(
    String endpoint, {
    Map<String, String>? headers,
    bool requireAuth = true,
  }) async {
    final uri = Uri.parse(endpoint);
    final store = headers?['x-azaman-business'];
    calls.add((uri: uri, store: store));
    if (uri.path.endsWith('/stock-movements')) {
      if (historyError != null) throw historyError!;
      return http.Response.bytes(
        utf8.encode(jsonEncode(history(uri, store))),
        200,
      );
    }
    return http.Response('{"success":true,"items":[]}', 200);
  }
}

StaffAccess _access(String store, Set<String> rights) => StaffAccess(
  business: BusinessProfile.fromJson({
    'id': store,
    'bizId': 'BIZ-$store',
    'businessName': store,
    'category': 'RETAIL',
  }),
  permissions: rights,
);

Future<void> _frames(WidgetTester tester, [int n = 6]) async {
  for (var i = 0; i < n; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

Future<void> _pump(WidgetTester tester, _Api api, StaffAccess access) async {
  tester.view.physicalSize = const Size(390, 2200);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  SharedPreferences.setMockInitialValues({});
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        themeProvider.overrideWith((ref) => ThemeProvider()),
        apiClientProvider.overrideWithValue(api),
      ],
      child: MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: WorkShopSection(access: access, tone: WorkTone.of(null)),
          ),
        ),
      ),
    ),
  );
  await _frames(tester);
}

Future<void> _openHistory(WidgetTester tester) async {
  await tester.tap(find.byKey(const ValueKey('stock-seg-history')));
  await _frames(tester);
}

void main() {
  test('unit receipt labels must account for every unit exactly once', () {
    List<String> notes(int units, List<String> numbers) =>
        StockMovementLine.fromJson(
          _line({
            'change': units,
            'receiptTrace': {'locationName': 'Tema', 'serialNumbers': numbers},
          }),
        ).batchNotes;

    expect(notes(1, ['00-x']), ['Tema', 'Serial 00-x']);
    expect(notes(2, ['a1', 'a2']), ['Tema', '2 serials recorded']);
    expect(notes(2, ['a1']), isEmpty);
    expect(notes(2, ['a1', 'A1']), isEmpty);
    expect(notes(1, [' 00-x']), isEmpty);
    expect(notes(-1, ['00-x']), isEmpty);
  });

  test('old or inconsistent receipts do not invent a batch', () {
    expect(StockMovementLine.fromJson(_line({})).batchNotes, isEmpty);
    expect(
      StockMovementLine.fromJson(
        _line({
          'change': 5,
          'receiptTrace': {
            'locationName': 'Osu',
            'batches': [
              {'quantity': 4, 'batch': 'A'},
            ],
          },
        }),
      ).batchNotes,
      isEmpty,
    );
  });

  TestWidgetsFlutterBinding.ensureInitialized();

  test('units are counted in words and unknown is a dash, never 0', () {
    expect(unitsText(24), '+24 units');
    expect(unitsText(-1), '−1 unit');
    expect(unitsText(0), 'No change');
    expect(unitsText(null), '—');
  });

  test('a stock figure is claimed only when the server proved it', () {
    String? note(Map<String, dynamic> extra) =>
        stockNote(StockMovementLine.fromJson(_line(extra)));
    expect(note({'before': 3, 'after': 27}), 'Stock 3 → 27');
    expect(note({'after': 4}), 'Stock — → 4');
    expect(note({'before': 4}), 'Stock 4 → no longer counted');
    expect(note({}), isNull);
    expect(note({'effect': 'NOT_TRACKED'}), contains('Not counted'));
    expect(note({'effect': 'NOT_LINKED'}), contains('Not tied'));
    expect(note({'effect': 'SOMETHING_NEW'}), contains('not recorded'));
  });

  test('only https pictures are used', () {
    String? photo(Object? url) =>
        StockMovementLine.fromJson(_line({'photoUrl': url})).photoUrl;
    expect(photo('https://res.cloudinary.com/x/a.jpg'), isNotNull);
    expect(photo('javascript:alert(1)'), isNull);
    expect(photo(null), isNull);
    expect(
      StockItem.fromJson({
        'id': 'p1',
        'name': 'Rice',
        'imageUrls': ['https://res.cloudinary.com/x/a.jpg'],
      }).photoUrl,
      isNotNull,
    );
  });

  test('an answer that is not a history is a failure, not an empty one', () {
    final api = _Api()..history = (_, _) => {'success': true};
    expect(
      TillService(api, workplaceId: 'east').stockMovements(),
      throwsFormatException,
    );
  });

  testWidgets('a worker who may only view stock reads sales and deliveries', (
    tester,
  ) async {
    final api = _Api()
      ..history = (_, _) => {
        'success': true,
        'nextCursor': null,
        'movements': [
          _move('a', {'kind': 'SALE_APP', 'ref': 'ORD-a', 'held': true}),
          _move('b', {
            'kind': 'RECEIPT',
            'ref': 'PO-00001',
            'supplier': 'Makola',
            'by': 'ama',
            'lineCount': 3,
            'lines': [
              _line({
                'change': 24,
                'before': 3,
                'after': 27,
                'packs': {'count': 2, 'size': 12},
                'receiptTrace': {
                  'locationName': 'Osu counter',
                  'batches': [
                    {'quantity': 12, 'size': 'S', 'batch': 'LOT-42'},
                    {'quantity': 12, 'size': 'M', 'bestBefore': '2028-12-01'},
                  ],
                },
              }),
            ],
          }),
        ],
      };
    await _pump(tester, api, _access('east', {'retail.view'}));
    expect(api.historyCalls, isEmpty, reason: 'asked only when opened');
    await _openHistory(tester);
    expect(find.text('Held for an app order'), findsOneWidget);
    expect(find.textContaining('not paid yet'), findsOneWidget);
    expect(find.text('Sold in the app'), findsNothing);
    expect(find.text('Received from supplier'), findsOneWidget);
    expect(find.textContaining('PO-00001 · Makola · by ama'), findsOneWidget);
    expect(find.text('+24 units'), findsOneWidget);
    expect(find.text('2 packs of 12'), findsOneWidget);
    expect(find.text('Osu counter'), findsOneWidget);
    expect(find.text('S · 12 units · Batch LOT-42'), findsOneWidget);
    expect(find.text('M · 12 units · Best before 2028-12-01'), findsOneWidget);
    expect(find.text('Stock 3 → 27'), findsOneWidget);
    expect(find.text('and 2 more lines'), findsOneWidget);
    expect(api.historyCalls.single.store, 'east');
  });

  testWidgets('distinguishes branch movements from corrections', (
    tester,
  ) async {
    final api = _Api()
      ..history = (_, _) => {
        'success': true,
        'movements': [
          for (final kind in ['DISPATCH', 'RECEIVE', 'RETURN'])
            _move(kind, {'kind': 'ADJUST', 'transferKind': kind}),
          _move('count', {'kind': 'ADJUST'}),
        ],
      };
    await _pump(tester, api, _access('east', {'retail.view'}));
    await _openHistory(tester);
    expect(find.text('Sent to another branch'), findsOneWidget);
    expect(find.text('Received from another branch'), findsOneWidget);
    expect(find.text('Returned to sending branch'), findsOneWidget);
    expect(find.text('Figure corrected'), findsOneWidget);
  });

  testWidgets('pages, then narrows on the server', (tester) async {
    final api = _Api()
      ..history = (uri, _) => switch (uri.queryParameters) {
        {'type': _} => {
          'success': true,
          'movements': <Object>[],
          'nextCursor': null,
        },
        {'cursor': _} => {
          'success': true,
          'movements': [_move('b')],
          'nextCursor': null,
        },
        _ => {
          'success': true,
          'movements': [_move('a')],
          'nextCursor': 'c1',
        },
      };
    await _pump(tester, api, _access('east', {'retail.view'}));
    await _openHistory(tester);
    await tester.tap(find.byKey(const ValueKey('stock-history-more')));
    await _frames(tester);
    expect(find.byKey(const ValueKey('stock-move-a')), findsOneWidget);
    expect(find.byKey(const ValueKey('stock-move-b')), findsOneWidget);
    expect(find.byKey(const ValueKey('stock-history-more')), findsNothing);
    expect(api.historyCalls.last.uri.queryParameters, {'cursor': 'c1'});

    await tester.tap(find.byKey(const ValueKey('stock-history-received')));
    await _frames(tester);
    expect(find.text('Nothing has moved yet'), findsOneWidget);
    expect(api.historyCalls.last.uri.queryParameters, {'type': 'RECEIPT'});
  });

  testWidgets(
    'a failure says so, is never "nothing moved", and can be retried',
    (tester) async {
      final api = _Api()
        ..historyError = ApiException(message: 'down', statusCode: 500);
      await _pump(tester, api, _access('east', {'retail.view'}));
      await _openHistory(tester);
      expect(find.text('Stock history could not be read.'), findsOneWidget);
      expect(find.text('Nothing has moved yet'), findsNothing);
      api.historyError = null;
      await tester.tap(find.byKey(const ValueKey('stock-history-retry')));
      await _frames(tester);
      expect(find.text('Nothing has moved yet'), findsOneWidget);
    },
  );

  for (final status in [401, 403]) {
    testWidgets(
      'a $status on a later page hides every movement until a fresh read',
      (tester) async {
        final api = _Api()
          ..history = (uri, _) => {
            'success': true,
            'movements': [_move(uri.queryParameters['cursor'] ?? 'first')],
            'nextCursor': uri.queryParameters.containsKey('cursor')
                ? 'c2'
                : 'c1',
          };
        await _pump(tester, api, _access('east', {'retail.view'}));
        await _openHistory(tester);
        const more = ValueKey('stock-history-more');
        await tester.tap(find.byKey(more));
        await _frames(tester);
        expect(find.textContaining('POS-first'), findsOneWidget);
        expect(find.textContaining('POS-c1'), findsOneWidget);
        api.historyError = ApiException(message: 'Denied', statusCode: status);
        await tester.tap(find.byKey(more));
        await _frames(tester);
        expect(find.textContaining('POS-'), findsNothing);
        expect(find.byKey(more), findsNothing);
        expect(
          find.byKey(const ValueKey('stock-history-problem')),
          findsOneWidget,
        );
        api.historyError = null;
        await tester.tap(find.byKey(const ValueKey('stock-history-retry')));
        await _frames(tester);
        expect(
          api.historyCalls.last.uri.queryParameters.containsKey('cursor'),
          isFalse,
        );
        expect(find.textContaining('POS-first'), findsOneWidget);
        expect(find.textContaining('POS-c1'), findsNothing);
      },
    );
  }

  testWidgets('a denied refresh withdraws the visible history', (tester) async {
    final api = _Api()
      ..history = (_, _) => {
        'success': true,
        'movements': [_move('private')],
        'nextCursor': 'next',
      };
    final access = _access('east', {'retail.view'});
    await _pump(tester, api, access);
    await _openHistory(tester);
    expect(find.textContaining('POS-private'), findsOneWidget);
    api.historyError = ApiException(message: 'Denied', statusCode: 403);
    await refreshShopWork(tester.element(find.byType(WorkShopSection)), access);
    await _frames(tester);
    expect(find.textContaining('POS-private'), findsNothing);
    expect(find.byKey(const ValueKey('stock-history-more')), findsNothing);
    expect(find.byKey(const ValueKey('stock-history-retry')), findsOneWidget);
  });

  testWidgets(
    'a transient older page failure keeps confirmed rows and retries the same cursor',
    (tester) async {
      final api = _Api()
        ..history = (uri, _) => {
          'success': true,
          'movements': [_move(uri.queryParameters['cursor'] ?? 'first')],
          'nextCursor': uri.queryParameters.containsKey('cursor') ? null : 'c1',
        };
      await _pump(tester, api, _access('east', {'retail.view'}));
      await _openHistory(tester);
      const more = ValueKey('stock-history-more');
      api.historyError = ApiException(message: 'Unavailable', statusCode: 503);
      await tester.tap(find.byKey(more));
      await _frames(tester);
      expect(find.textContaining('POS-first'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('stock-history-more-problem')),
        findsOneWidget,
      );
      api.historyError = null;
      await tester.tap(find.byKey(more));
      await _frames(tester);
      expect(find.textContaining('POS-c1'), findsOneWidget);
      expect(api.historyCalls.last.uri.queryParameters['cursor'], 'c1');
    },
  );

  testWidgets('another store starts from its own history', (tester) async {
    final api = _Api()
      ..history = (_, store) => {
        'success': true,
        'movements': [_move('$store')],
        'nextCursor': null,
      };
    await _pump(tester, api, _access('east', {'retail.view'}));
    await _openHistory(tester);
    expect(find.byKey(const ValueKey('stock-move-east')), findsOneWidget);
    await _pump(tester, api, _access('west', {'retail.view'}));
    expect(find.byKey(const ValueKey('stock-move-east')), findsNothing);
    await _openHistory(tester);
    expect(find.byKey(const ValueKey('stock-move-west')), findsOneWidget);
    expect(api.historyCalls.last.store, 'west');
  });

  testWidgets('pull to refresh asks for the open history again', (
    tester,
  ) async {
    final api = _Api();
    final access = _access('east', {'retail.view'});
    await _pump(tester, api, access);
    await _openHistory(tester);
    api.calls.clear();
    await refreshShopWork(tester.element(find.byType(WorkShopSection)), access);
    await _frames(tester);
    expect(api.historyCalls, hasLength(1));
  });
}
