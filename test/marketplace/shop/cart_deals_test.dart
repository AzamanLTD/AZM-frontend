import 'package:azaman/marketplace/shop/cart_deals.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final now = DateTime.utc(2026, 12, 29, 15);
  final promo = <String, Object?>{
    'scope': 'MIN_QUANTITY',
    'automatic': true,
    'buyQuantity': 3,
    'discountType': 'PERCENT',
    'discountValue': '10.0000',
    'startDate': now.toIso8601String(),
    'endDate': now.add(const Duration(hours: 4)).toIso8601String(),
    'applicableProductIds': [],
  };
  test('the public shelf shows distinct, improving package discounts', () {
    final deal = quantityTerms({
      'success': true,
      'promotions': [
        {...promo, 'buyQuantity': 6, 'discountValue': '12.5'},
        {...promo, 'buyQuantity': 5, 'discountValue': '5'},
        promo,
        {...promo, 'discountValue': 9},
      ],
    }, now);
    expect(deal?.copy, '10% off 3+ items  ·  12.5% off 6+ items');
    expect(deal?.until, now.add(const Duration(hours: 4)));
  });
  test(
    'the store never advertises expired or restricted promotions as public tiers',
    () {
      expect(
        quantityTerms({
          'success': true,
          'promotions': [
            {...promo, 'code': 'VIP'},
            {...promo, 'endDate': now.toIso8601String()},
            {
              ...promo,
              'applicableProductIds': ['p'],
            },
            {...promo, 'discountValue': 'NaN'},
            {...promo, 'scope': 'ORDER'},
          ],
        }, now),
        isNull,
      );
    },
  );
}
