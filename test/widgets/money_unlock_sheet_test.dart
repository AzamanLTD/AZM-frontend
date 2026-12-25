// THE SHEET MAY ONLY SAY WHAT THE SERVER SAID.
//
// The unlock challenge is the last line of defence in front of a member's
// money, so the sheet's contract is pinned here:
//
//   • only backend-configured challenges are offered — no invented methods;
//   • a refusal is shown with its reason and remaining attempts, and the sheet
//     stays open;
//   • "unlocked" is returned ONLY on an accepted proof;
//   • an account with nothing configured gets the truth, not a dead input;
//   • a texted code is never one of the ways.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:azaman/services/app_unlock_gateway.dart';
import 'package:azaman/services/money_unlock.dart';
import 'package:azaman/services/money_unlock_flow.dart';
import 'package:azaman/widgets/home/money_unlock_sheet.dart';

class _FakeGateway implements AppUnlockGateway {
  _FakeGateway({this.acceptedPin, this.refusal, this.refreshCaps});

  final String? acceptedPin;
  final AppUnlockRefusal? refusal;

  /// What a re-read after a refusal reports. Absent means "nothing configured".
  final AppUnlockCapabilities? refreshCaps;

  String? seenPin;
  int capsCalls = 0;

  @override
  Future<AppUnlockCapabilities> capabilities() async {
    capsCalls++;
    return refreshCaps ?? AppUnlockCapabilities.none;
  }

  @override
  Future<void> verifyPin(String pin) async {
    seenPin = pin;
    if (refusal != null) throw refusal!;
    if (pin == acceptedPin) return;
    throw const AppUnlockRefusal('PIN_INVALID', attemptsLeft: 2);
  }

  @override
  Future<void> verifyTotp(String token) async =>
      throw const AppUnlockRefusal('TOTP_INVALID', attemptsLeft: 1);
}

AppUnlockCapabilities _pinAndCodes() => const AppUnlockCapabilities(
  pinConfigured: true,
  authenticatorConfigured: true,
  phoneVerified: true,
);

Future<MoneyUnlockResult?> _openSheet(
  WidgetTester tester, {
  required AppUnlockGateway gateway,
  required AppUnlockCapabilities capabilities,
}) async {
  MoneyUnlockResult? result;
  await tester.binding.setSurfaceSize(const Size(400, 900));
  await tester.pumpWidget(
    ProviderScope(
      child: MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => Center(
              child: ElevatedButton(
                onPressed: () async {
                  result = await showMoneyUnlockSheet(
                    context,
                    gateway: gateway,
                    capabilities: capabilities,
                    userId: 'user_1',
                  );
                },
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
  return result;
}

void main() {
  // The sheet records the chosen method in shared_preferences after a
  // successful proof; without the mock that write would throw on the platform
  // channel. (The sheet also tolerates that failure — see below — but the test
  // environment should behave like a device.)
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('an accepted PIN unlocks and closes the sheet', (tester) async {
    final gateway = _FakeGateway(acceptedPin: '1234');
    await _openSheet(
      tester,
      gateway: gateway,
      capabilities: const AppUnlockCapabilities(
        pinConfigured: true,
        authenticatorConfigured: false,
        phoneVerified: false,
      ),
    );

    expect(find.byKey(const ValueKey('money-unlock-sheet')), findsOneWidget);
    await tester.enterText(
      find.byKey(const ValueKey('money-unlock-input')),
      '1234',
    );
    // The fourth digit sends the PIN by itself; no Unlock tap is needed.
    await tester.pump();
    await tester.pumpAndSettle();

    expect(gateway.seenPin, '1234');
    expect(
      find.byKey(const ValueKey('money-unlock-sheet')),
      findsNothing,
      reason: 'an accepted proof closes the challenge',
    );
  });

  testWidgets('a wrong PIN stays open and states the attempts left', (
    tester,
  ) async {
    final gateway = _FakeGateway(
      refusal: const AppUnlockRefusal('PIN_INVALID', attemptsLeft: 3),
    );
    await _openSheet(
      tester,
      gateway: gateway,
      capabilities: const AppUnlockCapabilities(
        pinConfigured: true,
        authenticatorConfigured: false,
        phoneVerified: false,
      ),
    );

    await tester.enterText(
      find.byKey(const ValueKey('money-unlock-input')),
      '0000',
    );
    // The fourth digit sends the PIN by itself; no Unlock tap is needed.
    await tester.pump();
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('money-unlock-sheet')), findsOneWidget);
    expect(
      find.text('That PIN is not right. 3 tries left.'),
      findsOneWidget,
      reason: 'the server’s own attemptsLeft is what the member sees',
    );
  });

  testWidgets('a locked PIN says so instead of counting down', (tester) async {
    final gateway = _FakeGateway(
      refusal: const AppUnlockRefusal('PIN_LOCKED', attemptsLeft: 0),
    );
    await _openSheet(
      tester,
      gateway: gateway,
      capabilities: const AppUnlockCapabilities(
        pinConfigured: true,
        authenticatorConfigured: false,
        phoneVerified: false,
      ),
    );

    await tester.enterText(
      find.byKey(const ValueKey('money-unlock-input')),
      '0000',
    );
    // The fourth digit sends the PIN by itself; no Unlock tap is needed.
    await tester.pump();
    await tester.pumpAndSettle();

    expect(
      find.text('Too many wrong PINs. PIN unlock is locked for now.'),
      findsOneWidget,
    );
  });

  testWidgets('only configured methods are offered', (tester) async {
    await _openSheet(
      tester,
      gateway: _FakeGateway(acceptedPin: '1234'),
      capabilities: const AppUnlockCapabilities(
        pinConfigured: true,
        authenticatorConfigured: false,
        phoneVerified: false,
      ),
    );

    // One challenge means no choice chips: the input is the whole sheet.
    expect(find.text('Authenticator code'), findsNothing);
    expect(find.text('Text message code'), findsNothing);
    expect(find.byKey(const ValueKey('money-unlock-input')), findsOneWidget);
    expect(find.text('4 digits'), findsOneWidget);
  });

  testWidgets('a method choice appears only when there is a choice', (
    tester,
  ) async {
    await _openSheet(
      tester,
      gateway: _FakeGateway(acceptedPin: '1234'),
      capabilities: _pinAndCodes(),
    );

    expect(find.text('Azaman PIN'), findsOneWidget);
    expect(find.text('Authenticator code'), findsOneWidget);
  });

  testWidgets('a server that cannot check does not blame the code', (
    tester,
  ) async {
    await _openSheet(
      tester,
      gateway: _FakeGateway(
        refusal: const AppUnlockRefusal('APP_UNLOCK_STATE_UNAVAILABLE'),
      ),
      capabilities: _pinAndCodes(),
    );
    await tester.enterText(
      find.byKey(const ValueKey('money-unlock-input')),
      '1234',
    );
    await tester.pumpAndSettle();
    expect(
      find.textContaining('could not check that just now'),
      findsOneWidget,
    );
    expect(find.byKey(const ValueKey('money-unlock-sheet')), findsOneWidget);
  });

  testWidgets('no texted code is offered, even to a proved phone number', (
    tester,
  ) async {
    // An older server may still say it can text: the app does not ask for it.
    await _openSheet(
      tester,
      gateway: _FakeGateway(acceptedPin: '1234'),
      capabilities: AppUnlockCapabilities.fromJson(const {
        'pinConfigured': true,
        'authenticatorConfigured': true,
        'phoneVerified': true,
        'smsUnlockAvailable': true,
      }),
    );

    expect(find.textContaining(RegExp('text message|SMS')), findsNothing);
    expect(find.text('Send code'), findsNothing);
  });

  testWidgets('an account with nothing configured gets the truth', (
    tester,
  ) async {
    await _openSheet(
      tester,
      gateway: _FakeGateway(),
      capabilities: AppUnlockCapabilities.none,
    );

    expect(
      find.byKey(const ValueKey('money-unlock-empty-state')),
      findsOneWidget,
    );
    expect(find.byKey(const ValueKey('money-unlock-input')), findsNothing);
    expect(find.byKey(const ValueKey('money-unlock-submit')), findsNothing);
  });

  testWidgets('a PIN the server says is gone stops being offered', (
    tester,
  ) async {
    // The account kept a PIN when the sheet opened and lost it since. The
    // sheet must believe the server, ask again, and point at setup — never
    // keep a challenge on screen that cannot succeed.
    final gateway = _FakeGateway(
      refusal: const AppUnlockRefusal('PIN_NOT_CONFIGURED'),
      refreshCaps: const AppUnlockCapabilities(
        pinConfigured: false,
        authenticatorConfigured: true,
        phoneVerified: false,
      ),
    );
    MoneyUnlockResult? result;
    await tester.binding.setSurfaceSize(const Size(400, 900));
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => Center(
                child: ElevatedButton(
                  onPressed: () async {
                    result = await showMoneyUnlockSheet(
                      context,
                      gateway: gateway,
                      capabilities: _pinAndCodes(),
                      userId: 'user_1',
                    );
                  },
                  child: const Text('open'),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('money-unlock-input')),
      '1234',
    );
    // The fourth digit sends the PIN by itself; no Unlock tap is needed.
    await tester.pump();
    await tester.pumpAndSettle();

    expect(
      gateway.capsCalls,
      1,
      reason: 'our view was contradicted, so it is re-read from the server',
    );
    expect(
      find.textContaining('No Azaman PIN is set'),
      findsOneWidget,
      reason: 'the member is told what is actually true and where to fix it',
    );
    expect(
      find.text('Azaman PIN'),
      findsNothing,
      reason: 'the PIN challenge is no longer offered',
    );
    expect(
      find.byKey(const ValueKey('money-unlock-submit')),
      findsOneWidget,
      reason: 'the remaining method is still usable',
    );
    expect(result, isNull, reason: 'nothing was unlocked');
  });

  testWidgets('a missing PIN is named, and the sheet stays open', (
    tester,
  ) async {
    final gateway = _FakeGateway(
      refusal: const AppUnlockRefusal('PIN_REQUIRED'),
    );
    await _openSheet(tester, gateway: gateway, capabilities: _pinAndCodes());
    await tester.enterText(
      find.byKey(const ValueKey('money-unlock-input')),
      '1234',
    );
    // The fourth digit sends the PIN by itself; no Unlock tap is needed.
    await tester.pump();
    await tester.pumpAndSettle();

    expect(find.text('Enter your 4-digit PIN.'), findsOneWidget);
    expect(
      gateway.capsCalls,
      0,
      reason: 'a missing field is not evidence that the account changed',
    );
    expect(find.byKey(const ValueKey('money-unlock-sheet')), findsOneWidget);
  });

  testWidgets('the PIN field is four digits, and four are what is sent', (
    tester,
  ) async {
    // The backend refuses anything that is not exactly four digits, so the
    // field cannot collect six and the copy says so.
    final gateway = _FakeGateway(acceptedPin: '1234');
    await tester.binding.setSurfaceSize(const Size(400, 900));
    MoneyUnlockResult? result;
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => Center(
                child: ElevatedButton(
                  onPressed: () async {
                    result = await showMoneyUnlockSheet(
                      context,
                      gateway: gateway,
                      capabilities: _pinAndCodes(),
                      userId: 'user_1',
                    );
                  },
                  child: const Text('open'),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    expect(find.text('4 digits'), findsOneWidget, reason: 'the hint is exact');
    await tester.enterText(
      find.byKey(const ValueKey('money-unlock-input')),
      '123456',
    );
    final field = tester.widget<TextField>(
      find.byKey(const ValueKey('money-unlock-input')),
    );
    expect(field.controller!.text, '1234', reason: 'six digits never fit');

    // Filling the fourth box sends it; the sheet closes on the server's yes.
    await tester.pumpAndSettle();
    expect(gateway.seenPin, '1234');
    expect(result?.outcome, MoneyUnlockOutcome.unlocked);
  });

  testWidgets('the demo build labels its demo PIN', (tester) async {
    await _openSheet(
      tester,
      gateway: DemoAppUnlockGateway(),
      capabilities: const AppUnlockCapabilities(
        pinConfigured: true,
        authenticatorConfigured: false,
        phoneVerified: false,
      ),
    );

    expect(find.text('Demo build: the demo PIN is 1234.'), findsOneWidget);
  });
}
