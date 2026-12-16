// =============================================================================
// DEMO SHOP CATALOGUE — a shop's menu endpoint answers with its shelves, the
// way the real server does, so the Shop experience (aisles, shelf, quick
// look) renders in the demo instead of "No products listed yet".
// =============================================================================

import 'package:flutter_test/flutter_test.dart';

import 'package:azaman/data/demo_seed_marketplace.dart';

List<Map<String, dynamic>> _products(Map<String, dynamic> menu) => [
  for (final s in menu['sections'] as List)
    ...((s as Map)['products'] as List).cast<Map<String, dynamic>>(),
];

void main() {
  test('Mr. Price has sectioned shelves with real products', () {
    final menu = DemoMarketplaceSeed.getMenu(DemoMarketplaceSeed.retailBizId);
    final sections = (menu['sections'] as List).cast<Map<String, dynamic>>();
    expect(sections.map((s) => s['name']), [
      'Fashion',
      'Home & Living',
      'Beauty',
    ]);
    expect(_products(menu).length, greaterThanOrEqualTo(8));
  });

  test('the shelf shows sizes, a low-stock and a sold-out product', () {
    final byId = {
      for (final p in _products(
        DemoMarketplaceSeed.getMenu(DemoMarketplaceSeed.retailBizId),
      ))
        p['id']: p,
    };
    expect((byId['prod-tshirt']!['imageUrls'] as List).length, 4);
    expect(byId['prod-tshirt']!['variants'], isNotEmpty);
    expect(byId['prod-mrp-kente-shirt']!['stockState'], 'LOW');
    expect(byId['prod-mrp-kente-shirt']!['stockLeft'], 3);
    expect(byId['prod-mrp-slides']!['soldOut'], true);
  });

  test('every shelf product can be looked up by id (cart and order paths)', () {
    final ids = _products(
      DemoMarketplaceSeed.getMenu(DemoMarketplaceSeed.retailBizId),
    ).map((p) => p['id'] as String);
    for (final id in ids) {
      expect(DemoMarketplaceSeed.getProductById(id)['product'], isNotNull);
    }
  });

  test('a hotel still has no menu', () {
    final menu = DemoMarketplaceSeed.getMenu(DemoMarketplaceSeed.hotelBizId);
    expect(menu['sections'], isEmpty);
  });
}
