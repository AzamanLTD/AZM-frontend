// "COMING UP" LISTS ONLY WHAT THE MEMBER SET.
//
// Billers send no due dates or amounts, so the list is the member's own
// reminder days, soonest first, with no amount and no guess for a bill that has
// no reminder.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:azaman/providers/money_access_provider.dart';

import 'package:azaman/screens/bills/bills_home_screen.dart';
import 'package:azaman/services/bills/bills_gateway.dart';

SavedBillAccount _acc(String id, int? day) => SavedBillAccount(
  id: id,
  billerId: 'ECG_PREPAID:ECG',
  billerName: 'ECG prepaid',
  categoryId: 'ELECTRICITY',
  identifierMasked: '•••• 7890',
  alias: 'Bill $id',
  isPrimary: false,
  verificationStatus: 'UNVERIFIED',
  reminderDayOfMonth: day,
);

class _Gw extends UnavailableBillsGateway {
  _Gw(this.accounts);
  final List<SavedBillAccount> accounts;

  @override
  Future<BillsAvailability> availability() async => const BillsAvailability(
    isAvailable: true,
    categories: [
      BillsCategory(id: 'ELECTRICITY', label: 'Electricity', billerCount: 1),
    ],
  );

  @override
  Future<BillsHubSnapshot> hub() async =>
      BillsHubSnapshot(savedAccounts: accounts);
}

Future<void> _pump(WidgetTester tester, List<SavedBillAccount> a) async {
  await tester.binding.setSurfaceSize(const Size(420, 2600));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  await tester.pumpWidget(
    ProviderScope(
      overrides: [billsGatewayProvider.overrideWithValue(_Gw(a))],
      child: const MaterialApp(home: BillsHomeScreen()),
    ),
  );
  await tester.pump();
  final c = ProviderScope.containerOf(tester.element(find.byType(MaterialApp)));
  final access = c.read(moneyAccessProvider);
  access.finishUnlock(access.beginUnlock());
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 400));
}

void main() {
  testWidgets('the home lists the member reminders with no amount', (
    tester,
  ) async {
    await _pump(tester, [_acc('a', 17), _acc('b', null)]);
    expect(find.byKey(const ValueKey('bills-coming-up')), findsOneWidget);
    expect(find.textContaining('Monthly, next on'), findsOneWidget);
    expect(find.textContaining('GH'), findsNothing);
  });

  testWidgets('no reminders, no Coming up section', (tester) async {
    await _pump(tester, [_acc('a', null)]);
    expect(find.byKey(const ValueKey('bills-coming-up')), findsNothing);
  });

  final now = DateTime(2026, 12, 16, 10);

  test('bills without a reminder day are not listed', () {
    expect(billsComingUp([_acc('a', null)], now), isEmpty);
    expect(billsComingUp(const [], now), isEmpty);
  });

  test('reminders are sorted by the date they next fall on', () {
    final rows = billsComingUp([
      _acc('a', 3),
      _acc('b', 20),
      _acc('c', 17),
    ], now);
    expect([for (final r in rows) r.$1.id], ['c', 'b', 'a']);
    expect(rows.first.$2.day, 17);
    expect(rows.last.$2.month, 1);
  });

  test('an out-of-range day is ignored, never clamped into a date', () {
    expect(billsComingUp([_acc('a', 0), _acc('b', 40)], now), isEmpty);
  });
}
