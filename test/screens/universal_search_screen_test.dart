// UNIVERSAL SEARCH FINDS PAGES AND LOADED ACTIVITY, AND SAYS WHAT IT DOES NOT.
//
// The page lists where you can jump when the field is empty, filters pages and
// records as you type, never builds money while the lock is closed, and the
// empty state states plainly what is searched instead of implying a deeper
// search than exists.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:azaman/launch/launch_edition.dart';
import 'package:azaman/providers/transaction_history_provider.dart';
import 'package:azaman/screens/universal_search_screen.dart';
import 'package:azaman/widgets/two_tone/tone_tide.dart';

import '../support/money_access_test_support.dart';

class _Seeded extends TransactionHistoryNotifier {
  _Seeded(List<TransactionRecord> items) {
    state = TransactionHistoryState(items: items, hasMore: false);
  }

  @override
  Future<void> loadMore() async {}
}

TransactionRecord _rec(String id, String name) => TransactionRecord(
  id: id,
  rawType: 'INTERNAL_TRANSFER',
  amountUsdc: 10,
  status: 'COMPLETED',
  createdAt: DateTime(2026, 12, 15, 10),
  metadata: {'direction': 'out', 'amountGhs': 50, 'counterparty': name},
);

Future<void> _pump(WidgetTester tester, {required bool unlocked}) async {
  await tester.binding.setSurfaceSize(const Size(420, 1200));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        if (unlocked) unlockedMoneyAccess(),
        pathWaitsProvider.overrideWith((ref, path) => false),
        transactionHistoryProvider.overrideWith(
          (ref) => _Seeded([_rec('a-1', 'Ama Mensah'), _rec('b-2', 'Kofi')]),
        ),
      ],
      child: const MaterialApp(home: UniversalSearchScreen()),
    ),
  );
  await tester.pump(const Duration(milliseconds: 200));
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => FlutterSecureStorage.setMockInitialValues({}));

  testWidgets('an empty field lists the pages you can jump to', (tester) async {
    await _pump(tester, unlocked: true);
    expect(find.text('Jump to'), findsOneWidget);
    expect(
      find.byKey(const ValueKey('search-page-Send Money')),
      findsOneWidget,
    );
    final header = find.byWidgetPredicate((w) => w is ToneTide && w.anchor);
    final results = find.byWidgetPredicate(
      (w) => w is ToneTide && w.fromTop == 0,
    );
    expect(tester.getBottomLeft(header), tester.getTopLeft(results));
    expect(
      tester.getTopLeft(results).dy,
      greaterThan(
        tester.getBottomLeft(find.byKey(const ValueKey('search-field'))).dy,
      ),
    );
    expect(find.byKey(const ValueKey('search-clear')), findsNothing);
    expect(
      find.byKey(const ValueKey('search-page-Marketplace')),
      findsOneWidget,
    );
    expect(find.byKey(const ValueKey('search-page-P2P trading')), findsNothing);
    expect(find.byKey(const ValueKey('search-page-Withdraw')), findsNothing);
  });

  testWidgets('typing filters pages and shows matching activity', (
    tester,
  ) async {
    await _pump(tester, unlocked: true);
    await tester.enterText(find.byKey(const ValueKey('search-field')), 'ama');
    await tester.pump();
    expect(find.byKey(const ValueKey('search-activity-a-1')), findsOneWidget);
    expect(find.byKey(const ValueKey('search-activity-b-2')), findsNothing);
    expect(find.text('Activity'), findsOneWidget);

    await tester.enterText(find.byKey(const ValueKey('search-field')), 'susu');
    await tester.pump();
    expect(
      find.byKey(const ValueKey('search-page-Susu Groups')),
      findsOneWidget,
    );
    expect(find.text('Pages'), findsOneWidget);
  });

  testWidgets('a locked member never gets activity built', (tester) async {
    await _pump(tester, unlocked: false);
    await tester.enterText(find.byKey(const ValueKey('search-field')), 'ama');
    await tester.pump();
    expect(find.byKey(const ValueKey('search-activity-a-1')), findsNothing);
    expect(find.textContaining('Unlock your money'), findsOneWidget);
  });

  testWidgets('no match says what is searched, and clearing returns the list', (
    tester,
  ) async {
    await _pump(tester, unlocked: true);
    await tester.enterText(find.byKey(const ValueKey('search-field')), 'zzzz');
    await tester.pump();
    expect(find.text('Nothing found for "zzzz"'), findsOneWidget);
    expect(find.textContaining('Chats, settings, pages'), findsOneWidget);

    final field = tester.widget<TextField>(
      find.byKey(const ValueKey('search-field')),
    );
    expect(field.decoration!.focusedBorder, InputBorder.none);
    expect(field.decoration!.enabledBorder, InputBorder.none);
    expect(field.enableIMEPersonalizedLearning, isFalse);
    final clear = find.byKey(const ValueKey('search-clear'));
    expect(tester.getSize(clear).shortestSide, greaterThanOrEqualTo(48));
    await tester.tap(clear);
    await tester.pump();
    expect(find.text('Jump to'), findsOneWidget);
  });

  testWidgets('settings are found by what people call them, and shops are one '
      'tap away with the same words', (tester) async {
    await _pump(tester, unlocked: true);
    await tester.enterText(
      find.byKey(const ValueKey('search-field')),
      'ghana card',
    );
    await tester.pump();
    expect(find.text('Settings'), findsOneWidget);
    expect(find.byKey(const ValueKey('search-shops')), findsOneWidget);
    expect(
      find.text('Look for “ghana card” in shops and food'),
      findsOneWidget,
    );

    // One letter would list most of the settings.
    await tester.enterText(find.byKey(const ValueKey('search-field')), 'a');
    await tester.pump();
    expect(find.text('Settings'), findsNothing);
  });
}
