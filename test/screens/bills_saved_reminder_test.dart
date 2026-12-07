// Saved bills: the member's own due-day reminder is shown as theirs, and can
// be set or cleared from the account's menu.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:azaman/providers/money_access_provider.dart';
import 'package:azaman/screens/bills/bills_saved_accounts_screen.dart';
import 'package:azaman/services/bills/bills_gateway.dart';

class _Gateway extends UnavailableBillsGateway {
  _Gateway(this.day);

  int? day;
  final List<int?> sets = <int?>[];

  SavedBillAccount get _row => SavedBillAccount(
    id: 'acc-1',
    billerId: 'ECG_PREPAID:ECG',
    billerName: 'ECG prepaid',
    categoryId: 'ELECTRICITY',
    identifierMasked: '•••• 7890',
    alias: 'Home',
    verificationStatus: 'UNVERIFIED',
    reminderDayOfMonth: day,
  );

  @override
  Future<List<SavedBillAccount>> savedAccounts() async => [_row];

  @override
  Future<SavedBillAccount> setDueReminder({
    required String accountId,
    required int? dayOfMonth,
  }) async {
    sets.add(dayOfMonth);
    day = dayOfMonth;
    return _row;
  }
}

Future<void> _pump(WidgetTester tester, _Gateway gateway) async {
  await tester.binding.setSurfaceSize(const Size(420, 2200));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  await tester.pumpWidget(
    ProviderScope(
      overrides: [billsGatewayProvider.overrideWithValue(gateway)],
      child: const MaterialApp(home: BillsSavedAccountsScreen()),
    ),
  );
  await tester.pump();
  final container = ProviderScope.containerOf(
    tester.element(find.byType(MaterialApp)),
  );
  final access = container.read(moneyAccessProvider);
  access.finishUnlock(access.beginUnlock());
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 300));
}

void main() {
  testWidgets('a reminder is labelled as the member\'s own', (tester) async {
    await _pump(tester, _Gateway(15));
    expect(find.textContaining('your reminder: 15th'), findsOneWidget);
  });

  testWidgets('no reminder, no reminder text', (tester) async {
    await _pump(tester, _Gateway(null));
    expect(find.textContaining('reminder'), findsNothing);
  });

  testWidgets('the menu sets a day, then clears it', (tester) async {
    final gateway = _Gateway(null);
    await _pump(tester, gateway);

    await tester.tap(find.byKey(const ValueKey('saved-bill-actions-acc-1')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Set a due reminder'));
    await tester.pumpAndSettle();
    expect(
      find.textContaining('Billers do not send us due dates'),
      findsOneWidget,
    );
    await tester.tap(find.byKey(const ValueKey('bills-reminder-option-3')));
    await tester.pumpAndSettle();

    expect(gateway.sets, [3]);
    expect(find.textContaining('your reminder: 3rd'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('saved-bill-actions-acc-1')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Change due reminder'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('No reminder'));
    await tester.pumpAndSettle();

    expect(gateway.sets, [3, null]);
    expect(find.textContaining('your reminder'), findsNothing);
  });
}
