// Store prices: the price the server sent, cedi first, never a made-up one.
import 'package:flutter_test/flutter_test.dart';

import 'package:azaman/marketplace/store_price.dart';
import 'package:azaman/models/business_models.dart';
import 'package:azaman/utils/az_money.dart';

BusinessProduct _p(String id, {String? ghs, double usdc = 0}) =>
    BusinessProduct.fromJson({
      'id': id,
      'businessProfileId': 'biz-1',
      'name': 'Dish $id',
      'slug': id,
      'priceUsdc': usdc,
      'priceGhs': ghs,
      'imageUrls': const <String>[],
      'isActive': true,
    });

void main() {
  group('StorePrice', () {
    test('cedi first when both exist; USDC is the second figure', () {
      final price = StorePrice.fromParts(priceGhs: '45.00', priceUsdc: 3.1);
      expect(price.primary, AzMoney.ghsExact('45.00'));
      expect(price.secondary, '${AzMoney.amount(3.1)} USDC');
      expect(price.label(), AzMoney.ghsExact('45.00'));
    });

    test('USDC only → the USDC price, labelled USDC', () {
      final price = StorePrice.fromParts(priceUsdc: 12);
      expect(price.label(), '${AzMoney.amount(12)} USDC');
      expect(price.label(), contains('USDC'));
      expect(price.secondary, isNull);
    });

    test('nothing, zero or garbage → Price unavailable, never 0', () {
      for (final price in [
        StorePrice.fromParts(),
        StorePrice.fromParts(priceUsdc: 0),
        StorePrice.fromParts(priceUsdc: double.nan),
        StorePrice.fromParts(priceUsdc: -4),
        StorePrice.fromParts(priceGhs: '0.00'),
        StorePrice.fromParts(priceGhs: '12'),
      ]) {
        expect(price.isKnown, isFalse);
        expect(price.label(), 'Price unavailable');
      }
    });

    test('"From" prefix for priced-by-choice products', () {
      expect(
        StorePrice.fromParts(priceGhs: '20.00').label(from: true),
        'From ${AzMoney.ghsExact('20.00')}',
      );
      expect(StorePrice.fromParts().label(from: true), 'Price unavailable');
    });
  });

  group('server cedi prices onto menu products', () {
    test('reads only valid exact 2dp strings from the storefront read', () {
      final map = ghsPricesFromStorefrontProducts({
        'products': [
          {'id': 'a', 'priceGhs': '45.00'},
          {'id': 'b', 'priceGhs': null},
          {'id': 'c', 'priceGhs': 12.5},
          {'id': 'd', 'priceGhs': '1.5'},
          'junk',
        ],
      });
      expect(map, {'a': '45.00'});
      expect(ghsPricesFromStorefrontProducts(null), isEmpty);
    });

    test('copies cedi prices by id; leaves the rest untouched', () {
      final products = [
        _p('a', usdc: 3),
        _p('b', usdc: 4),
        _p('c', ghs: '9.00'),
      ];
      final out = withServerGhsPrices(products, {'a': '45.00', 'c': '1.00'});
      expect(out[0].priceGhs, '45.00');
      expect(out[0].priceUsdc, 3);
      expect(identical(out[1], products[1]), isTrue);
      // A product that already has its own cedi price keeps it.
      expect(out[2].priceGhs, '9.00');
    });

    test('no map → the same list back', () {
      final products = [_p('a', usdc: 3)];
      expect(
        identical(withServerGhsPrices(products, const {}), products),
        isTrue,
      );
    });

    test('sections carry the prices through', () {
      final section = CatalogSection(
        id: 's1',
        businessProfileId: 'biz-1',
        name: 'Mains',
        displayOrder: 0,
        isActive: true,
        products: [_p('a', usdc: 3)],
      );
      final out = sectionsWithServerGhsPrices([section], {'a': '45.00'});
      expect(out.single.name, 'Mains');
      expect(out.single.products.single.priceGhs, '45.00');
    });
  });
}
