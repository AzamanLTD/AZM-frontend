// CREATING THE FIRST PIN INSIDE THE UNLOCK SHEET.
//
// A new member has no PIN, and sign-up never asks for one, so the first money
// tap used to be a dead end. When the SERVER says the account has no unlock
// method at all, the sheet becomes "Create your PIN": choose, type it again,
// and only after the server stores it AND then accepts it does the sheet say
// unlocked. What is pinned here:
//
//   * the create sheet appears only for a server-confirmed "no method", never
//     for an unknown (failed) read;
//   * too-easy PINs and mismatches are refused, shake-clear, and send nothing;
//   * the PIN goes through the gateway only, once, after both entries agree;
//   * "Not now" returns without unlocking and creates nothing;
//   * a saved-but-not-accepted PIN never claims success;
//   * the boxes have spoken labels that never contain the digits.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:azaman/demo/demo_state.dart';
import 'package:azaman/services/app_unlock_gateway.dart';
import 'package:azaman/services/money_unlock.dart';
import 'package:azaman/services/money_unlock_flow.dart';
import 'package:azaman/widgets/home/money_unlock_sheet.dart';

class _CreateGateway implements AppUnlockGateway, PinCreationGateway {
  _CreateGateway({this.createRefusal, this.verifyRefusal, this.refreshCaps});

  final AppUnlockRefusal? createRefusal;
  final AppUnlockRefusal? verifyRefusal;
  final AppUnlockCapabilities? refreshCaps;

  final List<String> created = [];
  final List<String> verified = [];
  int capsCalls = 0;

  @override
  Future<void> createPin(String pin) async {
    if (createRefusal != null) throw createRefusal!;
    created.add(pin);
  }

  @override
  Future<void> verifyPin(String pin) async {
    verified.add(pin);
    if (verifyRefusal != null) throw verifyRefusal!;
  }

  @override
  Future<AppUnlockCapabilities> capabilities() async {
    capsCalls++;
    return refreshCaps ?? AppUnlockCapabilities.none;
  }

  @override
  Future<void> verifyTotp(String token) async =>
      throw const AppUnlockRefusal('TOTP_NOT_CONFIGURED');

  @override
  Future<AppUnlockSmsChallenge> sendSmsChallenge() async =>
      throw const AppUnlockRefusal('PHONE_UNVERIFIED');

  @override
  Future<void> verifySmsChallenge({
    required String challengeId,
    required String code,
  }) async => throw const AppUnlockRefusal('CHALLENGE_INVALID');
}

/// The server answered, and the account has no unlock method.
const _noMethod = AppUnlockCapabilities(
  pinConfigured: false,
  authenticatorConfigured: false,
  phoneVerified: false,
  smsUnlockAvailable: false,
);

const _hasPin = AppUnlockCapabilities(
  pinConfigured: true,
  authenticatorConfigured: false,
  phoneVerified: false,
  smsUnlockAvailable: false,
);

class _Opened {
  MoneyUnlockResult? result;
  bool done = false;
}

Future<_Opened> _open(
  WidgetTester tester, {
  required AppUnlockGateway gateway,
  required AppUnlockCapabilities capabilities,
  Size size = const Size(390, 844),
  bool reducedMotion = false,
}) async {
  final opened = _Opened();
  await tester.binding.setSurfaceSize(size);
  addTearDown(() => tester.binding.setSurfaceSize(null));
  await tester.pumpWidget(
    ProviderScope(
      child: MediaQuery(
        data: MediaQueryData(
          size: size,
          disableAnimations: reducedMotion,
        ),
        child: MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => Center(
                child: ElevatedButton(
                  onPressed: () async {
                    opened.result = await showMoneyUnlockSheet(
                      context,
                      gateway: gateway,
                      capabilities: capabilities,
                      userId: 'user_new',
                    );
                    opened.done = true;
                  },
                  child: const Text('open'),
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
  return opened;
}

Future<void> _type(WidgetTester tester, String digits) async {
  await tester.enterText(
    find.byKey(const ValueKey('money-unlock-input')),
    digits,
  );
  await tester.pump();
  await tester.pumpAndSettle();
}

String _fieldText(WidgetTester tester) => tester
    .widget<TextField>(find.byKey(const ValueKey('money-unlock-input')))
    .controller!
    .text;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('no method on the server: the sheet says Create your PIN', (
    tester,
  ) async {
    await _open(tester, gateway: _CreateGateway(), capabilities: _noMethod);

    expect(find.text('Create your PIN'), findsOneWidget);
    expect(find.text('Choose 4 digits'), findsOneWidget);
    expect(
      find.byKey(const ValueKey('money-unlock-empty-state')),
      findsNothing,
      reason: 'the dead end is gone',
    );
    expect(find.text('Not now'), findsOneWidget);
  });

  testWidgets('an unknown read is not "no PIN": no create sheet', (
    tester,
  ) async {
    await _open(
      tester,
      gateway: _CreateGateway(),
      capabilities: AppUnlockCapabilities.none,
    );

    expect(find.text('Create your PIN'), findsNothing);
    expect(
      find.byKey(const ValueKey('money-unlock-empty-state')),
      findsOneWidget,
    );
  });

  testWidgets('an account that already has a PIN is asked for it, not to '
      'create one', (tester) async {
    await _open(tester, gateway: _CreateGateway(), capabilities: _hasPin);
    expect(find.text('Create your PIN'), findsNothing);
    expect(find.text('Unlock your money'), findsOneWidget);
  });

  testWidgets('choose, confirm, then the server stores it and accepts it', (
    tester,
  ) async {
    final gateway = _CreateGateway();
    final opened = await _open(
      tester,
      gateway: gateway,
      capabilities: _noMethod,
    );

    await _type(tester, '2580');
    expect(find.text('Type your PIN again'), findsOneWidget);
    expect(gateway.created, isEmpty, reason: 'nothing is sent after one entry');
    expect(_fieldText(tester), '', reason: 'the boxes empty for the second');

    await _type(tester, '2580');

    expect(gateway.created, ['2580'], reason: 'stored exactly once');
    expect(gateway.verified, ['2580'], reason: 'then the server checks it');
    expect(opened.done, isTrue);
    expect(opened.result?.outcome, MoneyUnlockOutcome.unlocked);
    expect(find.byKey(const ValueKey('money-unlock-sheet')), findsNothing);
    final prefs = await SharedPreferences.getInstance();
    expect(
      prefs.getString(moneyUnlockPreferenceKey('user_new')),
      AppUnlockMethod.pin.name,
      reason: 'the method (never the PIN) is remembered',
    );
    for (final value in prefs.getKeys().map(prefs.get)) {
      expect('$value'.contains('2580'), isFalse, reason: 'PIN never stored');
    }
  });

  testWidgets('too-easy PINs are refused in plain words and send nothing', (
    tester,
  ) async {
    final gateway = _CreateGateway();
    await _open(tester, gateway: gateway, capabilities: _noMethod);

    for (final weak in ['0000', '1234', '4321', '1212']) {
      await _type(tester, weak);
      expect(
        find.byKey(const ValueKey('money-unlock-error')),
        findsOneWidget,
        reason: '$weak must be refused',
      );
      expect(_fieldText(tester), '', reason: 'boxes clear after $weak');
      expect(find.text('Choose 4 digits'), findsOneWidget);
    }
    expect(gateway.created, isEmpty);
    expect(gateway.verified, isEmpty);

    await _type(tester, '0000');
    expect(find.textContaining('same digit'), findsOneWidget);
    await _type(tester, '1234');
    expect(find.textContaining('run of digits'), findsOneWidget);
  });

  testWidgets('a mismatch clears the boxes, says so, and sends nothing', (
    tester,
  ) async {
    final gateway = _CreateGateway();
    await _open(tester, gateway: gateway, capabilities: _noMethod);

    await _type(tester, '2580');
    await _type(tester, '2581');

    expect(find.textContaining('did not match'), findsOneWidget);
    expect(_fieldText(tester), '');
    expect(find.text('Type your PIN again'), findsOneWidget);
    expect(gateway.created, isEmpty);

    // A second mismatch is refused again (the error clears as soon as the
    // member types, so each refusal shows afresh).
    await _type(tester, '2582');
    expect(find.textContaining('did not match'), findsOneWidget);
    expect(gateway.created, isEmpty);

    // And the right one still goes through.
    await _type(tester, '2580');
    expect(gateway.created, ['2580']);
  });

  testWidgets('Start over goes back to choosing', (tester) async {
    final gateway = _CreateGateway();
    await _open(tester, gateway: gateway, capabilities: _noMethod);

    await _type(tester, '2580');
    await tester.tap(find.byKey(const ValueKey('money-unlock-start-over')));
    await tester.pumpAndSettle();

    expect(find.text('Choose 4 digits'), findsOneWidget);
    await _type(tester, '7391');
    await _type(tester, '7391');
    expect(gateway.created, ['7391'], reason: 'the first choice was dropped');
  });

  testWidgets('Not now returns without unlocking and creates nothing', (
    tester,
  ) async {
    final gateway = _CreateGateway();
    final opened = await _open(
      tester,
      gateway: gateway,
      capabilities: _noMethod,
    );

    await _type(tester, '2580');
    await tester.tap(find.byKey(const ValueKey('money-unlock-cancel')));
    await tester.pumpAndSettle();

    expect(opened.result?.outcome, MoneyUnlockOutcome.cancelled);
    expect(opened.result?.isSuccess, isFalse);
    expect(gateway.created, isEmpty);
    expect(gateway.verified, isEmpty);
  });

  testWidgets('a refusal to store says nothing changed and never unlocks', (
    tester,
  ) async {
    final gateway = _CreateGateway(
      createRefusal: const AppUnlockRefusal('PIN_LOCKED'),
    );
    final opened = await _open(
      tester,
      gateway: gateway,
      capabilities: _noMethod,
    );

    await _type(tester, '2580');
    await _type(tester, '2580');

    expect(find.textContaining('Too many attempts'), findsOneWidget);
    expect(find.textContaining('Nothing was changed'), findsOneWidget);
    expect(opened.done, isFalse, reason: 'still open, not unlocked');
    expect(gateway.verified, isEmpty);
  });

  testWidgets('a PIN saved but not accepted never claims an unlock', (
    tester,
  ) async {
    final gateway = _CreateGateway(
      verifyRefusal: const AppUnlockRefusal('UNLOCK_UNAVAILABLE'),
    );
    final opened = await _open(
      tester,
      gateway: gateway,
      capabilities: _noMethod,
    );

    await _type(tester, '2580');
    await _type(tester, '2580');

    expect(gateway.created, ['2580']);
    expect(opened.done, isFalse);
    expect(find.textContaining('Your PIN is saved'), findsOneWidget);
    // The account has a PIN now, so the sheet is plain PIN entry.
    expect(find.text('Unlock your money'), findsOneWidget);
    expect(find.text('Create your PIN'), findsNothing);
  });

  testWidgets('the server saying a PIN already exists switches to entry', (
    tester,
  ) async {
    final gateway = _CreateGateway(
      createRefusal: const AppUnlockRefusal('PIN_CURRENT_REQUIRED'),
      refreshCaps: _hasPin,
    );
    await _open(tester, gateway: gateway, capabilities: _noMethod);

    await _type(tester, '2580');
    await _type(tester, '2580');

    expect(gateway.capsCalls, 1, reason: 'the sheet asks the server again');
    expect(find.text('Unlock your money'), findsOneWidget);
    expect(gateway.verified, isEmpty);
  });

  testWidgets('the boxes are labelled for a screen reader without digits', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await _open(tester, gateway: _CreateGateway(), capabilities: _noMethod);

    expect(
      find.bySemanticsLabel(RegExp('Enter your new PIN, 0 of 4 entered')),
      findsOneWidget,
    );
    await tester.enterText(
      find.byKey(const ValueKey('money-unlock-input')),
      '25',
    );
    await tester.pump();
    expect(
      find.bySemanticsLabel(RegExp('Enter your new PIN, 2 of 4 entered')),
      findsOneWidget,
    );
    expect(find.bySemanticsLabel(RegExp('25')), findsNothing);
    handle.dispose();
  });

  testWidgets('the digits are never painted on screen', (tester) async {
    await _open(tester, gateway: _CreateGateway(), capabilities: _noMethod);
    await tester.enterText(
      find.byKey(const ValueKey('money-unlock-input')),
      '25',
    );
    await tester.pump();
    expect(find.text('2'), findsNothing);
    expect(find.text('5'), findsNothing);
  });

  for (final size in [const Size(390, 844), const Size(360, 640)]) {
    testWidgets('it fits ${size.width.toInt()}x${size.height.toInt()} with '
        'reduced motion', (tester) async {
      await _open(
        tester,
        gateway: _CreateGateway(),
        capabilities: _noMethod,
        size: size,
        reducedMotion: true,
      );
      await _type(tester, '0000');
      // The refusal shows with no shake animation to wait for.
      expect(find.byKey(const ValueKey('money-unlock-error')), findsOneWidget);
      expect(tester.takeException(), isNull);
      expect(
        tester.getRect(find.byKey(const ValueKey('money-unlock-submit'))).bottom,
        lessThanOrEqualTo(size.height),
      );
    });
  }

  group('the demo gateway', () {
    setUp(() => DemoState.instance.reset());
    tearDown(() => DemoState.instance.reset());

    test('starts with the published PIN', () async {
      final gateway = DemoAppUnlockGateway();
      expect((await gateway.capabilities()).pinConfigured, isTrue);
      await gateway.verifyPin('1234');
    });

    test('a new member has no PIN, creates one, and only it opens', () async {
      DemoState.instance.unlockPin = null;
      final gateway = DemoAppUnlockGateway();

      expect((await gateway.capabilities()).pinConfigured, isFalse);
      expect(
        gateway.verifyPin('1234'),
        throwsA(
          isA<AppUnlockRefusal>().having(
            (e) => e.code,
            'code',
            'PIN_NOT_CONFIGURED',
          ),
        ),
      );

      await gateway.createPin('2580');
      expect((await gateway.capabilities()).pinConfigured, isTrue);
      await gateway.verifyPin('2580');
      expect(gateway.verifyPin('1234'), throwsA(isA<AppUnlockRefusal>()));
      expect(
        gateway.createPin('7391'),
        throwsA(
          isA<AppUnlockRefusal>().having(
            (e) => e.code,
            'code',
            'PIN_CURRENT_REQUIRED',
          ),
        ),
        reason: 'a PIN is never overwritten without proof of the old one',
      );
    });

    test('Reset demo data brings the published PIN back', () async {
      DemoState.instance.unlockPin = null;
      DemoState.instance.reset();
      expect(DemoState.instance.unlockPin, kDemoUnlockPin);
    });
  });
}
