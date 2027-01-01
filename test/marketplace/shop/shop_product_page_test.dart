// The Shop product page: the photo, the name and the cedi price, the size and
// colour chips (the buy button names what is still missing), the line total
// on the fixed bar, sold-out products that cannot be added, "—" for a price
// the shop never set, and "recently viewed" kept for the session.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:azaman/marketplace/shop/shop_product_page.dart';
import 'package:azaman/marketplace/shop/recent_shop_visits.dart';
import 'package:azaman/models/business_models.dart';
import 'package:azaman/providers/cart_provider.dart';

BusinessProduct _p(
  String id, {
  String name = 'Cotton Crew Tee',
  String? priceGhs = '25.50',
  Map<String, dynamic> extra = const {},
}) => BusinessProduct.fromJson({
  'id': id,
  'businessProfileId': 'biz-1',
  'name': name,
  'slug': id,
  'priceUsdc': priceGhs == null ? null : 2.0,
  'priceGhs': priceGhs,
  'isActive': true,
  'description': 'Soft cotton.',
  ...extra,
});

final _business = BusinessProfile.fromJson({
  'id': 'biz-1',
  'bizId': 'BIZ-SHOP01',
  'businessName': 'Mr. Price',
  'category': 'RETAIL',
  'isVerified': true,
  'isSuspended': false,
  'kybStatus': 'VERIFIED',
});

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues(<String, Object>{}));

  test('recently viewed keeps the newest first, once each, capped', () {
    var seen = <BusinessProduct>[];
    for (var i = 0; i < 10; i++) {
      seen = shopRecentlyViewedWith(seen, _p('p$i'));
    }
    expect(seen.length, 8);
    expect(seen.first.id, 'p9');
    seen = shopRecentlyViewedWith(seen, _p('p5'));
    expect(seen.first.id, 'p5');
    expect(seen.where((p) => p.id == 'p5').length, 1);
  });

  test('a blocker beats the price: unavailable, then the missing choice', () {
    expect(
      shopAddBlocker(unavailable: 'Sold out', selectionProblem: 'Choose Size.'),
      'Sold out',
    );
    expect(
      shopAddBlocker(unavailable: null, selectionProblem: 'Choose Size.'),
      'Choose Size.',
    );
    expect(shopAddBlocker(unavailable: null, selectionProblem: null), isNull);
  });

  Future<ProviderContainer> pump(
    WidgetTester t,
    BusinessProduct product, {
    List<BusinessProduct> more = const [],
    bool returnsToBag = false,
  }) async {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    await t.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => t.binding.setSurfaceSize(null));
    await t.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          home: ShopProductPage(
            business: _business,
            product: product,
            moreFromShop: more,
            returnsToBag: returnsToBag,
          ),
        ),
      ),
    );
    await t.pump();
    await t.pump(const Duration(milliseconds: 50));
    return container;
  }

  testWidgets('successful adds leave the returning storefront bag visible', (
    t,
  ) async {
    final c = await pump(t, _p('a'), returnsToBag: true);
    await t.tap(find.byKey(const Key('shop-product-add')));
    await t.pump();
    await t.pump(const Duration(milliseconds: 250));
    expect(c.read(cartProvider).itemCount, 1);
    expect(find.byType(SnackBar), findsNothing);
  });

  testWidgets('one left limits the stepper and prevents a second add', (
    t,
  ) async {
    final c = await pump(
      t,
      _p('a', extra: {'stockState': 'LOW', 'stockLeft': 1}),
    );
    expect(
      t.widget<InkWell>(find.byKey(const Key('shop-product-plus'))).onTap,
      isNull,
    );
    final add = find.byKey(const Key('shop-product-add'));
    await t.tap(add);
    await t.pump();
    await t.pump(const Duration(milliseconds: 50));
    expect(c.read(cartProvider).itemCount, 1);
    expect(tester(t, add).onPressed, isNull);
    c.read(cartProvider.notifier).incrementItem('a');
    expect(c.read(cartProvider).itemCount, 1);
  });

  testWidgets('a different seller never appears inside this shop', (t) async {
    final other = _p('other', extra: {'businessProfileId': 'biz-2'});
    final c = await pump(t, _p('a'), more: [other]);
    final seller = BusinessProfile.fromJson({
      'id': 'biz-2',
      'businessName': 'Other shop',
    });
    c.read(shopVisitsProvider.notifier).state = [
      (seller: seller, product: other),
    ];
    await t.pump();
    expect(find.byKey(const Key('shop-product-recent')), findsNothing);
    expect(find.byKey(const Key('shop-product-more')), findsNothing);
  });

  testWidgets(
    'hub checks the seller and outlet before opening the current listing',
    (t) async {
      var current = _p('a', extra: {'businessProfileId': 'biz-2'});
      final c = ProviderContainer(
        overrides: [
          refreshShopListingProvider.overrideWithValue((id) async => current),
        ],
      );
      addTearDown(c.dispose);
      c.read(shopVisitsProvider.notifier).state = [
        (seller: _business, product: _p('a')),
      ];
      await t.pumpWidget(
        UncontrolledProviderScope(
          container: c,
          child: const MaterialApp(home: Scaffold(body: RecentShopVisits())),
        ),
      );
      await t.tap(find.byKey(const Key('recent-shop-visits')));
      await t.pumpAndSettle();
      final row = find.byKey(const Key('recent-biz-1-a'));
      await t.tap(row);
      await t.pumpAndSettle();
      expect(
        find.text('This listing is no longer available here.'),
        findsOneWidget,
      );
      current = _p('a', extra: {'locationId': 'new-outlet'});
      await t.tap(row);
      await t.pumpAndSettle();
      expect(find.byType(ShopProductPage), findsNothing);
      current = _p('a', name: 'Updated tee');
      await t.tap(row);
      await t.pumpAndSettle();
      final page = t.widget<ShopProductPage>(find.byType(ShopProductPage));
      expect(page.business.id, 'biz-1');
      expect(page.product.name, 'Updated tee');
    },
  );

  testWidgets('the hub hides on clear and resets when accounts change', (
    t,
  ) async {
    final account = StateProvider<String?>((ref) => 'first');
    final c = ProviderContainer(
      overrides: [
        shopVisitAccountProvider.overrideWith((ref) => ref.watch(account)),
      ],
    );
    addTearDown(c.dispose);
    final visits = [(seller: _business, product: _p('a'))];
    c.read(shopVisitsProvider.notifier).state = visits;
    await t.pumpWidget(
      UncontrolledProviderScope(
        container: c,
        child: const MaterialApp(home: Scaffold(body: RecentShopVisits())),
      ),
    );
    await t.tap(find.byKey(const Key('recent-shop-visits')));
    await t.pumpAndSettle();
    await t.tap(find.text('Clear'));
    await t.pumpAndSettle();
    expect(find.byType(ListTile), findsNothing);
    c.read(shopVisitsProvider.notifier).state = visits;
    await t.pump();
    c.read(account.notifier).state = 'second';
    await t.pump();
    expect(c.read(shopVisitsProvider), isEmpty);
    expect(find.byType(ListTile), findsNothing);
  });

  final sizes = {
    'variants': [
      {
        'name': 'Size',
        'options': [
          {'name': 'M'},
          {'name': 'L'},
        ],
      },
    ],
  };

  testWidgets('shows the name, the cedi price and the total on the bar', (
    t,
  ) async {
    await pump(t, _p('a'));
    expect(find.text('Cotton Crew Tee'), findsOneWidget);
    expect(find.byKey(const Key('shop-product-price')), findsOneWidget);
    expect(find.textContaining('25.50'), findsWidgets);
    await t.tap(find.byKey(const Key('shop-product-plus')));
    await t.pump();
    expect(find.text('Add to bag · GH₵ 51.00'), findsOneWidget);
  });

  testWidgets(
    'a published range compares locally and never selects the option',
    (t) async {
      await pump(
        t,
        _p(
          'tee',
          extra: {
            'category': 'RETAIL',
            'stockBySize': [
              {'name': 'M', 'soldOut': true},
              {'name': 'L', 'left': 1},
            ],
            'variants': [
              {
                'name': 'M',
                'bodySize': {
                  'kind': 'shirts',
                  'mm': {
                    'chest': [905, 990],
                  },
                },
              },
              {
                'name': 'L',
                'bodySize': {
                  'kind': 'shirts',
                  'mm': {
                    'chest': [991, 1100],
                  },
                },
              },
            ],
          },
        ),
      );
      final open = find.text('My sizes');
      await t.scrollUntilVisible(
        open,
        180,
        scrollable: find.byType(Scrollable).first,
      );
      await t.ensureVisible(open);
      await t.tap(open);
      await t.pumpAndSettle();
      expect(find.textContaining('Still needed'), findsNWidgets(2));
      await t.enterText(find.byKey(const Key('measure-value')), '96');
      await t.pump();
      expect(find.textContaining('Within this store'), findsOneWidget);
      expect(find.textContaining('M \u00b7 Sold out'), findsOneWidget);
      expect(find.textContaining('Outside range'), findsOneWidget);
      await t.ensureVisible(find.text('Save sizes'));
      await t.tap(find.text('Save sizes'));
      await t.pumpAndSettle();
      expect(
        tester(t, find.byKey(const Key('shop-product-add'))).onPressed,
        isNull,
      );
    },
  );

  testWidgets('sold out and low counts follow the chosen size', (t) async {
    await pump(
      t,
      _p(
        'a',
        extra: {
          ...sizes,
          'stockBySize': [
            {'name': 'M', 'soldOut': true},
            {'name': 'L', 'left': 1},
          ],
        },
      ),
    );
    final add = find.byKey(const Key('shop-product-add'));
    final medium = find.byKey(const ValueKey('shop-option-Size-M'));
    await t.scrollUntilVisible(
      medium,
      200,
      scrollable: find.byType(Scrollable).first,
    );
    // Leave the whole swatch row clear of the pinned header after it settles.
    await Scrollable.ensureVisible(t.element(medium), alignment: .5);
    await t.pumpAndSettle();
    await t.tap(medium);
    await t.pump();
    expect(tester(t, add).onPressed, isNull);
    expect(find.text('Sold out'), findsOneWidget);
    await t.tap(find.byKey(const ValueKey('shop-option-Size-L')));
    await t.pump();
    expect(tester(t, add).onPressed, isNotNull);
    expect(
      t.widget<InkWell>(find.byKey(const Key('shop-product-plus'))).onTap,
      isNull,
    );
  });

  testWidgets('a product with sizes asks for one before it can be added', (
    t,
  ) async {
    await pump(t, _p('a', extra: sizes));
    final add = find.byKey(const Key('shop-product-add'));
    expect(tester(t, add).onPressed, isNull);
    await t.scrollUntilVisible(
      find.byKey(const ValueKey('shop-option-Size-L')),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await t.tap(find.byKey(const ValueKey('shop-option-Size-L')));
    await t.pump();
    expect(tester(t, add).onPressed, isNotNull);
  });

  testWidgets('a sold-out product says so and cannot be added', (t) async {
    await pump(t, _p('a', extra: {'soldOut': true}));
    expect(
      tester(t, find.byKey(const Key('shop-product-add'))).onPressed,
      isNull,
    );
    expect(find.text('Sold out'), findsWidgets);
    expect(find.byKey(const Key('shop-product-plus')), findsNothing);
  });

  testWidgets('a price the shop never set is a dash, never zero', (t) async {
    await pump(t, _p('a', priceGhs: null));
    expect(find.text('Price unavailable'), findsOneWidget);
    expect(find.text('—'), findsWidgets);
    expect(
      tester(t, find.byKey(const Key('shop-product-add'))).onPressed,
      isNull,
    );
  });

  testWidgets('payment instructions require external payment and review', (
    t,
  ) async {
    await pump(t, _p('a'));
    await t.scrollUntilVisible(
      find.byKey(const Key('shop-product-protected')),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Pay the shop directly'), findsOneWidget);
    expect(find.textContaining('Wait for the shop to accept'), findsOneWidget);
    expect(find.textContaining('Pay outside Azaman'), findsOneWidget);
    expect(find.textContaining('upload proof'), findsOneWidget);
    expect(find.textContaining('payment is held'), findsNothing);
    expect(find.byKey(const Key('shop-product-verified')), findsOneWidget);
    // No invented promises: nothing about free delivery.
    expect(find.textContaining('Free delivery'), findsNothing);
  });

  testWidgets('adding puts the line in the cart', (t) async {
    final c = await pump(t, _p('a'));
    await t.tap(find.byKey(const Key('shop-product-add')));
    await t.pump();
    await t.pump(const Duration(milliseconds: 50));
    expect(c.read(cartProvider).items.single.productId, 'a');
    expect(c.read(cartProvider).items.single.unitPriceGhs, '25.50');
  });

  testWidgets('this product joins "recently viewed"; others show on a rail', (
    t,
  ) async {
    final c = await pump(
      t,
      _p('a'),
      more: [_p('b', name: 'Kente Print Shirt')],
    );
    expect(c.read(shopRecentlyViewedProvider).map((p) => p.id), ['a']);
    await t.scrollUntilVisible(
      find.byKey(const Key('shop-product-more')),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('More from Mr. Price'), findsOneWidget);
    expect(find.text('Kente Print Shirt'), findsOneWidget);
  });
}

FilledButton tester(WidgetTester t, Finder f) => t.widget<FilledButton>(f);
