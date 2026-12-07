// Menu cedi prices (backend #447): every menu item carries priceGhs (exact
// 2dp string or null); options keep their stored priceDeltaGhs. Cedi figures
// are added exactly, never converted from USDC.
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:azaman/marketplace/experiences/restaurant/restaurant_experience.dart';
import 'package:azaman/marketplace/store_price.dart';
import 'package:azaman/models/business_models.dart';
import 'package:azaman/models/product_options.dart';
import 'package:azaman/providers/cart_provider.dart';

Map<String, dynamic> _item(String id, {Object? ghs, bool omit = false}) => {
  'id': id,
  'businessProfileId': 'bp-1',
  'name': 'Dish $id',
  'slug': id,
  'priceUsdc': 3.5,
  if (!omit) 'priceGhs': ghs,
};

void main() {
  group('menu item priceGhs', () {
    test('exact 2dp kept; null, missing and garbage are unknown', () {
      expect(
        BusinessProduct.fromJson(_item('a', ghs: '55.50')).priceGhs,
        '55.50',
      );
      for (final raw in [
        _item('b'),
        _item('c', omit: true),
        _item('d', ghs: 55.5),
        _item('e', ghs: '55.5'),
        _item('f', ghs: ''),
        _item('g', ghs: '-1.00'),
      ]) {
        final p = BusinessProduct.fromJson(raw);
        expect(p.priceGhs, isNull, reason: '${raw['priceGhs']}');
        expect(p.priceUsdc, 3.5, reason: 'USDC untouched, never converted');
      }
    });

    test('a menu from #447 carries the key (even null); an older one not', () {
      expect(
        menuCarriesGhsPrices({
          'sections': [
            {
              'products': [_item('a')],
            },
          ],
          'uncategorised': [],
        }),
        isTrue,
      );
      expect(
        menuCarriesGhsPrices({
          'sections': [],
          'uncategorised': [_item('a', ghs: '5.00')],
        }),
        isTrue,
      );
      expect(
        menuCarriesGhsPrices({
          'sections': [
            {
              'products': [_item('a', omit: true)],
            },
          ],
          'uncategorised': [_item('b', omit: true)],
        }),
        isFalse,
      );
      expect(
        menuCarriesGhsPrices({'sections': [], 'uncategorised': []}),
        isFalse,
      );
      expect(menuCarriesGhsPrices(null), isFalse);
    });
  });

  group('exact cedi arithmetic', () {
    test('cediPesewas reads stored deltas exactly', () {
      expect(cediPesewas('55.50'), 5550);
      expect(cediPesewas('5'), 500);
      expect(cediPesewas('5.5'), 550);
      expect(cediPesewas('-2.00'), -200);
      expect(cediPesewas(3), 300);
      expect(cediPesewas(2.25), 225);
      expect(cediPesewas(2.255), isNull);
      expect(cediPesewas('2.255'), isNull);
      expect(cediPesewas(''), isNull);
      expect(cediPesewas(null), isNull);
      expect(cediPesewas('abc'), isNull);
    });

    test('cediUnitPrice adds stored deltas; unknown when one is missing', () {
      expect(cediUnitPrice('50.00', const []), '50.00');
      expect(
        cediUnitPrice('50.00', const [
          (usdcDelta: 0.4, ghsDeltaPesewas: 550),
          (usdcDelta: 0, ghsDeltaPesewas: null),
        ]),
        '55.50',
      );
      expect(
        cediUnitPrice('50.00', const [(usdcDelta: 0.4, ghsDeltaPesewas: null)]),
        isNull,
        reason: 'a priced option without a cedi delta is never converted',
      );
      expect(cediUnitPrice(null, const []), isNull);
      expect(
        cediUnitPrice('5.00', const [(usdcDelta: -1, ghsDeltaPesewas: -500)]),
        isNull,
        reason: 'not above zero',
      );
      expect(cediTimes('55.50', 3), '166.50');
      expect(cediTimes(null, 3), isNull);
      expect(cediDeltaLabel(550), contains('+'));
      expect(cediDeltaLabel(-200), startsWith('−'));
    });
  });

  group('option priceDeltaGhs', () {
    test('restaurant options and sizes keep the stored delta', () {
      final dish = RestaurantDish.fromJson({
        'id': 'd',
        'name': 'Waakye',
        'price': 4,
        'variants': [
          {'name': 'Large', 'priceDelta': 1, 'priceDeltaGhs': '15.00'},
          {'name': 'Small', 'priceDelta': 0},
        ],
        'modifierGroups': [
          {
            'id': 'g',
            'name': 'Extras',
            'options': [
              {
                'id': 'egg',
                'name': 'Egg',
                'priceDelta': 0.3,
                'priceDeltaGhs': '5.00',
              },
              {'id': 'gari', 'name': 'Gari', 'priceDelta': 0.1},
            ],
          },
        ],
      });
      expect(dish.variants.first.priceDeltaGhsPesewas, 1500);
      expect(dish.variants.last.priceDeltaGhsPesewas, isNull);
      expect(dish.optionGroups.single.options.first.priceDeltaGhsPesewas, 500);
      expect(
        dish.optionGroups.single.options.last.priceDeltaGhsPesewas,
        isNull,
      );

      String? ghs(Map<String, String> s) => restaurantEffectiveUnitPriceGhs(
        dish: dish,
        productPriceGhs: '60.00',
        productPriceUsdc: 4,
        selections: s,
      );
      expect(ghs(const {}), '60.00');
      expect(ghs(const {'size': 'Large', 'Extras': 'Egg'}), '80.00');
      expect(ghs(const {'size': 'Small'}), '60.00');
      expect(ghs(const {'Extras': 'Egg, Gari'}), isNull);
      // A dish repriced in its storefront configuration has no cedi price.
      expect(
        restaurantEffectiveUnitPriceGhs(
          dish: dish,
          productPriceGhs: '60.00',
          productPriceUsdc: 5,
        ),
        isNull,
      );
    });

    test('product options keep the stored delta; configured cedi price', () {
      final groups = parseProductOptions(
        [
          {'name': 'S', 'priceDelta': 0},
          {'name': 'L', 'priceDelta': 1, 'priceDeltaGhs': '12.50'},
        ],
        [
          {
            'name': 'Add-ons',
            'options': [
              {'name': 'Bag', 'priceDelta': 0.2},
            ],
          },
        ],
      );
      expect(groups.first.options.last.priceDeltaGhsPesewas, 1250);
      expect(groups.last.options.single.priceDeltaGhsPesewas, isNull);
      expect(
        configuredUnitPriceGhs('40.00', groups, {
          'Size': ['L'],
        }),
        '52.50',
      );
      expect(
        configuredUnitPriceGhs('40.00', groups, {
          'Size': ['L'],
          'Add-ons': ['Bag'],
        }),
        isNull,
      );
      expect(
        configuredUnitPriceGhs(null, groups, {
          'Size': ['S'],
        }),
        isNull,
      );
    });
  });

  group('cart cedi subtotal', () {
    setUp(() => SharedPreferences.setMockInitialValues({}));

    test('exact sum when every line has a cedi price; else null', () {
      final cart = CartNotifier();
      cart.addItem(
        businessProfileId: 'bp',
        businessName: 'B',
        productId: 'a',
        name: 'A',
        unitPrice: 3.5,
        unitPriceGhs: '55.50',
        quantity: 2,
      );
      expect(cart.state.subtotalGhs, '111.00');
      cart.addItem(
        businessProfileId: 'bp',
        businessName: 'B',
        productId: 'b',
        name: 'B',
        unitPrice: 1,
      );
      expect(cart.state.subtotalGhs, isNull, reason: 'never a partial sum');
      expect(cart.state.subtotal, 8);
    });

    test('garbage cedi is dropped; the line persists its cedi price', () {
      final cart = CartNotifier();
      cart.addItem(
        businessProfileId: 'bp',
        businessName: 'B',
        productId: 'a',
        name: 'A',
        unitPrice: 3.5,
        unitPriceGhs: '55.5',
      );
      expect(cart.state.items.single.unitPriceGhs, isNull);

      const line = CartItem(
        productId: 'a',
        name: 'A',
        unitPrice: 3.5,
        unitPriceGhs: '55.50',
        quantity: 1,
      );
      expect(CartItem.fromJson(line.toJson()).unitPriceGhs, '55.50');
      expect(
        line.toCheckoutJson().containsKey('unitPriceGhs'),
        isFalse,
        reason: 'checkout sends no cedi figure',
      );
      final legacy = Map<String, dynamic>.from(line.toJson())
        ..remove('unitPriceGhs');
      expect(CartItem.fromJson(legacy).unitPriceGhs, isNull);
    });
  });
}
