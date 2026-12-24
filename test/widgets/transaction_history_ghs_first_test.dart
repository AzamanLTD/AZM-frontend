// =============================================================================
// TRANSACTION HISTORY — Ghana-first row presentation (Stage 1 §4C).
//
// The row's PRIMARY amount follows the global display preference:
//   • GHS preferred (the default) → the recorded GH₵ amount is primary and
//     the recorded USDC amount rides the secondary line.
//   • USDC preferred (deliberate) → the hierarchy flips.
//
// Both values are RECORDED at initiation (amountUsdc, metadata.amountGhs,
// rateAtInitiation) — the presentation NEVER converts with today's rate,
// so a historical transaction can never be misread as today's equivalent.
// =============================================================================

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:azaman/launch/launch_edition.dart';
import 'package:azaman/models/currency_model.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/providers/transaction_history_provider.dart';
import 'package:azaman/screens/transaction_history_screen.dart';

import '../support/money_access_test_support.dart';

/// One recorded fiat deposit: GH₵ 150.00 in / 10.00 USDC out, at a recorded
/// rate of 15.0 — the amounts are historical fact, not live conversions.
TransactionRecord _recordedDeposit() => TransactionRecord(
  id: 'txn_recorded_deposit',
  rawType: 'DEPOSIT_FIAT',
  amountUsdc: 10.0,
  feeUsdc: 0,
  status: 'COMPLETED',
  createdAt: DateTime(2026, 10, 1),
  metadata: {
    'provider': 'MTN',
    'amountGhs': 150.0,
    'rateAtInitiation': 15.0,
    'counterparty': 'Ama',
  },
);

class _PinnedHistory extends TransactionHistoryNotifier {
  _PinnedHistory() : super() {
    // Pinned, offline state: one recorded deposit, no paging, no network.
    state = const TransactionHistoryState(
      items: [], // replaced below — const list can't embed the record
      isLoading: false,
      hasMore: false,
    );
    state = state.copyWith(items: [_recordedDeposit()]);
  }

  @override
  Future<void> loadMore() async {} // no network in this test
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Future<void> pumpHistory(
    WidgetTester tester, {
    DisplayCurrency? preference,
    bool fullEdition = false,
  }) async {
    SharedPreferences.setMockInitialValues(<String, Object>{
      if (preference != null) 'display_currency': preference.name,
    });
    final theme = await tester.runAsync(() async {
      final t = ThemeProvider();
      int guard = 0;
      while (!t.isLoaded && guard++ < 100) {
        await Future<void>.delayed(const Duration(milliseconds: 1));
      }
      return t;
    });
    expect(theme!.isLoaded, isTrue);

    final container = ProviderContainer(
      overrides: [
        themeProvider.overrideWith((ref) => theme),
        // The full edition, where a member can choose to see USDC.
        if (fullEdition)
          launchEditionServerProvider.overrideWith((ref) => false),
        transactionHistoryProvider.overrideWith((ref) => _PinnedHistory()),
        // The row hierarchy is the subject here, not the privacy gate (which
        // has its own suite), so the member is unlocked for the whole run.
        unlockedMoneyAccess(),
      ],
    );
    addTearDown(container.dispose);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: ThemeProvider.getThemeData(theme.currentTheme),
          home: const TransactionHistoryScreen(),
        ),
      ),
    );
    // Staggered entrance animations repeat under test; settle by fixed
    // pumps rather than pumpAndSettle so the row contract is asserted.
    await tester.pump(const Duration(milliseconds: 150));
    await tester.pump(const Duration(milliseconds: 500));
  }

  testWidgets('GHS preference (default): the recorded GH₵ amount is the '
      'only row figure; the dollar value stays on the receipt', (tester) async {
    await pumpHistory(tester);

    expect(
      // The row, and the day's net above it (one record: the same figure).
      find.text('+GH₵ 150.00'),
      findsWidgets,
      reason:
          'Ghana-first: the primary figure is the recorded cedi '
          'amount when GHS is the preferred display currency',
    );
    expect(
      find.textContaining('USDC'),
      findsNothing,
      reason:
          'the cedi is authoritative: a dollar figure only joins the row '
          'when the member chose to see dollars',
    );
  });

  testWidgets('USDC preference (deliberate): the hierarchy flips honestly', (
    tester,
  ) async {
    await pumpHistory(
      tester,
      preference: DisplayCurrency.usdc,
      fullEdition: true,
    );

    expect(
      find.text('+10.00 USDC'),
      findsOneWidget,
      reason:
          'a deliberate USDC preference makes the recorded USDC '
          'amount primary',
    );
    expect(
      find.textContaining('GH₵ 150.00'),
      findsOneWidget,
      reason: 'the recorded GHS value rides the secondary line',
    );
  });

  testWidgets('no live conversion: the row shows the RECORDED values, '
      'never a today-rate equivalent', (tester) async {
    await pumpHistory(tester);

    // The row must carry the recorded cedi figure exactly (150.00). A
    // today-rate conversion of the 10.00 USDC would give different digits.
    expect(find.textContaining('GH₵'), findsWidgets);
    expect(find.textContaining('150.00'), findsWidgets);
  });
}
