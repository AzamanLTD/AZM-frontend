// The pay sheet for a store order covers the Home lock. A member whose money
// has locked again (a timeout, or a fresh start) used to see "Unlock to pay"
// with nothing to press: the sheet had to be closed and the order paid later
// from My orders. The locked line now asks for the PIN right there, and the
// Pay button replaces it once the server has accepted the proof.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:azaman/providers/money_access_provider.dart';
import 'package:azaman/services/app_unlock_gateway.dart';
import 'package:azaman/services/money_unlock.dart';
import 'package:azaman/services/money_unlock_flow.dart';
import 'package:azaman/widgets/marketplace/store_order_pay.dart';

class _NoDeviceAuth implements MoneyUnlockCoordinator {
  @override
  Future<bool> get isAvailable async => false;

  @override
  Future<MoneyUnlockResult> authenticate() async =>
      const MoneyUnlockResult(MoneyUnlockOutcome.unavailable);
}

class _PinGateway implements AppUnlockGateway {
  String? seenPin;

  @override
  Future<AppUnlockCapabilities> capabilities() async =>
      const AppUnlockCapabilities(
        pinConfigured: true,
        authenticatorConfigured: false,
        phoneVerified: false,
        smsUnlockAvailable: false,
      );

  @override
  Future<void> verifyPin(String pin) async {
    seenPin = pin;
    if (pin != '1234') throw const AppUnlockRefusal('PIN_INVALID');
  }

  @override
  Future<void> verifyTotp(String token) async =>
      throw const AppUnlockRefusal('TOTP_INVALID');

  @override
  Future<AppUnlockSmsChallenge> sendSmsChallenge() async =>
      throw const AppUnlockRefusal('SMS_UNAVAILABLE');

  @override
  Future<void> verifySmsChallenge({
    required String challengeId,
    required String code,
  }) async => throw const AppUnlockRefusal('CODE_INVALID');
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('a locked pay sheet unlocks in place and then offers Pay', (
    tester,
  ) async {
    final gateway = _PinGateway();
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
          moneyUnlockCoordinatorProvider.overrideWithValue(_NoDeviceAuth()),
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
    await tester.enterText(
      find.byKey(const ValueKey('money-unlock-input')),
      '1234',
    );
    await tester.pump();
    await tester.pumpAndSettle();

    expect(gateway.seenPin, '1234');
    expect(find.byKey(const ValueKey('store-pay-confirm')), findsOneWidget);
    expect(find.text('Tap to unlock and pay'), findsNothing);
  });
}
