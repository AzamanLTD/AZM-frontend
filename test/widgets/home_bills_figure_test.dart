// The Bills pill: progress through the current cycle toward the nearest due
// day the MEMBER set. Never a provider date, never a guessed one, and no bar
// at all when nothing is known.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:azaman/launch/launch_edition.dart';
import 'package:azaman/providers/money_access_provider.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/services/bills/bills_gateway.dart';
import 'package:azaman/widgets/home/home_module_figures.dart';
import 'package:azaman/widgets/home/wallet_modules.dart';

SavedBillAccount _bill(String id, {int? day, String? alias}) =>
    SavedBillAccount(
      id: id,
      billerId: 'ECG_PREPAID:ECG',
      billerName: 'ECG prepaid',
      categoryId: 'ELECTRICITY',
      identifierMasked: '•••• 7890',
      alias: alias,
      reminderDayOfMonth: day,
    );

MoneyAccessController _unlocked() {
  final c = MoneyAccessController();
  c.finishUnlock(c.beginUnlock());
  return c;
}

void main() {
  group('billReminderCycle', () {
    test('a day later this month is the next due date', () {
      final c = billReminderCycle(15, DateTime(2026, 12, 7, 9));
      expect(c.previous, DateTime.utc(2026, 11, 15));
      expect(c.next, DateTime.utc(2026, 12, 15));
    });

    test('a day already passed rolls to next month, across the year', () {
      final c = billReminderCycle(5, DateTime(2026, 12, 7));
      expect(c.previous, DateTime.utc(2026, 12, 5));
      expect(c.next, DateTime.utc(2027, 1, 5));
    });

    test('today is still "next" until the day is over', () {
      final c = billReminderCycle(7, DateTime(2026, 12, 7, 23, 59));
      expect(c.next, DateTime.utc(2026, 12, 7));
    });

    test('a day a month lacks falls on its last day', () {
      expect(
        billReminderCycle(31, DateTime(2027, 2, 10)).next,
        DateTime.utc(2027, 2, 28),
      );
      expect(
        billReminderCycle(31, DateTime(2028, 2, 10)).next,
        DateTime.utc(2028, 2, 29),
      );
      final april = billReminderCycle(31, DateTime(2027, 4, 2));
      expect(april.previous, DateTime.utc(2027, 3, 31));
      expect(april.next, DateTime.utc(2027, 4, 30));
    });
  });

  group('billsFigure', () {
    test('progress is the time elapsed in the cycle, worded as the '
        'member\'s own reminder', () {
      // 12 Dec, cycle 15 Nov -> 15 Dec: 27 of 30 days gone, 3 left.
      final f = billsFigure([
        _bill('a', day: 15, alias: 'Electricity'),
      ], now: DateTime(2026, 12, 12));
      expect(f.progress, closeTo(27 / 30, 1e-9));
      expect(f.semantics, 'Electricity due in 3 days, by your own reminder');
      expect(f.caution, isFalse);
    });

    test('the nearest due day leads', () {
      final f = billsFigure([
        _bill('far', day: 28, alias: 'Water'),
        _bill('near', day: 10, alias: 'Electricity'),
        _bill('none', alias: 'TV'),
      ], now: DateTime(2026, 12, 9, 12));
      expect(f.semantics, 'Electricity due tomorrow, by your own reminder');
    });

    test('due today is a full bar', () {
      final f = billsFigure([
        _bill('a', day: 7),
      ], now: DateTime(2026, 12, 7, 8));
      expect(f.progress, 1.0);
      expect(f.semantics, 'ECG prepaid due today, by your own reminder');
    });

    test('the day after, a new cycle starts near zero', () {
      final f = billsFigure([_bill('a', day: 6)], now: DateTime(2026, 12, 7));
      expect(f.progress, closeTo(1 / 31, 1e-9));
      expect(f.semantics, contains('due in 30 days'));
    });

    test('no reminder anywhere, no list, or an empty list: no bar, never '
        'an empty one', () {
      final now = DateTime(2026, 12, 7);
      expect(billsFigure(null, now: now), ModuleFigure.none);
      expect(billsFigure(const [], now: now), ModuleFigure.none);
      expect(
        billsFigure([_bill('a'), _bill('b')], now: now),
        ModuleFigure.none,
      );
    });

    test('an impossible day is ignored rather than guessed into range', () {
      final now = DateTime(2026, 12, 7);
      expect(
        billsFigure([_bill('a', day: 0), _bill('b', day: 32)], now: now),
        ModuleFigure.none,
      );
    });
  });

  group('homeBillsFigureProvider', () {
    ProviderContainer container({
      required MoneyAccessController access,
      required Future<List<SavedBillAccount>> Function() load,
    }) {
      final c = ProviderContainer(
        overrides: [
          moneyAccessProvider.overrideWith((ref) => access),
          savedBillAccountsProvider.overrideWith((ref) => load()),
        ],
      );
      addTearDown(c.dispose);
      return c;
    }

    test('locked money shows no bar and never reads the saved bills', () async {
      var reads = 0;
      final c = container(
        access: MoneyAccessController(),
        load: () async {
          reads++;
          return [_bill('a', day: 15)];
        },
      );
      expect(c.read(homeBillsFigureProvider), ModuleFigure.none);
      await Future<void>.delayed(Duration.zero);
      expect(c.read(homeBillsFigureProvider), ModuleFigure.none);
      expect(reads, 0);
    });

    test('a failed read is no bar, not an empty bar', () async {
      final c = container(
        access: _unlocked(),
        load: () async => throw const BillsUnavailableException('down'),
      );
      final sub = c.listen(homeBillsFigureProvider, (_, _) {});
      addTearDown(sub.close);
      await c
          .read(savedBillAccountsProvider.future)
          .catchError((_) => <SavedBillAccount>[]);
      await Future<void>.delayed(Duration.zero);
      expect(c.read(homeBillsFigureProvider), ModuleFigure.none);
    });

    test('a member reminder becomes a bar once the list arrives', () async {
      final c = container(
        access: _unlocked(),
        load: () async => [_bill('a', day: 15)],
      );
      final sub = c.listen(homeBillsFigureProvider, (_, _) {});
      addTearDown(sub.close);
      await c.read(savedBillAccountsProvider.future);
      final f = c.read(homeBillsFigureProvider);
      expect(f.progress, isNotNull);
      expect(f.semantics, contains('by your own reminder'));
    });
  });

  testWidgets('the Bills pill carries the reminder bar and its words', (
    tester,
  ) async {
    // The pill reads the real clock, so the reminder day is set five days
    // ahead of today: the words are then always "due in 5 days", whatever
    // day the test runs on (a fixed day turned into "due tomorrow" or "due
    // today" on the 14th and 15th).
    final dueDay = DateTime.now().add(const Duration(days: 5)).day;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          // The full edition: the Bills pill carries its reminder bar. The
          // launch edition shows no figure (see home_bubbles_test.dart).
          launchEditionServerProvider.overrideWith((ref) => false),
          moneyAccessProvider.overrideWith((ref) => _unlocked()),
          savedBillAccountsProvider.overrideWith(
            (ref) async => [_bill('a', day: dueDay, alias: 'Electricity')],
          ),
        ],
        child: MaterialApp(
          theme: ThemeProvider.getThemeData(AzamanTheme.light),
          home: const MediaQuery(
            data: MediaQueryData(size: Size(400, 900)),
            child: Scaffold(body: WalletModulesRow()),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();

    final pill = find.byKey(const ValueKey('wallet-module-bills'));
    expect(pill, findsOneWidget);
    expect(
      find.descendant(
        of: pill,
        matching: find.byWidgetPredicate(
          (w) => w is CustomPaint && w.painter is ModuleProgressArcPainter,
        ),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: pill,
        matching: find.byWidgetPredicate(
          (w) =>
              w is Semantics &&
              (w.properties.value ?? '').contains(
                'Electricity due in 5 days',
              ) &&
              (w.properties.value ?? '').contains('by your own reminder'),
        ),
      ),
      findsOneWidget,
    );
  });

  testWidgets('with no reminder the Bills pill draws no bar', (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          moneyAccessProvider.overrideWith((ref) => _unlocked()),
          savedBillAccountsProvider.overrideWith(
            (ref) async => [_bill('a', alias: 'Electricity')],
          ),
        ],
        child: MaterialApp(
          theme: ThemeProvider.getThemeData(AzamanTheme.light),
          home: const MediaQuery(
            data: MediaQueryData(size: Size(400, 900)),
            child: Scaffold(body: WalletModulesRow()),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();

    final pill = find.byKey(const ValueKey('wallet-module-bills'));
    expect(
      find.descendant(
        of: pill,
        matching: find.byWidgetPredicate(
          (w) => w is CustomPaint && w.painter is ModuleProgressArcPainter,
        ),
      ),
      findsNothing,
    );
  });
}
