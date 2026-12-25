// The pay sheet for a store order covers the Home lock. A member whose money
// has locked again (a timeout, or a fresh start) used to see "Unlock to pay"
// with nothing to press: the sheet had to be closed and the order paid later
// from My orders. The locked line now opens the unlock page over it, and the
// Pay button replaces it once the server has accepted the proof.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:azaman/services/money_unlock_flow.dart';
import 'package:azaman/services/phone_lock.dart';
import 'package:azaman/widgets/marketplace/store_order_pay.dart';

import '../support/unlock_test_support.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('a locked pay sheet unlocks in place and then offers Pay', (
    tester,
  ) async {
    final gateway = FakeUnlockServer();
    final payment = StoreOrderPayment.fromOrder({
      'status': 'AWAITING_PAYMENT',
      'currency': 'GHS',
      'amountGhs': '14.50',
      'orderRef': 'AZM-1',
      'items': [{}],
      'escrow': {
        'id': 'e1',
        'status': 'DRAFT',
        'currency': 'GHS',
        'amountGhs': '14.50',
        'feeGhs': '0.14',
      },
    }, storeName: 'Chef Abby\'s')!;
    await tester.binding.setSurfaceSize(const Size(400, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          phoneLockProvider.overrideWithValue(FakePhone(finger: false)),
          appUnlockGatewayProvider.overrideWithValue(gateway),
        ],
        child: MaterialApp(
          home: Scaffold(body: StoreOrderPaySummary(payment: payment)),
        ),
      ),
    );
    await tester.pump();

    expect(find.text('Tap to unlock and pay'), findsOneWidget);
    expect(find.byKey(const ValueKey('store-pay-confirm')), findsNothing);

    await tester.tap(find.text('Tap to unlock and pay'));
    await tester.pumpAndSettle();
    await typeUnlockPin(tester, '2468');

    expect(gateway.tried, ['2468']);
    expect(find.byKey(const ValueKey('store-pay-confirm')), findsOneWidget);
    expect(find.text('Tap to unlock and pay'), findsNothing);
  });
}
