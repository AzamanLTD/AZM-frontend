// The honesty rules of the Activity timeline: direction from the one source of
// truth, an unknown figure printed as "—" (never 0), nothing called done before
// the server says so, and insights built only from completed, loaded records.
import 'package:flutter_test/flutter_test.dart';

import 'package:azaman/providers/transaction_history_provider.dart';
import 'package:azaman/screens/activity/activity_entry.dart';

TransactionRecord _rec({
  String type = 'INTERNAL_TRANSFER',
  double usdc = 10,
  String status = 'COMPLETED',
  DateTime? at,
  Map<String, dynamic>? meta,
}) => TransactionRecord(
  id: 'id-1234567890abcdef',
  rawType: type,
  amountUsdc: usdc,
  status: status,
  createdAt: at ?? DateTime(2026, 12, 15, 10),
  metadata: meta,
);

void main() {
  test('direction follows isOutbound, not the category', () {
    final out = ActivityEntry(_rec(meta: {'direction': 'out', 'amountGhs': 50}));
    final inn = ActivityEntry(_rec(meta: {'direction': 'in', 'amountGhs': 50}));
    expect(out.amountText(cediFirst: true), '\u{2212}GH\u{20B5} 50.00');
    expect(inn.amountText(cediFirst: true), '+GH\u{20B5} 50.00');
  });

  test('an unknown cedi figure is a dash, never zero', () {
    final e = ActivityEntry(_rec(usdc: 0, meta: {'direction': 'in'}));
    expect(e.ghs, isNull);
    expect(e.amountText(cediFirst: true), kActivityUnknown);
    expect(cediLabel(null), kActivityUnknown);
  });

  test('the recorded rate stands in for a missing cedi figure', () {
    final e = ActivityEntry(
      _rec(usdc: 10, meta: {'direction': 'in', 'rateAtInitiation': 15.0}),
    );
    expect(e.ghs, 150);
  });

  test('only COMPLETED reads as done', () {
    expect(activityStatusOf('COMPLETED'), ActivityStatus.completed);
    expect(activityStatusOf('PENDING'), ActivityStatus.pending);
    expect(activityStatusOf('FAILED'), ActivityStatus.failed);
    expect(activityStatusOf('SOMETHING_NEW'), ActivityStatus.other);
    expect(ActivityEntry(_rec(status: 'PENDING')).statusWord, 'Pending');
    expect(ActivityEntry(_rec()).statusWord, isNull);
  });

  test('insights count completed records only and stay unknown when unsure', () {
    final now = DateTime(2026, 12, 15, 12);
    final entries = [
      ActivityEntry(
        _rec(at: now, meta: {'direction': 'out', 'amountGhs': 40}),
      ),
      ActivityEntry(
        _rec(
          at: now,
          status: 'PENDING',
          meta: {'direction': 'out', 'amountGhs': 999},
        ),
      ),
      ActivityEntry(
        _rec(at: now, meta: {'direction': 'in', 'amountGhs': 100}),
      ),
    ];
    final i = ActivityInsights.from(entries, hasMore: false, now: now);
    expect(i.spent, 40);
    expect(i.received, 100);
    expect(i.weekSpend.last, 40);

    final unknown = ActivityInsights.from(
      [ActivityEntry(_rec(at: now, usdc: 0, meta: {'direction': 'out'}))],
      hasMore: false,
      now: now,
    );
    expect(unknown.spent, isNull);
  });

  test('a true zero is only claimed when everything is loaded', () {
    final now = DateTime(2026, 12, 15, 12);
    final inOnly = [
      ActivityEntry(_rec(at: now, meta: {'direction': 'in', 'amountGhs': 5})),
    ];
    expect(ActivityInsights.from(inOnly, hasMore: false, now: now).spent, 0);
    expect(ActivityInsights.from(inOnly, hasMore: true, now: now).spent, isNull);
  });

  test('day headers speak plainly', () {
    final now = DateTime(2026, 12, 15, 9);
    expect(dayHeaderLabel(DateTime(2026, 12, 15), now: now), 'Today');
    expect(dayHeaderLabel(DateTime(2026, 12, 14), now: now), 'Yesterday');
    expect(dayHeaderLabel(DateTime(2026, 12, 11), now: now), 'Friday');
    expect(dayHeaderLabel(DateTime(2026, 11, 2), now: now), '2 Nov');
  });
}
