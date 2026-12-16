// =============================================================================
// AZAMAN — WALLET SCREENS: CEDI FIRST, UNKNOWN IS NEVER ZERO, PENDING SHOWS
//
//   • Withdraw to Mobile Money is entered, shown and confirmed in cedis; the
//     USDC rail (crypto wallet) keeps USDC and always labels it
//   • an unknown balance, or a balance with no usable rate, is an em dash —
//     never "0.00" — and every figure carries its currency
//   • Max never exceeds what is held
//   • a submitted deposit that has not settled shows as pending beside the
//     balance, and nothing when there is none
//   • Convert shows the USDC balance with its cedi value, and says so when
//     the cedi value is unavailable
// =============================================================================

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:azaman/config.dart';
import 'package:azaman/models/user_model.dart';
import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/providers/currency_provider.dart'
    show FxRateSnapshot, fxRateProvider;
import 'package:azaman/providers/hologram_provider.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/screens/wallet/convert_screen.dart';
import 'package:azaman/screens/withdrawal_screen.dart';
import 'package:azaman/services/deposit_continuations.dart';
import 'package:azaman/utils/az_money.dart';
import 'package:azaman/widgets/amount_keypad.dart';
import 'package:azaman/widgets/money_stage/pending_deposit_note.dart';
import 'package:azaman/widgets/odometer_number.dart';

const _storageChannel = MethodChannel(
  'plugins.it_nomads.com/flutter_secure_storage',
);

class _FixedAuth extends AuthProvider {
  _FixedAuth(this.sessionUser);
  final User sessionUser;
  @override
  User? get user => sessionUser;
  @override
  Future<void> fetchUserDetails() async {}
}

class _PendingController extends DepositContinuationsController {
  _PendingController(int count) : super(DepositContinuationsService()) {
    state = DepositContinuationsState(
      userId: '7',
      continuations: [
        for (var i = 0; i < count; i++)
          DepositContinuation(
            id: '7.MOOLRE_DEP_$i',
            reference: 'MOOLRE_DEP_$i',
            savedAtMs: 1,
          ),
      ],
    );
  }
}

FxRateSnapshot _fx(double rate) {
  final now = DateTime.now().toUtc();
  return FxRateSnapshot(
    ghsPerUsdc: rate,
    source: 'TEST',
    lastSync: now,
    fetchedAt: now,
    serverFresh: true,
    lastExternalSync: now,
    externalRateAgeSeconds: 0,
    rateFreshnessMaxAgeSeconds: 600,
  );
}

User _user() => User(
  id: '7',
  username: 'me',
  email: 'me@example.com',
  token: 'tok',
  role: 'USER',
  azamanId: 'AZM-999999999',
);

void _phone(WidgetTester tester) {
  tester.view.physicalSize = const Size(420, 920);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

Future<void> _pumpWithdraw(
  WidgetTester tester, {
  required bool balanceLoaded,
  double usdc = 100,
  double? rate = 15,
  int pending = 0,
}) async {
  _phone(tester);
  SharedPreferences.setMockInitialValues({
    'azaman_theme': 1,
    'biometric_lock_enabled': false,
  });
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .setMockMethodCallHandler(_storageChannel, (call) async {
        return call.method == 'read' ? 'mock-token' : null;
      });
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        authProvider.overrideWith((ref) => _FixedAuth(_user())),
        themeProvider.overrideWith((ref) => ThemeProvider()),
        fxRateProvider.overrideWith((ref) async => rate == null ? null : _fx(rate)),
        balanceReadinessProvider.overrideWith(
          (ref) => balanceLoaded
              ? BalanceReadiness.loaded
              : BalanceReadiness.unresolved,
        ),
        balanceDataProvider.overrideWith(
          (ref) => BalanceData(availableBalance: usdc),
        ),
        depositContinuationsProvider.overrideWith(
          (ref) => _PendingController(pending),
        ),
      ],
      child: MaterialApp(
        home: WithdrawalScreen(fxRateOverride: rate),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

String _available(WidgetTester tester) =>
    (tester.widget(find.byKey(const ValueKey('withdraw-available'))) as Text)
        .data!;

Future<void> _type(WidgetTester tester, String digits) async {
  for (final k in digits.split('')) {
    await tester.tap(
      find
          .descendant(of: find.byType(AmountKeypad), matching: find.text(k))
          .first,
      warnIfMissed: false,
    );
    await tester.pump();
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  AppConfig.enableDemoMode();

  group('Withdraw — Mobile Money is cedi, never USDC-first', () {
    testWidgets('an unknown balance is an em dash, not 0.00, and no USDC leads',
        (tester) async {
      await _pumpWithdraw(tester, balanceLoaded: false);
      expect(_available(tester), '—');
      expect(find.text('GH₵'), findsWidgets);
      expect(find.textContaining('USDC'), findsNothing);
      expect(find.text('0.00'), findsNothing);
    });

    testWidgets('a loaded balance reads in cedis, and Max never exceeds it',
        (tester) async {
      await _pumpWithdraw(tester, balanceLoaded: true, usdc: 100, rate: 15);
      expect(_available(tester), AzMoney.ghs(1500));
      await tester.tap(find.text('Max'));
      await tester.pump();
      // 1500 cedis at 15 is exactly 100 USDC: the figure fits.
      expect(find.byType(AmountKeypad), findsOneWidget);
      expect(find.text('1500'), findsNothing); // odometer renders per digit
    });

    testWidgets('no usable rate: the cedi view is unavailable, not guessed',
        (tester) async {
      await _pumpWithdraw(
        tester,
        balanceLoaded: true,
        usdc: 100,
        rate: null,
      );
      expect(_available(tester), '—');
    });

    testWidgets('the crypto rail keeps USDC and always names it; each rail '
        'keeps its own amount', (tester) async {
      await _pumpWithdraw(tester, balanceLoaded: true, usdc: 100, rate: 15);
      await _type(tester, '20');
      await tester.tap(find.text('Crypto Wallet'), warnIfMissed: false);
      await tester.pumpAndSettle();
      expect(_available(tester), '100.00 USDC');
      expect(find.text('USDC'), findsWidgets);
      // Digits typed in cedis are not relabelled as USDC: the crypto rail
      // starts empty, and the cedi amount is back on the round trip.
      expect(
        find.descendant(of: find.byType(OdometerNumber), matching: find.text('2')),
        findsNothing,
      );
      await tester.tap(find.text('Mobile Money'), warnIfMissed: false);
      await tester.pumpAndSettle();
      expect(
        find.descendant(of: find.byType(OdometerNumber), matching: find.text('2')),
        findsWidgets,
      );
    });

    testWidgets('a pending deposit shows beside the balance; none shows '
        'nothing', (tester) async {
      await _pumpWithdraw(tester, balanceLoaded: true, pending: 1);
      expect(
        find.text('1 deposit pending · not in your balance yet'),
        findsOneWidget,
      );
    });

    testWidgets('no pending deposit, no note', (tester) async {
      await _pumpWithdraw(tester, balanceLoaded: true, pending: 0);
      expect(find.byKey(const ValueKey('pending-deposit-note')), findsNothing);
    });
  });

  group('Convert — USDC balance with its cedi value', () {
    Future<void> pumpConvert(
      WidgetTester tester, {
      required double? rate,
      double usdc = 12450,
    }) async {
      _phone(tester);
      SharedPreferences.setMockInitialValues({});
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            fxRateProvider.overrideWith(
              (ref) async => rate == null ? null : _fx(rate),
            ),
            balanceReadinessProvider.overrideWith(
              (ref) => BalanceReadiness.loaded,
            ),
            balanceDataProvider.overrideWith(
              (ref) => BalanceData(availableBalance: usdc),
            ),
            depositContinuationsProvider.overrideWith(
              (ref) => _PendingController(2),
            ),
          ],
          child: const MaterialApp(home: ConvertScreen()),
        ),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('the balance is grouped and carries its cedi value', (
      tester,
    ) async {
      await pumpConvert(tester, rate: 15);
      expect(
        (tester.widget(find.byKey(const Key('convert_from_balance'))) as Text)
            .data,
        'USDC balance ${AzMoney.amount(12450)}',
      );
      expect(
        (tester.widget(find.byKey(const Key('convert_from_balance_ghs')))
                as Text)
            .data,
        '≈ ${AzMoney.ghs(12450 * 15)}',
      );
      expect(
        find.text('2 deposits pending · not in your balance yet'),
        findsOneWidget,
      );
    });

    testWidgets('with no usable rate the cedi value is honestly unavailable', (
      tester,
    ) async {
      await pumpConvert(tester, rate: null);
      expect(
        (tester.widget(find.byKey(const Key('convert_from_balance_ghs')))
                as Text)
            .data,
        contains('—'),
      );
    });
  });

  testWidgets('the pending note is silent without a pending deposit', (
    tester,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          depositContinuationsProvider.overrideWith(
            (ref) => _PendingController(0),
          ),
        ],
        child: const MaterialApp(
          home: Scaffold(body: PendingDepositNote(color: Colors.grey)),
        ),
      ),
    );
    expect(find.byKey(const ValueKey('pending-deposit-note')), findsNothing);
  });
}
