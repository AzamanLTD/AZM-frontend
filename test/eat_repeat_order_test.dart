import 'package:azaman/marketplace/experiences/restaurant/eat_repeat_order.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final line = <String, dynamic>{
    'productId': 'soup',
    'quantity': 2,
    'unitPriceGhs': '1.00',
    'notes': 'Take to door',
    'options': [],
  };
  final dish = <String, dynamic>{
    'id': 'soup',
    'isAvailable': true,
    'stockQty': 3,
    'priceGhs': '12.50',
    'name': 'Soup',
  };
  final order = <String, dynamic>{
    'id': 'old',
    'status': 'COMPLETED',
    'store': {'id': 'cafe'},
    'items': [line],
  };
  final store = <String, dynamic>{
    'id': 'cafe',
    'category': 'FOOD_BEVERAGE',
    'name': 'Cafe',
    'isPausedByOwner': false,
  };
  final menu = <String, dynamic>{
    'business': store,
    'products': [dish],
  };
  plan({Map? old, Map? fresh}) => repeatMeal(
    orderId: 'old',
    storeId: 'cafe',
    order: old ?? order,
    menu: fresh ?? menu,
  );

  test(
    'rebuilds one meal at current prices without reusing private instructions',
    () {
      final bag = plan()!;
      expect(bag.subtotalGhs, '25.00');
      expect(bag.items.single.quantity, 2);
      expect(bag.items.single.request, isNull);
      expect(bag.items.single.notes, isNull);
      expect(bag.businessProfileId, 'cafe');
    },
  );
  test('rejects incomplete, mixed-store, duplicate or ambiguous orders', () {
    for (final patch in [
      {
        'store': {'id': 'other'},
      },
      {'id': 'other'},
      {'status': 'CANCELLED'},
      {
        'items': [line, line],
      },
      {
        'items': [
          line,
          {...line, 'productId': 'gone'},
        ],
      },
      {
        'items': [
          {...line, 'quantity': 1.5},
        ],
      },
    ]) {
      expect(plan(old: {...order, ...patch}), isNull);
    }
    expect(
      plan(
        fresh: {
          ...menu,
          'business': {...store, 'isPausedByOwner': true},
        },
      ),
      isNull,
    );
    expect(
      plan(
        fresh: {
          ...menu,
          'products': [dish, dish],
        },
      ),
      isNull,
    );
  });
  test(
    'refuses unavailable, insufficient or unpriced dishes and new required options',
    () {
      for (final patch in [
        {'isAvailable': false},
        {'soldOut': true},
        {'stockQty': 1},
        {'priceGhs': null},
        {
          'variants': [
            {'name': 'Large'},
          ],
        },
        {
          'modifierGroups': [
            {
              'name': 'Sauce',
              'required': true,
              'options': [
                {'name': 'Hot'},
              ],
            },
          ],
        },
      ]) {
        expect(
          plan(
            fresh: {
              ...menu,
              'products': [
                {...dish, ...patch},
              ],
            },
          ),
          isNull,
        );
      }
    },
  );
  test('rechecks exact choices and prices against the current menu', () {
    final selected = {
      ...order,
      'items': [
        {
          ...line,
          'options': [
            {'name': 'size', 'value': 'Large'},
          ],
        },
      ],
    };
    expect(plan(old: selected), isNull);
    final priced = {
      ...dish,
      'variants': [
        {'name': 'Large', 'priceDeltaGhs': '2.00'},
      ],
    };
    final bag = plan(
      old: selected,
      fresh: {
        ...menu,
        'products': [priced],
      },
    )!;
    expect(bag.items.single.variants, {'size': 'Large'});
    expect(bag.subtotalGhs, '29.00');
  });
}
