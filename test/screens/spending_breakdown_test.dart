// THE SPENDING PAGE NEVER INVENTS A FIGURE.
//
// Cedi first, completed outgoing records only, "—" wherever a record behind a
// figure lacks its cedi value, no comparison unless the loaded records reach
// back past last month, and no gain or loss colouring on spending.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:azaman/providers/transaction_history_provider.dart';
import 'package:azaman/screens/activity/activity_entry.dart';
import 'package:azaman/screens/activity/spending_breakdown.dart';
import 'package:azaman/screens/spending_insights_screen.dart';

final _now = DateTime(2026, 12, 16, 12);

TransactionRecord _rec(
  String id, {
  required DateTime at,
  double? ghs = 50,
  String type = 'WITHDRAWAL_FIAT',
  String status = 'COMPLETED',
  bool out = true,
}) => TransactionRecord(
  id: id,
  rawType: type,
  amountUsdc: 0,
  status: status,
  createdAt: at,
  metadata: {'direction': out ? 'out' : 'in', 'amountGhs': ?ghs},
);

SpendingBreakdown _b(List<TransactionRecord> r, {bool hasMore = false}) =>
    SpendingBreakdown.from(
      [for (final x in r) ActivityEntry(x)],
      hasMore: hasMore,
      now: _now,
    );

void main() {
  test('this month sums completed outgoing cedi and ignores pending', () {
    final b = _b([
      _rec('a', at: DateTime(2026, 12, 3), ghs: 50),
      _rec('b', at: DateTime(2026, 12, 5), ghs: 30),
      _rec('c', at: DateTime(2026, 12, 6), ghs: 999, status: 'PENDING'),
      _rec('d', at: DateTime(2026, 12, 7), ghs: 20, out: false),
    ]);
    expect(b.spent, 80);
    expect(b.received, 20);
  });

  test(
    'one record without a cedi figure makes the total unknown, not lower',
    () {
      final b = _b([
        _rec('a', at: DateTime(2026, 12, 3), ghs: 50),
        _rec('b', at: DateTime(2026, 12, 5), ghs: null),
      ]);
      expect(b.spent, isNull);
      expect(cediLabel(b.spent), kActivityUnknown);
    },
  );

  test('no comparison until the loaded records reach past last month', () {
    final recent = [_rec('a', at: DateTime(2026, 12, 3), ghs: 50)];
    expect(_b(recent, hasMore: true).lastMonthSpent, isNull);
    expect(_b(recent, hasMore: true).changeFromLastMonth, isNull);

    final reaching = [
      _rec('a', at: DateTime(2026, 12, 3), ghs: 50),
      _rec('b', at: DateTime(2026, 11, 10), ghs: 30),
      _rec('c', at: DateTime(2026, 10, 20), ghs: 5),
    ];
    final b = _b(reaching, hasMore: true);
    expect(b.lastMonthSpent, 30);
    expect(b.changeFromLastMonth, 20);
  });

  test('kinds are sorted by cedi and shares add up to the known total', () {
    final b = _b([
      _rec('a', at: DateTime(2026, 12, 3), ghs: 75, type: 'SUSU_CONTRIBUTION'),
      _rec('b', at: DateTime(2026, 12, 4), ghs: 25),
    ]);
    expect(b.lines.first.label, activityTypeLabel('SUSU_CONTRIBUTION'));
    expect(b.lines.first.share, 0.75);
    expect(b.lines.last.share, 0.25);
  });

  test('a zero is only claimed when everything is loaded', () {
    final old = [_rec('a', at: DateTime(2026, 9, 3), ghs: 50)];
    expect(_b(old, hasMore: false).spent, 0);
    expect(_b(old, hasMore: true).spent, isNull);
    expect(_b(const [], hasMore: false).spent, isNull);
  });

  test('weeks bucket outgoing cedi from Monday, oldest first', () {
    // 16 Dec 2026 is a Wednesday; this week began Monday 14 Dec.
    final b = _b([
      _rec('a', at: DateTime(2026, 12, 14, 9), ghs: 10),
      _rec('b', at: DateTime(2026, 12, 15, 9), ghs: 15),
      _rec('c', at: DateTime(2026, 12, 8, 9), ghs: 7),
    ]);
    expect(b.weeks.length, 8);
    expect(b.weeks.last, 25);
    expect(b.weeks[6], 7);
  });

  group('screen', () {
    setUp(() => FlutterSecureStorage.setMockInitialValues({}));

    testWidgets('shows the month in cedi and a words-only comparison', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(420, 1600));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final now = DateTime.now();
      final items = [
        _rec('a', at: DateTime(now.year, now.month, 1, 10), ghs: 80),
      ];
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            transactionHistoryProvider.overrideWith((ref) => _Seeded(items)),
          ],
          child: const MaterialApp(home: SpendingInsightsScreen()),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(
        tester.widget<Text>(find.byKey(const ValueKey('spending-total'))).data,
        cediLabel(80),
      );
      expect(find.text('Where it went'), findsOneWidget);
      expect(find.textContaining('\$'), findsNothing);
    });

    testWidgets('no activity at all is a calm empty state, not zero', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(420, 1600));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            transactionHistoryProvider.overrideWith((ref) => _Seeded(const [])),
          ],
          child: const MaterialApp(home: SpendingInsightsScreen()),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.text('Nothing to show yet'), findsOneWidget);
      expect(
        tester.widget<Text>(find.byKey(const ValueKey('spending-total'))).data,
        kActivityUnknown,
      );
    });
  });
}

class _Seeded extends TransactionHistoryNotifier {
  _Seeded(List<TransactionRecord> items) {
    state = TransactionHistoryState(items: items, hasMore: false);
  }

  @override
  Future<void> loadMore() async {}

  @override
  Future<void> refresh() async {}
}
