import 'package:azaman/marketplace/shop/shop_storefront_render.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<void> _pump(
  WidgetTester tester,
  Widget child, {
  String? tier,
  bool reduced = false,
}) async {
  SharedPreferences.setMockInitialValues({
    if (tier != null) 'azaman_visual_tier_override': tier,
  });
  Widget app = MaterialApp(
    home: Scaffold(
      body: Center(child: SizedBox(width: 360, child: child)),
    ),
  );
  app = MediaQuery(
    data: MediaQueryData(disableAnimations: reduced),
    child: app,
  );
  await tester.pumpWidget(tier == null ? app : ProviderScope(child: app));
  await tester.runAsync(
    () => Future<void>.delayed(const Duration(milliseconds: 50)),
  );
  await tester.pump();
}

void main() {
  test('categories map to goods, unmatched words are general goods', () {
    expect(shopGoodsKindFor('Groceries'), ShopGoodsKind.grocery);
    expect(shopGoodsKindFor('Women Fashion'), ShopGoodsKind.fashion);
    expect(shopGoodsKindFor('Phones & Accessories'), ShopGoodsKind.tech);
    expect(shopGoodsKindFor('Skin care'), ShopGoodsKind.beauty);
    expect(shopGoodsKindFor('Home & Kitchen'), ShopGoodsKind.home);
    expect(shopGoodsKindFor('Odds and ends'), ShopGoodsKind.general);
  });

  test('the shelf plan uses only real categories, at most six', () {
    expect(shopShelfPlan(const []), isEmpty);
    expect(shopShelfPlan(const ['Groceries', ' ', 'Fashion']), [
      ShopGoodsKind.grocery,
      ShopGoodsKind.fashion,
    ]);
    expect(
      shopShelfPlan([for (var i = 0; i < 9; i++) 'Shelf $i']),
      hasLength(6),
    );
  });

  test('a product spins from four photos', () {
    expect(shopCanSpin(const ['a', 'b', 'c']), isFalse);
    expect(shopCanSpin(const ['a', 'b', 'c', ' ']), isFalse);
    expect(shopCanSpin(const ['a', 'b', 'c', 'd']), isTrue);
  });

  testWidgets('no categories: bare shelves and a dash, initial on the sign', (
    tester,
  ) async {
    await _pump(
      tester,
      const ShopStorefrontHero(categoryNames: [], storeName: 'kofi mart'),
    );
    expect(find.text('Shelves: —'), findsOneWidget);
    expect(find.text('K'), findsOneWidget);
    expect(find.byKey(const ValueKey('shop-store')), findsOneWidget);
  });

  testWidgets('real categories fill tiers in order; open state on the sign', (
    tester,
  ) async {
    await _pump(
      tester,
      const ShopStorefrontHero(
        categoryNames: ['Groceries', 'Fashion'],
        isOpen: false,
      ),
    );
    expect(find.text('2 categories on the shelves'), findsOneWidget);
    expect(find.byKey(const ValueKey('shop-goods-0-grocery')), findsOneWidget);
    expect(find.byKey(const ValueKey('shop-goods-1-fashion')), findsOneWidget);
    expect(find.byKey(const ValueKey('shop-goods-2-general')), findsNothing);
    expect(find.text('Closed'), findsOneWidget);
  });

  testWidgets('every tier builds; the sign stops under reduced motion', (
    tester,
  ) async {
    for (final tier in ['full', 'lite', 'still']) {
      await _pump(
        tester,
        const ShopStorefrontHero(categoryNames: ['Home']),
        tier: tier,
      );
    }
    await _pump(
      tester,
      const ShopStorefrontHero(categoryNames: ['Home']),
      tier: 'full',
      reduced: true,
    );
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
  });

  testWidgets('the product spin falls back when photos cannot load', (
    tester,
  ) async {
    await _pump(
      tester,
      SizedBox(
        height: 200,
        child: ShopProductSpin(
          photoUrls: const ['x://a', 'x://b', 'x://c', 'x://d'],
          fallback: const Text('no photo'),
          productName: 'Kente bag',
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.byKey(const ValueKey('shop-product-spin')), findsOneWidget);
  });
}
