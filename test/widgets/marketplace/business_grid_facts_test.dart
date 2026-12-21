import 'package:flutter_test/flutter_test.dart';

import 'package:azaman/models/business_models.dart';
import 'package:azaman/widgets/marketplace/business_grid_card.dart';

BusinessProfile _biz(String category, [Map<String, dynamic>? facts]) =>
    BusinessProfile.fromJson({
      'id': 'bp-1',
      'bizId': 'BIZ-1',
      'businessName': 'Place',
      'category': category,
      'isVerified': true,
      'isSuspended': false,
      'kybStatus': 'VERIFIED',
      'user': {'id': 1, 'username': 'place'},
      if (facts != null) 'cardFacts': facts,
    });

void main() {
  const open = BusinessGridOpenStat('Open', 'Until 22:00');

  test('Eat shows hours then the prep time the server sent', () {
    final b = _biz('FOOD_BEVERAGE', {'prepMins': 25});
    expect(businessGridFacts(b, open: open), ['Open · Until 22:00', '25 min']);
  });

  test('a fact the server did not send shows a dash, never 0', () {
    final b = _biz('FOOD_BEVERAGE');
    expect(businessGridFacts(b, open: open), ['Open · Until 22:00', 'Prep —']);
    expect(
      businessGridFacts(
        _biz('HOSPITALITY', {'roomsFree': 0}),
      ).any((t) => t == 'Rooms —'),
      isFalse,
      reason: 'zero rooms free is a real answer and is shown as 0 rooms free',
    );
  });

  test('a card with nothing known has no facts line at all', () {
    expect(businessGridFacts(_biz('FOOD_BEVERAGE')), isEmpty);
    expect(businessGridFacts(_biz('HOSPITALITY')), isEmpty);
    expect(businessGridFacts(_biz('LOGISTICS')), isEmpty);
    expect(businessGridFacts(_biz('RETAIL')), isEmpty);
    expect(businessGridFacts(_biz('FUEL')), isEmpty);
  });

  test('Stay shows the lowest nightly price and rooms free', () {
    final b = _biz('HOSPITALITY', {'nightlyFromGhs': 380, 'roomsFree': 24});
    expect(businessGridFacts(b), ['From GH₵ 380 / night', '24 rooms free']);
  });

  test('Ride shows the next departure and seats left', () {
    final at = DateTime(2026, 12, 16, 23, 50);
    final b = _biz('LOGISTICS', {
      'nextDepartureAt': at.toIso8601String(),
      'seatsLeft': 1,
    });
    expect(businessGridFacts(b), ['Next 23:50', '1 seat left']);
  });

  test('Fuel shows the price per litre and pumps free', () {
    final b = _biz('FUEL', {'pricePerLitreGhs': 14.62, 'pumpsFree': 4});
    expect(businessGridFacts(b), ['GH₵ 14.62 / L', '4 pumps free']);
  });

  test('Shop shows the item count, from the server or from the products', () {
    final b = _biz('RETAIL', {'itemCount': 24});
    expect(businessGridSubtitle(b, follows: false), 'Browse shelves');
    expect(businessGridFacts(b, open: open), [
      'Open · Until 22:00',
      '24 items',
    ]);
  });
}
