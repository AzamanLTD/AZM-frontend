// The Shop product page: the photo, the name and the cedi price, the size and
// colour chips (the buy button names what is still missing), the line total
// on the fixed bar, sold-out products that cannot be added, "—" for a price
// the shop never set, and "recently viewed" kept for the session.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:azaman/marketplace/shop/shop_product_page.dart';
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
          ),
        ),
      ),
    );
    await t.pump();
    await t.pump(const Duration(milliseconds: 50));
    return container;
  }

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

  testWidgets('trust rows say what protects the buyer, verified only if so', (
    t,
  ) async {
    await pump(t, _p('a'));
    await t.scrollUntilVisible(
      find.byKey(const Key('shop-product-protected')),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Paid safely in cedis'), findsOneWidget);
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
