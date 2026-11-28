import 'package:flutter_test/flutter_test.dart';

import 'package:azaman/models/hotel_models.dart';

// The hotel's cancellation and no-show terms, shown before the guest pays
// (GET /marketplace/business/:bizId/stay-quote -> terms).
void main() {
  test('a hotel with terms: the sentence names the exact cutoff and the shares', () {
    final t = StayTerms.fromJson({'lateCancelHours': 48, 'lateCancelBps': 2000, 'noShowBps': 1250, 'lateFrom': '2026-12-08T00:00:00.000Z'})!;
    expect(
      t.summaryAt(DateTime.utc(2026, 12, 1)),
      'Cancel free until Tue 8 Dec, 00:00; after that the hotel keeps 20% of the stay price. '
      'If you do not show up, or cancel on the day, the hotel keeps 12.50%. The Azaman fee is not refunded.',
    );
    expect(t.toWire(), {'lateCancelHours': 48, 'lateCancelBps': 2000, 'noShowBps': 1250});
  });

  test('booked inside the late window: it says so before paying', () {
    final t = StayTerms.fromJson({'lateCancelHours': 48, 'lateCancelBps': 2000, 'lateFrom': '2026-12-08T00:00:00.000Z'})!;
    expect(t.summaryAt(DateTime.utc(2026, 12, 9)), startsWith("This stay is already inside the hotel's late window"));
  });

  test('a hotel with no terms: the stay price comes back', () {
    final t = StayTerms.fromJson({'lateCancelHours': 0, 'lateCancelBps': 0, 'noShowBps': 0})!;
    expect(t.hasLateFee, isFalse);
    expect(t.summary, startsWith('Cancel before the check-in day and the stay price comes back.'));
  });

  test('late means inside the window', () {
    final t = StayTerms.fromJson({'lateCancelHours': 24, 'lateCancelBps': 1000})!;
    final start = DateTime.utc(2026, 12, 10, 14);
    expect(t.isLate(start, DateTime.utc(2026, 12, 9, 13)), isFalse);
    expect(t.isLate(start, DateTime.utc(2026, 12, 9, 15)), isTrue);
  });

  test('a quote from an older backend carries no terms', () {
    expect(StayQuote.fromJson({'nights': 2, 'guests': 1, 'rooms': []}).terms, isNull);
    expect(StayQuote.fromJson({'nights': 2, 'guests': 1, 'rooms': [], 'terms': {'noShowBps': 500}}).terms?.noShowBps, 500);
  });
}
