// A DEEP LINK IS NOT A KEY.
//
// A notification, a link or a page pushed by hand must not reach a live money
// page while money is locked. MoneyRouteGuard puts the unlock page in its place
// and asks at once: the page behind is never built (so it cannot fetch a
// balance, quote a fee or paint an amount) and the person keeps the address.
//
// Money that locks again while they are away hides the page and keeps what they
// were doing. The unlock page then rests until it is touched: coming back to
// the app never asks by itself.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:azaman/models/user_model.dart';
import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/providers/money_access_provider.dart';
import 'package:azaman/providers/transaction_history_provider.dart';
import 'package:azaman/screens/activity/activity_entry.dart';
import 'package:azaman/screens/activity/transaction_receipt_screen.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/services/money_unlock_flow.dart';
import 'package:azaman/services/phone_lock.dart';
import 'package:azaman/widgets/home/money_route_guard.dart';

import '../support/unlock_test_support.dart';

class _Auth extends AuthProvider {
  User? who = _user('7');

  @override
  User? get user => who;
  @override
  AuthStatus get status => AuthStatus.authenticated;

  void become(User? next) {
    who = next;
    notifyListeners();
  }
}

User _user(String id) => User(
  id: id,
  username: 'ama$id',
  email: 'ama$id@example.com',
  token: 't',
  role: 'USER',
);

/// A screen that would be a leak if it ever ran while locked: it records that
/// it was built, and paints a balance as soon as it is.
class _Money extends StatelessWidget {
  const _Money(this.builds);

  final ValueNotifier<int> builds;

  @override
  Widget build(BuildContext context) {
    builds.value++;
    return const Scaffold(
      body: Column(
        children: [
          Text('GHS 8,412.00'),
          TextField(key: ValueKey('note')),
        ],
      ),
    );
  }
}

void main() {
  late MoneyAccessController access;
  late FakePhone phone;
  late FakeUnlockServer server;
  late _Auth auth;
  late ValueNotifier<int> builds;

  Future<void> arrive(
    WidgetTester tester, {
    bool unlocked = false,
    FakePhone? phoneLock,
  }) async {
    access = MoneyAccessController();
    if (unlocked) access.finishUnlock(access.beginUnlock());
    phone = phoneLock ?? FakePhone(finger: false);
    server = FakeUnlockServer();
    auth = _Auth();
    builds = ValueNotifier(0);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authProvider.overrideWith((ref) => auth),
          currentUserProvider.overrideWith((ref) => Stream.value(auth.who)),
          moneyAccessProvider.overrideWith((ref) => access),
          phoneLockProvider.overrideWithValue(phone),
          appUnlockGatewayProvider.overrideWithValue(server),
        ],
        child: MaterialApp(
          theme: ThemeProvider.getThemeData(AzamanTheme.light),
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () => Navigator.of(context).push<void>(
                  MaterialPageRoute(
                    builder: (_) => MoneyRouteGuard(child: _Money(builds)),
                  ),
                ),
                child: const Text('Notification'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Notification'));
    await tester.pumpAndSettle();
  }

  testWidgets('locked: the unlock page is there and asks at once', (
    tester,
  ) async {
    await arrive(tester, phoneLock: FakePhone());
    expect(unlockPage(), findsOneWidget);
    expect(unlockPin(), findsOneWidget, reason: 'no button in between');
    expect(phone.asked, 1);
    expect(builds.value, 0, reason: 'the page behind never ran');
    expect(find.textContaining('GHS', skipOffstage: false), findsNothing);
  });

  testWidgets('the PIN opens the very page that was asked for', (tester) async {
    await arrive(tester);
    await typeUnlockPin(tester, '2468');
    expect(find.text('GHS 8,412.00'), findsOneWidget);
    expect(unlockPage(), findsNothing);
    expect(access.canViewMoney, isTrue, reason: 'the rest of the app too');
  });

  testWidgets('refused: still locked, still nothing behind it', (tester) async {
    await arrive(tester);
    await typeUnlockPin(tester, '1111');
    expect(builds.value, 0);
    expect(unlockPage(), findsOneWidget);
    expect(access.canViewMoney, isFalse);
  });

  testWidgets('Close goes back to where the person was', (tester) async {
    await arrive(tester);
    await tester.tap(find.byKey(const ValueKey('unlock-close')));
    await tester.pumpAndSettle();
    expect(find.text('Notification'), findsOneWidget);
    expect(unlockPage(), findsNothing);
    expect(builds.value, 0);
  });

  testWidgets('unlocked: straight to the page', (tester) async {
    await arrive(tester, unlocked: true);
    expect(find.text('GHS 8,412.00'), findsOneWidget);
    expect(unlockPage(), findsNothing);
    expect(phone.asked, 0);
  });

  testWidgets('money unlocked elsewhere opens it without going again', (
    tester,
  ) async {
    await arrive(tester);
    access.finishUnlock(access.beginUnlock());
    await tester.pumpAndSettle();
    expect(find.text('GHS 8,412.00'), findsOneWidget);
  });

  testWidgets('locked while away: hidden, kept, and nothing asks by itself', (
    tester,
  ) async {
    await arrive(tester, unlocked: true, phoneLock: FakePhone(answer: true));
    await tester.enterText(find.byKey(const ValueKey('note')), 'for the rice');
    final built = builds.value;
    access.lock();
    await tester.pumpAndSettle();

    expect(find.text('GHS 8,412.00'), findsNothing);
    expect(find.semantics.byLabel(RegExp('GHS')), findsNothing);
    expect(tester.testTextInput.isVisible, isFalse);
    expect(phone.asked, 0, reason: 'opening the app never asks');
    expect(unlockPin(), findsNothing);

    await tester.tap(find.byKey(const ValueKey('unlock-start')));
    await tester.pumpAndSettle();
    expect(phone.asked, 1);
    expect(find.text('GHS 8,412.00'), findsOneWidget);
    expect(find.text('for the rice'), findsOneWidget);
    expect(builds.value, built, reason: 'the same page, not a new one');
  });

  testWidgets(
    'a receipt relocks and another member cannot recover it by unlocking',
    (tester) async {
      await arrive(tester, unlocked: true);
      final entry = ActivityEntry(
        TransactionRecord(
          id: 'private-receipt-123',
          rawType: 'DEPOSIT_FIAT',
          amountUsdc: 0,
          status: 'COMPLETED',
          createdAt: DateTime(2026),
          metadata: {'amountGhs': 82},
        ),
      );
      final context = tester.element(find.byType(_Money));
      TransactionReceiptScreen.open(context, entry);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      final share = find.byKey(const ValueKey('receipt-share'));
      expect(share, findsOneWidget);
      access.lock();
      await tester.pump();
      expect(share, findsNothing);
      expect(unlockPage(), findsOneWidget);
      access.finishUnlock(access.beginUnlock());
      await tester.pump();
      expect(share, findsOneWidget);
      access.lock();
      auth.become(_user('8'));
      await tester.pump();
      access.finishUnlock(access.beginUnlock());
      await tester.pump();
      expect(
        find.byKey(const ValueKey('receipt-share'), skipOffstage: false),
        findsNothing,
      );
    },
  );

  testWidgets('somebody else signed in finds nothing of it', (tester) async {
    await arrive(tester, unlocked: true);
    await tester.enterText(find.byKey(const ValueKey('note')), 'for the rice');
    access.lock();
    auth.become(_user('8'));
    await tester.pumpAndSettle();
    expect(find.text('for the rice', skipOffstage: false), findsNothing);
    expect(find.textContaining('GHS', skipOffstage: false), findsNothing);
    expect(unlockPage(), findsOneWidget);
  });
}
