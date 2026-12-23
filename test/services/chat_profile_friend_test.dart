// A figure the server did not send is unknown, never zero.
import 'package:flutter_test/flutter_test.dart';

import 'package:azaman/services/chat_profile_service.dart';

Map<String, dynamic> _json({Map<String, dynamic> extra = const {}}) => {
  'id': 7,
  'username': 'bella',
  'kycStatus': 'VERIFIED',
  'positiveReviews': 3,
  'negativeReviews': 0,
  'completedTransactions': 12,
  'createdAt': '2026-01-02T03:04:05Z',
  ...extra,
};

void main() {
  test('a missing completion rate and trade count are unknown (null)', () {
    final f = ChatProfileFriend.fromJson(_json());
    expect(f.tradesCompleted, isNull);
    expect(f.completionRate, isNull);
  });

  test('an unreadable value is unknown too, not zero', () {
    final f = ChatProfileFriend.fromJson(
      _json(extra: {'tradesCompleted': 'n/a', 'completionRate': ''}),
    );
    expect(f.tradesCompleted, isNull);
    expect(f.completionRate, isNull);
  });

  test('a real zero stays zero', () {
    final f = ChatProfileFriend.fromJson(
      _json(extra: {'tradesCompleted': 0, 'completionRate': 0}),
    );
    expect(f.tradesCompleted, 0);
    expect(f.completionRate, 0.0);
  });

  test('sent values read through, as numbers or strings', () {
    final f = ChatProfileFriend.fromJson(
      _json(extra: {'tradesCompleted': 41, 'completionRate': '0.97'}),
    );
    expect(f.tradesCompleted, 41);
    expect(f.completionRate, 0.97);
  });

  test('a breakdown with a missing part leaves that part unknown', () {
    final b = TrustBreakdown.fromJson({'tradesCompleted': 4});
    expect(b.tradesCompleted, 4);
    expect(b.completedTransfers, isNull);
    expect(b.closedTickets, isNull);
    expect(b.total, isNull, reason: 'a partial sum would pass for the whole');
  });

  test('a complete breakdown sums', () {
    final b = TrustBreakdown.fromJson({
      'tradesCompleted': 4,
      'completedTransfers': 5,
      'closedTickets': 1,
    });
    expect(b.total, 10);
  });
}
