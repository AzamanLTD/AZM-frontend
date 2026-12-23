import 'package:flutter_test/flutter_test.dart';

import 'package:azaman/data/demo_seed_marketplace.dart';
import 'package:azaman/marketplace/experiences/restaurant/eat_renders.dart';

void main() {
  test('both restaurant menus identify the seller behind the public link', () {
    for (final entry in {
      DemoMarketplaceSeed.restaurantBizId: 'restaurant-001',
      DemoMarketplaceSeed.restaurant2BizId: 'restaurant-002',
    }.entries) {
      final sections =
          DemoMarketplaceSeed.publicMenu(entry.key)['sections'] as List;
      expect(sections, isNotEmpty);
      for (final section in sections) {
        for (final row in section['products'] as List) {
          expect(row['businessProfileId'], entry.value);
        }
      }
    }
  });
  test(
    'a demo menu section without photos shows the illustration of its kind of food',
    () {
      final sections =
          (DemoMarketplaceSeed.getMenu(
                    DemoMarketplaceSeed.restaurant2BizId,
                  )['sections']
                  as List)
              .cast<Map<String, dynamic>>();
      final bare = sections.where((s) {
        final products = (s['products'] as List).cast<Map<String, dynamic>>();
        return products.every((p) => (p['imageUrls'] as List).isEmpty);
      }).toList();
      expect(bare, hasLength(1));
      expect(eatDishKindFor(bare.first['name'] as String), EatDishKind.grill);
      // Every other section keeps its photo, so photos still win.
      expect(sections.length - bare.length, greaterThanOrEqualTo(3));
    },
  );
}
