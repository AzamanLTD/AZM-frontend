// Store prices: the price the server sent, cedi first, never a made-up one.
import 'package:flutter_test/flutter_test.dart';

import 'package:azaman/marketplace/store_price.dart';
import 'package:azaman/models/business_models.dart';
import 'package:azaman/models/product_options.dart';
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
  group('catalogue minimum', () {
    BusinessProduct dish({Object? variants, Object? extras}) =>
        BusinessProduct.fromJson({
          'id': 'dish',
          'businessProfileId': 'shop',
          'name': 'Rice',
          'priceGhs': '38.00',
          'variants': variants,
          'modifierGroups': extras,
        });
    Map<String, Object> choice(String name, String cost) => {
      'name': name,
      'priceDeltaGhs': cost,
    };

    test('the base alone cannot buy a required size', () {
      final p = dish(
        variants: [choice('Large', '7.00'), choice('Small', '5.00')],
      );
      expect(cataloguePriceLabel(p), 'From ${AzMoney.ghsExact("43.00")}');
      expect(p.priceGhs, '38.00');
    });
    test(
      'required extras add once and optional discounts obey their limit',
      () {
        final p = dish(
          extras: [
            {
              'name': 'Sauce',
              'required': true,
              'options': [choice('Hot', '1.05'), choice('Mild', '1.25')],
            },
            {
              'name': 'Extras',
              'maxSelection': 2,
              'options': [
                choice('A', '-0.90'),
                choice('B', '-0.25'),
                choice('C', '-0.01'),
              ],
            },
          ],
        );
        expect(startingPesewas(p), 3790);
      },
    );
    test('a selected malformed change cannot become a free option', () {
      final p = dish(variants: [choice('Large', '5.005')]);
      expect(
        configuredUnitPriceGhs(p.priceGhs, p.optionGroups, {
          p.optionGroups.single.name: ['Large'],
        }),
        isNull,
      );
    });
    test('unpriced and ambiguous selections do not promise a minimum', () {
      for (final variants in [
        [
          {'name': 'Large', 'priceDelta': 2},
        ],
        [choice('Large', '1.00'), choice('Large', '2.00')],
        [choice('Large', '-38.00')],
        [choice('Large', 'invalid')],
        [choice('Large', '999999999999999999999999.00')],
      ]) {
        expect(
          cataloguePriceLabel(dish(variants: variants)),
          'Base ${AzMoney.ghsExact("38.00")}',
        );
      }
    });
  });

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
