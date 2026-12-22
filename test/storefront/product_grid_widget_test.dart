import 'dart:async';

import 'package:azaman/storefront/core/scroll_to_products_notification.dart';
import 'package:azaman/storefront/core/storefront_tracking_scope.dart';
import 'package:azaman/storefront/models/storefront_models.dart';
import 'package:azaman/storefront/providers/storefront_provider.dart';
import 'package:azaman/storefront/widgets/product_grid_widget.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Rows as GET /api/storefront/:id/products sends them.
Map<String, dynamic> _row(
  String id,
  String name, {
  String? ghs = '85.00',
  bool soldOut = false,
}) => {
  'id': id,
  'name': name,
  'priceUsdc': 7.0,
  'priceGhs': ghs,
  'imageUrls': const <String>[],
  'soldOut': soldOut,
};

final _catalogue = [
  _row('cap', 'Canvas cap', soldOut: true),
  _row('tee', 'Everyday cotton tee'),
  _row('bag', 'Raffia bag', ghs: null),
];

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  Future<void> pump(
    WidgetTester tester,
    Map<String, dynamic> props, {
    Future<Map<String, dynamic>> Function(String id)? read,
    bool live = true,
    double width = 390,
    double textScale = 1,
    VoidCallback? onScroll,
  }) async {
    tester.view
      ..physicalSize = Size(width, 1600)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    Widget grid = ProductGridWidget(
      props: props,
      business: StorefrontBusinessInfo(name: 'Sunday Goods'),
    );
    if (live) {
      grid = StorefrontTrackingScope(businessProfileId: 'biz-1', child: grid);
    }
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          storefrontProductsProvider.overrideWith(
            (ref, id) => (read ?? (_) async => {'products': _catalogue})(id),
          ),
        ],
        child: MaterialApp(
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: TextScaler.linear(textScale)),
            child: child!,
          ),
          home: Scaffold(
            body: NotificationListener<ScrollToProductsNotification>(
              onNotification: (_) {
                onScroll?.call();
                return true;
              },
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(16),
                child: grid,
              ),
            ),
          ),
        ),
      ),
    );
  }

  Finder item(String id) => find.byKey(ValueKey('collection-item-$id'));
  double top(WidgetTester tester, String id) => tester.getTopLeft(item(id)).dy;

  testWidgets('picks show live catalogue items, in the order chosen', (
    tester,
  ) async {
    String? asked;
    await pump(
      tester,
      {
        'title': 'The weekend edit',
        'items': [_row('old', 'Outdated sample')],
        'palette': 'clay',
        'cardStyle': 'compact',
        'productIds': ['bag', 'gone', 'tee', 'tee', 4],
      },
      read: (id) async {
        asked = id;
        return {'products': _catalogue};
      },
    );
    await tester.pumpAndSettle();

    expect(asked, 'biz-1');
    expect(find.text('Outdated sample'), findsNothing);
    expect(find.text('The weekend edit'), findsOneWidget);
    expect(item('cap'), findsNothing);
    expect(top(tester, 'bag'), lessThan(top(tester, 'tee')));
    expect(find.text('GH₵\u00A085.00'), findsOneWidget);
    expect(find.text('Price unavailable'), findsOneWidget);
    expect(find.textContaining('USDC'), findsNothing);
    final title = tester.widget<Text>(find.text('The weekend edit'));
    expect(title.style?.color, const Color(0xFF823C28));
  });

  testWidgets('a section saved before picks shows the catalogue in its order', (
    tester,
  ) async {
    await pump(tester, {'title': 'Featured', 'maxItems': 2, 'columns': 2});
    await tester.pumpAndSettle();
    expect(item('cap'), findsOneWidget);
    expect(item('tee'), findsOneWidget);
    expect(item('bag'), findsNothing);
    expect(top(tester, 'cap'), top(tester, 'tee'));
    expect(find.text('Sold out'), findsOneWidget);
  });

  testWidgets('a late pick keeps its position with no page duplicates', (
    tester,
  ) async {
    await pump(
      tester,
      {
        'productIds': ['late', 'tee'],
        'cardStyle': 'compact',
      },
      read: (_) async => {
        'products': _catalogue,
        'collectionProducts': [
          _row('late', 'Late pick', soldOut: true),
          _row('tee', 'Stale name'),
          _row('other', 'Other section'),
        ],
      },
    );
    await tester.pumpAndSettle();
    expect(top(tester, 'late'), lessThan(top(tester, 'tee')));
    expect(find.text('Sold out'), findsOneWidget);
    expect(find.text('Everyday cotton tee'), findsOneWidget);
    expect(find.text('Stale name'), findsNothing);
    expect(find.text('Other section'), findsNothing);
  });

  testWidgets('feature leads with the first pick, full width', (tester) async {
    await pump(tester, {
      'cardStyle': 'feature',
      'palette': 'forest',
      'productIds': ['tee', 'bag', 'cap'],
    });
    await tester.pumpAndSettle();
    expect(
      tester.getSize(item('tee')).width,
      greaterThan(tester.getSize(item('bag')).width * 1.8),
    );
    expect(top(tester, 'bag'), top(tester, 'cap'));
    expect(tester.getSize(item('bag')), tester.getSize(item('cap')));
  });

  testWidgets('nothing is made up when picks or the catalogue are gone', (
    tester,
  ) async {
    await pump(tester, {
      'productIds': ['gone'],
    });
    await tester.pumpAndSettle();
    expect(
      find.text('These picks are not available right now'),
      findsOneWidget,
    );

    await pump(tester, {}, live: false);
    await tester.pumpAndSettle();
    expect(
      find.text('Your items appear here on the live page'),
      findsOneWidget,
    );
  });

  testWidgets('loading, failure and trying again are each said', (
    tester,
  ) async {
    final first = Completer<Map<String, dynamic>>();
    var reads = 0;
    await pump(
      tester,
      {
        'productIds': ['tee'],
      },
      read: (_) =>
          reads++ == 0 ? first.future : Future.value({'products': _catalogue}),
    );
    await tester.pump();
    expect(find.byKey(const Key('collection-loading')), findsOneWidget);
    first.completeError(Exception('offline'));
    await tester.pumpAndSettle();
    expect(find.text('These items could not be loaded'), findsOneWidget);
    await tester.tap(find.text('Try again'));
    await tester.pumpAndSettle();
    expect(item('tee'), findsOneWidget);
  });

  testWidgets('a tap takes the customer to where the item is ordered', (
    tester,
  ) async {
    var scrolls = 0;
    await pump(
      tester,
      {
        'items': [_row('tee', 'Everyday cotton tee')],
      },
      live: false,
      onScroll: () => scrolls++,
    );
    await tester.tap(item('tee'));
    expect(scrolls, 1);
  });

  for (final style in ['grid', 'feature', 'compact']) {
    testWidgets('$style fits a 320dp phone at twice the text size', (
      tester,
    ) async {
      await pump(
        tester,
        {
          'title': 'A long heading for the weekend',
          'palette': 'clay',
          'cardStyle': style,
          'columns': 3,
        },
        width: 320,
        textScale: 2,
        read: (_) async => {
          'products': [
            _row('a', 'Hand-woven kente strip scarf', ghs: '12360.00'),
            _row('b', 'Tee', soldOut: true),
            _row('c', 'Raffia market basket', ghs: null),
          ],
        },
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });
  }
}
