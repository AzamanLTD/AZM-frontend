// What a business sells, run from the phone: found by a word, priced by
// tapping the price, sold out by a switch, added one question at a time, and
// never changed over somebody else's newer change without saying so.

import 'dart:io';

import 'package:azaman/business_goods/good_screen.dart';
import 'package:azaman/business_goods/good_steps.dart';
import 'package:azaman/business_goods/goods_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/business_page_harness.dart';

Json _good(
  String id,
  String name, {
  Object? price = '45.00',
  bool soldOut = false,
  bool hidden = false,
  bool byAzaman = false,
  bool counted = false,
  int? left,
  List<Json>? bySize,
  Object? sizes,
}) => {
  'id': id,
  'name': name,
  'priceGhs': price,
  'imageUrl': null,
  'imageUrls': <String>[],
  'section': {'id': 's1', 'name': 'Rice'},
  'counted': counted,
  'stockQty': left,
  'stockLevel': left != null && left < 5 ? 'LOW' : 'OK',
  'hidden': hidden,
  'hiddenByAzaman': byAzaman,
  'soldOut': soldOut,
  'countedGroup': bySize == null ? null : 'Size',
  'stockBySize': bySize,
  'variants': sizes,
  'modifierGroups': null,
  'estimatedDelivery': null,
  'revision': 'rev-$id',
};

/// Answers as the products doors do for a shop or a restaurant.
class _Seller extends BusinessServer {
  _Seller({this.kind = 'FOOD_BEVERAGE', super.rights, super.owner});

  @override
  final String kind;
  final asked = <Map<String, String>>[];
  final goods = <String, Json>{
    'g1': _good('g1', 'Jollof'),
    'g2': _good('g2', 'Waakye', price: null),
    'g3': _good('g3', 'Banku', soldOut: true),
  };

  @override
  Answer read(String path, Map<String, String> query) {
    if (path == '/business/catalog/sections') {
      return (
        200,
        {
          'success': true,
          'sections': [
            {'id': 's1', 'name': 'Rice'},
          ],
        },
      );
    }
    if (path == '/business/products/manage') {
      asked.add(query);
      final word = (query['q'] ?? '').toLowerCase();
      final fit = [
        for (final g in goods.values)
          if ('${g['name']}'.toLowerCase().contains(word) &&
              (query['marks'] != 'SOLD_OUT' || g['soldOut'] == true))
            g,
      ];
      return (
        200,
        {
          'success': true,
          'products': fit,
          'counts': {
            'all': goods.length,
            'soldOut': goods.values.where((g) => g['soldOut'] == true).length,
          },
          'nextCursor': null,
        },
      );
    }
    final one = goods[path.split('/').last];
    return one == null
        ? (404, {'success': false, 'message': 'Not found'})
        : (200, {'success': true, 'product': one});
  }

  @override
  Answer act(String method, String path, Json body) {
    if (path == '/restaurant/toggle-86') {
      goods[body['productId']]!['soldOut'] = body['is86ed'];
    } else if (method == 'PUT') {
      goods[path.split('/')[3]]!.addAll({
        for (final f in ['name', 'priceGhs', 'estimatedDelivery'])
          if (body.containsKey(f)) f: body[f],
      });
    }
    return (200, {'success': true});
  }
}

void main() {
  testWidgets('a word finds a dish, and the menu speaks of dishes', (
    tester,
  ) async {
    final server = _Seller();
    await showPage(tester, server, const GoodsScreen(businessId: 'b1'));
    expect(find.text('Menu'), findsWidgets);
    expect(find.text('Jollof'), findsOneWidget);
    expect(find.text('Set a price'), findsOneWidget);

    await typeIn(tester, 'goods-search', 'waa');
    await settle(tester);
    expect(find.text('Jollof'), findsNothing);
    expect(find.text('Waakye'), findsOneWidget);
    expect(server.asked.last['q'], 'waa');
  });

  testWidgets('a tap on the price changes the price and nothing else', (
    tester,
  ) async {
    final server = _Seller();
    await showPage(tester, server, const GoodsScreen(businessId: 'b1'));
    await tapKey(tester, 'good-price-g1');
    expect(find.text('What does it cost?'), findsOneWidget);
    await typeIn(tester, 'good-price', '50.5');
    await tapKey(tester, 'good-next');

    expect(server.last.method, 'PUT');
    expect(server.last.path, '/business/products/g1/save');
    expect(server.last.body['priceGhs'], '50.50');
    expect(server.last.body['revision'], 'rev-g1');
    expect(server.last.body.containsKey('priceUsdc'), isFalse);
    expect(server.last.body.containsKey('name'), isFalse);
    expect(find.textContaining('50.50'), findsOneWidget);
  });

  testWidgets('the same price again is not sent', (tester) async {
    final server = _Seller();
    await showPage(tester, server, const GoodsScreen(businessId: 'b1'));
    await tapKey(tester, 'good-price-g1');
    await tapKey(tester, 'good-next');
    expect(server.said, isEmpty);
    expect(find.text('What does it cost?'), findsNothing);
  });

  testWidgets('what Azaman hid says so, and the shop cannot show it again', (
    tester,
  ) async {
    final server = _Seller();
    server.goods['g1'] = _good('g1', 'Jollof', hidden: true, byAzaman: true);
    await showPage(tester, server, const GoodsScreen(businessId: 'b1'));
    expect(find.textContaining('Hidden by Azaman'), findsOneWidget);
    await showPage(
      tester,
      server,
      const GoodScreen(businessId: 'b1', goodId: 'g1'),
    );
    expect(find.text('Azaman hid this dish'), findsOneWidget);
    expect(find.byKey(const ValueKey('good-show')), findsNothing);
  });

  testWidgets('sold out asks how long; back on sale does not', (tester) async {
    final server = _Seller();
    await showPage(tester, server, const GoodsScreen(businessId: 'b1'));
    await tapKey(tester, 'good-sell-g1');
    expect(server.said, isEmpty);
    await tapKey(tester, 'sold-out-today');
    expect(server.last.body, {
      'productId': 'g1',
      'is86ed': true,
      'until': 'TODAY',
    });

    await tapKey(tester, 'good-sell-g3');
    expect(server.last.body, {'productId': 'g3', 'is86ed': false});
  });

  testWidgets('a refused switch stays as it was and says why', (tester) async {
    final server = _Seller()..refuse = (403, 'NOT_ALLOWED', 'Ask the owner.');
    await showPage(tester, server, const GoodsScreen(businessId: 'b1'));
    await tapKey(tester, 'good-sell-g3');
    expect(find.text('Ask the owner.'), findsOneWidget);
    expect(server.goods['g3']!['soldOut'], isTrue);
    expect(find.text('Sold out · No picture'), findsOneWidget);
  });

  testWidgets('somebody who may only look changes nothing', (tester) async {
    final server = _Seller(rights: const ['products.view'], owner: false);
    await showPage(tester, server, const GoodsScreen(businessId: 'b1'));
    expect(byKey('good-add'), findsNothing);
    expect(byKey('good-sell-g1'), findsNothing);
    await tester.tap(byKey('good-price-g1'));
    await settle(tester);
    expect(find.text('What does it cost?'), findsNothing);
  });

  testWidgets('a product is added one question at a time', (tester) async {
    final server = _Seller(kind: 'RETAIL');
    await showPage(tester, server, const GoodsScreen(businessId: 'b1'));
    await tapKey(tester, 'good-add');
    expect(find.text('What is it called?'), findsOneWidget);
    expect(find.text('What does it cost?'), findsNothing);
    await typeIn(tester, 'good-name', 'Ankara shirt');
    await tapKey(tester, 'good-next');
    await typeIn(tester, 'good-price', '120');
    await tapKey(tester, 'good-next');
    expect(find.text('Later'), findsOneWidget);
    await tapKey(tester, 'good-next');
    await tapKey(tester, 'good-section-s1');
    await tapKey(tester, 'good-next');
    expect(find.text('How many do you have?'), findsOneWidget);
    await typeIn(tester, 'good-left', '8');
    expect(server.said, isEmpty);
    await tapKey(tester, 'good-next');

    expect(server.last.path, '/business/products/save');
    final key = server.last.body['idempotencyKey'];
    expect(key, isNotEmpty);
    expect(Map.of(server.last.body)..remove('idempotencyKey'), {
      'name': 'Ankara shirt',
      'priceGhs': '120.00',
      'catalogSectionId': 's1',
      'stockQty': 8,
    });
  });

  testWidgets('a save the server broke off goes again as the same save', (
    tester,
  ) async {
    final server = _Seller()..refuse = (502, 'DOWN', 'Try again.');
    await showPage(tester, server, const GoodSteps.add(businessId: 'b1'));
    await typeIn(tester, 'good-name', 'Kelewele');
    await tapKey(tester, 'good-next');
    await typeIn(tester, 'good-price', '15');
    await tapKey(tester, 'good-next');
    await tapKey(tester, 'good-next');
    await tapKey(tester, 'good-next');
    expect(byKey('good-error'), findsOneWidget);
    await tapKey(tester, 'good-next');
    expect(server.said, hasLength(2));
    expect(
      server.said.first.body['idempotencyKey'],
      server.said.last.body['idempotencyKey'],
    );
  });

  testWidgets('a newer change by somebody else is not written over', (
    tester,
  ) async {
    final server = _Seller()..refuse = (409, 'PRODUCT_CHANGED', 'Changed.');
    await showPage(tester, server, const GoodsScreen(businessId: 'b1'));
    await tapKey(tester, 'good-price-g1');
    await typeIn(tester, 'good-price', '60');
    await tapKey(tester, 'good-next');
    expect(find.textContaining('Somebody changed it'), findsOneWidget);
    expect(server.goods['g1']!['priceGhs'], '45.00');
  });

  testWidgets('each size is counted, and the count says what was seen', (
    tester,
  ) async {
    final server = _Seller(kind: 'RETAIL');
    server.goods['g1'] = _good(
      'g1',
      'Shirt',
      counted: true,
      left: 5,
      bySize: [
        {'name': 'S', 'left': 2},
        {'name': 'M', 'left': 3},
      ],
      sizes: [
        {
          'name': 'Size',
          'required': true,
          'options': [
            {'name': 'S'},
            {'name': 'M', 'priceDeltaGhs': '10.00'},
          ],
        },
      ],
    );
    await showPage(
      tester,
      server,
      const GoodScreen(businessId: 'b1', goodId: 'g1'),
    );
    expect(find.text('S: 2, M: 3'), findsOneWidget);
    await tapKey(tester, 'good-stock-row');
    await typeIn(tester, 'good-left-S', '9');
    await tapKey(tester, 'good-next');
    expect(server.last.body['stockBySize'], [
      {'name': 'S', 'left': 9},
      {'name': 'M', 'left': 3},
    ]);
    expect(server.last.body['expectedStockBySize'], [
      {'name': 'S', 'left': 2},
      {'name': 'M', 'left': 3},
    ]);
  });

  testWidgets('sizes are made one at a time and saved together', (
    tester,
  ) async {
    final server = _Seller(kind: 'RETAIL');
    await showPage(
      tester,
      server,
      const GoodScreen(businessId: 'b1', goodId: 'g1'),
    );
    await tapKey(tester, 'good-details');
    await tapKey(tester, 'good-choices-row');
    await tapKey(tester, 'choices-size');
    await tapKey(tester, 'group-Size');
    await tapKey(tester, 'group-next');
    await typeIn(tester, 'choice-name', 'Large');
    await typeIn(tester, 'choice-adds', '10');
    await tapKey(tester, 'choice-done');
    expect(server.said, isEmpty);
    await tapKey(tester, 'choices-save');
    final sizes = server.last.body['variants'] as List;
    expect(sizes, hasLength(1));
    expect((sizes.single as Json)['options'], [
      {'name': 'Large', 'priceDeltaGhs': '10.00'},
    ]);
  });

  testWidgets('a retail guide is saved with the size and cedi price', (
    tester,
  ) async {
    final server = _Seller(kind: 'RETAIL');
    await showPage(
      tester,
      server,
      const GoodScreen(businessId: 'b1', goodId: 'g1'),
    );
    await tapKey(tester, 'good-details');
    await tapKey(tester, 'good-choices-row');
    await tapKey(tester, 'choices-size');
    await tapKey(tester, 'group-Size');
    await tapKey(tester, 'group-next');
    await typeIn(tester, 'choice-name', 'Large');
    await typeIn(tester, 'choice-adds', '10');
    await tapKey(tester, 'choice-guide');
    await tester.tap(find.text('No guide'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Shirts').last);
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField).first, '96');
    await tester.enterText(find.byType(TextFormField).at(1), '101');
    tester.testTextInput.hide();
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('Apply to size'),
      160,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Apply to size'));
    await tester.pumpAndSettle();
    await tapKey(tester, 'choice-done');
    expect(server.said, isEmpty);
    await tapKey(tester, 'choices-save');
    final sizes = server.last.body['variants'] as List;
    expect(sizes, hasLength(1));
    expect((sizes.single as Json)['options'], [
      {
        'name': 'Large',
        'priceDeltaGhs': '10.00',
        'bodySize': {
          'kind': 'shirts',
          'mm': {
            'chest': [960, 1010],
          },
        },
      },
    ]);
  });

  testWidgets('how long a customer waits is said in its own words', (
    tester,
  ) async {
    final server = _Seller();
    await showPage(
      tester,
      server,
      const GoodScreen(businessId: 'b1', goodId: 'g1'),
    );
    await tapKey(tester, 'good-details');
    await tapKey(tester, 'good-arrives-row');
    await typeIn(tester, 'good-arrives', '30 minutes');
    await tapKey(tester, 'good-next');
    expect(server.last.body['estimatedDelivery'], '30 minutes');
    expect(find.text('30 minutes'), findsOneWidget);
  });

  testWidgets('taking away asks first', (tester) async {
    final server = _Seller();
    await showPage(
      tester,
      server,
      const GoodScreen(businessId: 'b1', goodId: 'g1'),
    );
    await tapKey(tester, 'good-details');
    await tapKey(tester, 'good-away');
    expect(server.said, isEmpty);
    await tester.tap(find.text('Take it away').last);
    await settle(tester);
    expect(server.last.method, 'DELETE');
    expect(server.last.path, '/business/products/g1');
  });

  for (final (text, size) in const [
    (2.0, Size(320, 640)),
    (1.0, Size(390, 844)),
  ]) {
    testWidgets('the pages fit at text size $text', (tester) async {
      final server = _Seller();
      await showPage(
        tester,
        server,
        const GoodsScreen(businessId: 'b1'),
        text: text,
        size: size,
      );
      expect(tester.takeException(), isNull);
      await tester.tap(find.text('Jollof'));
      await settle(tester);
      expect(tester.takeException(), isNull);
      await tapKey(tester, 'good-details');
      expect(tester.takeException(), isNull);
    });
  }

  test('no page of goods says USDC', () {
    for (final f in Directory('lib/business_goods').listSync()) {
      final code = File(f.path)
          .readAsLinesSync()
          .where((l) => !l.trimLeft().startsWith('//'))
          .join('\n');
      expect(code.contains('USDC'), isFalse, reason: f.path);
    }
  });
}
