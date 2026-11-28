import 'package:flutter_test/flutter_test.dart';

import 'package:azaman/models/hotel_models.dart';

// The hotel's cancellation and no-show terms, shown before the guest pays
// (GET /marketplace/business/:bizId/stay-quote -> terms).
void main() {
  test('a hotel with terms: the sentence names the window and the shares', () {
    final t = StayTerms.fromJson({'lateCancelHours': 48, 'lateCancelBps': 2000, 'noShowBps': 1250})!;
    expect(
      t.summary,
      'Cancel free until 48 hours before check-in; after that the hotel keeps 20% of the stay price. '
      'If you do not show up, the hotel keeps 12.50%. The Azaman fee is not refunded.',
    );
  });

  test('a hotel with no terms: the stay price comes back', () {
    final t = StayTerms.fromJson({'lateCancelHours': 0, 'lateCancelBps': 0, 'noShowBps': 0})!;
    expect(t.hasLateFee, isFalse);
    expect(t.summary, startsWith('Cancel any time before check-in and the stay price comes back.'));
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
