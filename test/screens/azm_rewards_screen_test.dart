// AZM REWARDS NEVER SHOWS A BALANCE IT DOES NOT HAVE.
//
// While the first load is pending or has failed the balance reads "—", an
// empty history is a calm starting state, entries are grouped by day, and the
// login streak chip only appears when the server reports a streak.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:azaman/providers/azm_reward_provider.dart';
import 'package:azaman/providers/hologram_provider.dart';
import 'package:azaman/screens/azm_rewards_screen.dart';
import 'package:azaman/services/azm_reward_service.dart';

class _Seeded extends AzmRewardNotifier {
  _Seeded(AzmRewardState s) {
    state = s;
  }

  @override
  Future<void> primeIfNeeded() async {}

  @override
  Future<void> refresh() async {}

  @override
  Future<void> loadMore() async {}
}

AzmRewardEntry _e(String id, DateTime at, {double amount = 5}) =>
    AzmRewardEntry(
      id: id,
      amount: amount,
      reason: 'Daily login $id',
      source: 'LOGIN_STREAK',
      balanceAfter: 0,
      createdAt: at,
    );

Future<void> _pump(WidgetTester tester, AzmRewardState s, double bal) async {
  await tester.binding.setSurfaceSize(const Size(420, 1800));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        azmRewardProvider.overrideWith((ref) => _Seeded(s)),
        azmBalanceProvider.overrideWithValue(bal),
      ],
      child: const MaterialApp(home: AzmRewardsScreen()),
    ),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 300));
}

void main() {
  azmLabelTests();
  setUp(() => FlutterSecureStorage.setMockInitialValues({}));

  testWidgets('a pending first load shows a dash, never 0', (tester) async {
    await _pump(tester, const AzmRewardState(loading: true), 0);
    expect(
      tester.widget<Text>(find.byKey(const ValueKey('azm-balance'))).data,
      '—',
    );
  });

  testWidgets('a failed load shows a dash and a retry', (tester) async {
    await _pump(tester, const AzmRewardState(error: 'x'), 0);
    expect(
      tester.widget<Text>(find.byKey(const ValueKey('azm-balance'))).data,
      '—',
    );
    expect(find.text('Try again'), findsOneWidget);
  });

  testWidgets('an empty history is a starting state, not a zero', (
    tester,
  ) async {
    await _pump(
      tester,
      const AzmRewardState(
        summary: AzmSummary(totalEarned: 0, currentBalance: 12.5, bySource: {}),
      ),
      12.5,
    );
    expect(
      tester.widget<Text>(find.byKey(const ValueKey('azm-balance'))).data,
      '12.50 AZM',
    );
    expect(find.text('No AZM earned yet'), findsOneWidget);
    expect(find.byKey(const ValueKey('azm-streak')), findsNothing);
  });

  testWidgets('history is grouped by day and the streak chip shows', (
    tester,
  ) async {
    final now = DateTime.now();
    await _pump(
      tester,
      AzmRewardState(
        summary: const AzmSummary(
          totalEarned: 10,
          currentBalance: 10,
          bySource: {},
          loginStreak: 4,
        ),
        rewards: [_e('a', now), _e('b', now.subtract(const Duration(days: 1)))],
      ),
      10,
    );
    expect(find.text('Today'), findsOneWidget);
    expect(find.text('Yesterday'), findsOneWidget);
    expect(find.text('4-day login streak'), findsOneWidget);
    expect(find.byKey(const ValueKey('azm-auction')), findsOneWidget);
  });
}

void azmLabelTests() {
  test('AZM points group thousands and keep two decimals', () {
    expect(azmLabel(12450), '12,450.00 AZM');
    expect(azmLabel(1), '1.00 AZM');
    expect(azmLabel(999.5), '999.50 AZM');
    expect(azmLabel(1234567.891), '1,234,567.89 AZM');
  });
}
