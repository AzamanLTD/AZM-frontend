import 'package:flutter_test/flutter_test.dart';

import 'package:azaman/data/demo_seed_marketplace.dart';
import 'package:azaman/marketplace/shop/shop_storefront_render.dart';

void main() {
  test(
    'the demo shop has one product with enough photos to turn, and others that stay still',
    () async {
      final products =
          (DemoMarketplaceSeed.getProducts('retail-001')['products'] as List)
              .cast<Map<String, dynamic>>();
      final canSpin = {
        for (final p in products)
          p['id']: shopCanSpin((p['imageUrls'] as List).cast<String>()),
      };
      expect(canSpin['prod-tshirt'], isTrue);
      expect(canSpin['prod-throw-pillow'], isFalse);
    },
  );
}
