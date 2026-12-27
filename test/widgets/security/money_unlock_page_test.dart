// The one page that opens money: the phone's own check first, the PIN pad under
// it, and nothing unlocked without a proof.

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:azaman/demo/demo_state.dart';
import 'package:azaman/models/user_model.dart';
import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/providers/money_access_provider.dart';
import 'package:azaman/services/app_unlock_gateway.dart';
import 'package:azaman/services/money_unlock_flow.dart';
import 'package:azaman/services/phone_lock.dart';
import 'package:azaman/services/pin_reset.dart';
import 'package:azaman/services/sso_gateway.dart';

import '../../support/unlock_test_support.dart';

class _Resets implements PinReset {
  _Resets(this.server);
  final FakeUnlockServer server;
  bool ofThisAccount = true;
  final proofs = <PinResetProof>[];

  @override
  Future<PinResetWays> ways() async => PinResetWays.none;
  @override
  Future<String> askByEmail(String email) async => 'Sent to $email';
  @override
  Future<void> confirm(
    PinResetProof proof, {
    required String newPin,
    String authenticatorCode = '',
  }) async {
    proofs.add(proof);
    if (ofThisAccount) server.pin = newPin;
  }
}

class _SlowServer extends FakeUnlockServer {
  final gate = Completer<void>();
  @override
  Future<void> verifyPin(String value) async {
    await gate.future;
    return super.verifyPin(value);
  }
}

class _Google implements SsoGateway {
  @override
  Future<String> acquireGoogleIdToken() async => 'fresh-google';
  @override
  Future<String> acquireAppleIdToken() async => throw UnimplementedError();
}

final _ama = User(
  id: '7',
  username: 'ama',
  email: 'ama@example.com',
  token: 't',
  role: 'USER',
);

void main() {
  late FakePhone phone;
  late FakeUnlockServer server;
  late _Resets resets;
  late MoneyAccessController access;
  late GoRouter router;

  /// What the caller was told, or null while the page is open.
  bool? answer;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    answer = null;
  });

  Future<void> open(
    WidgetTester tester, {
    FakePhone? phoneLock,
    AppUnlockGateway? gateway,
    Future<bool> Function(BuildContext context) ask = askForMoney,
    bool settle = true,
  }) async {
    phone = phoneLock ?? FakePhone(finger: false);
    server = gateway is FakeUnlockServer ? gateway : FakeUnlockServer();
    resets = _Resets(server);
    access = MoneyAccessController();
    router = GoRouter(
      routes: [
        GoRoute(
          path: '/',
          builder: (context, _) => Scaffold(
            body: Center(
              child: TextButton(
                onPressed: () async => answer = await ask(context),
                child: const Text('Home'),
              ),
            ),
          ),
        ),
        GoRoute(path: '/other', builder: (_, _) => const Text('Other page')),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          currentUserProvider.overrideWith((ref) => Stream.value(_ama)),
          moneyAccessProvider.overrideWith((ref) => access),
          phoneLockProvider.overrideWithValue(phone),
          appUnlockGatewayProvider.overrideWithValue(gateway ?? server),
          pinResetProvider.overrideWithValue(resets),
          ssoGatewayProvider.overrideWithValue(_Google()),
        ],
        child: MaterialApp.router(routerConfig: router),
      ),
    );
    await tester.tap(find.text('Home'));
    settle ? await tester.pumpAndSettle() : await tester.pump();
  }

  void expectOpen(WidgetTester tester) {
    expect(unlockPage(), findsNothing);
    expect(answer, isTrue);
    expect(access.canViewMoney, isTrue);
  }

  void expectStillLocked() {
    expect(unlockPage(), findsOneWidget);
    expect(answer, isNull);
    expect(access.canViewMoney, isFalse);
  }

  group('the phone first', () {
    testWidgets('its check comes up at once, with the pad already under it', (
      tester,
    ) async {
      final sheet = Completer<bool>();
      await open(tester, phoneLock: FakePhone()..sheet = sheet, settle: false);
      await tester.pump(const Duration(milliseconds: 400));
      expect(phone.reasons, ['Unlock your money']);
      expect(phone.passcodes, [false], reason: 'a finger or a face');
      expect(unlockPin(), findsOneWidget);
      expectStillLocked();
      sheet.complete(true);
      await tester.pumpAndSettle();
      expectOpen(tester);
      expect(server.tried, isEmpty);
    });

    testWidgets('it is asked first even when the PIN was used last time', (
      tester,
    ) async {
      await open(tester, phoneLock: FakePhone());
      await typeUnlockPin(tester, '2468');
      expectOpen(tester);
      access.lock();
      answer = null;
      phone.answer = true;
      await tester.tap(find.text('Home'));
      await tester.pumpAndSettle();
      expect(phone.asked, 2);
      expectOpen(tester);
    });

    testWidgets('cancelled: the pad is there, and a key brings it back', (
      tester,
    ) async {
      await open(tester, phoneLock: FakePhone());
      expect(phone.asked, 1);
      expectStillLocked();
      expect(find.byKey(const ValueKey('unlock-error')), findsNothing);
      phone.answer = true;
      final again = find.byKey(const ValueKey('unlock-phone'));
      await tester.ensureVisible(again);
      await tester.tap(again);
      await tester.pumpAndSettle();
      expect(phone.asked, 2);
      expectOpen(tester);
    });

    testWidgets('a phone with none is not asked', (tester) async {
      await open(tester);
      expect(phone.asked, 0);
      expect(find.byKey(const ValueKey('unlock-phone')), findsNothing);
      expect(unlockPin(), findsOneWidget);
    });

    testWidgets('turned off in Security: only the PIN', (tester) async {
      await open(tester, phoneLock: FakePhone(on: false, answer: true));
      expect(phone.asked, 0);
      expect(find.byKey(const ValueKey('unlock-phone')), findsNothing);
      expectStillLocked();
    });
  });

  group('the PIN', () {
    testWidgets('it is typed on the page’s own keys', (tester) async {
      await open(tester);
      for (final digit in ['2', '4', '6', '8']) {
        final key = find.byKey(ValueKey('pin-key-$digit'));
        await tester.ensureVisible(key);
        await tester.tap(key);
        await tester.pump();
      }
      await tester.pumpAndSettle();
      expectOpen(tester);
    });

    testWidgets('it is four digits, and four are what is sent', (tester) async {
      await open(tester);
      await typeUnlockPin(tester, '246813');
      expect(server.tried, ['2468']);
    });

    testWidgets('a wrong one says so and how many tries are left', (
      tester,
    ) async {
      await open(tester);
      await typeUnlockPin(tester, '1111');
      expect(find.text('That PIN is not right. 4 tries left.'), findsOneWidget);
      expectStillLocked();
    });

    testWidgets('a locked PIN says so instead of counting down', (
      tester,
    ) async {
      await open(
        tester,
        gateway: FakeUnlockServer(
          refusal: const AppUnlockRefusal('PIN_LOCKED', attemptsLeft: 0),
        ),
      );
      await typeUnlockPin(tester, '1111');
      expect(find.textContaining('The PIN is locked for now'), findsOneWidget);
      expect(find.textContaining('tries left'), findsNothing);
      expectStillLocked();
    });

    testWidgets('a server that cannot check does not blame the PIN', (
      tester,
    ) async {
      await open(
        tester,
        gateway: FakeUnlockServer(
          refusal: const AppUnlockRefusal('APP_UNLOCK_STATE_UNAVAILABLE'),
        ),
      );
      await typeUnlockPin(tester, '2468');
      expect(find.textContaining('may be right'), findsOneWidget);
      expectStillLocked();
    });

    testWidgets('offline: it says so and opens nothing', (tester) async {
      await open(tester, gateway: FakeUnlockServer(reachable: false));
      expect(unlockPin(), findsOneWidget, reason: 'not knowing is not "none"');
      await typeUnlockPin(tester, '2468');
      expect(find.textContaining('could not reach Azaman'), findsOneWidget);
      expectStillLocked();
    });

    testWidgets('never a text, whatever an old server offers', (tester) async {
      await open(tester);
      expect(find.textContaining(RegExp('text message|SMS')), findsNothing);
      expect(find.textContaining('signed in'), findsNothing);
      expect(find.textContaining('Azaman is locked'), findsNothing);
    });

    testWidgets('the digits are never painted or spoken', (tester) async {
      final semantics = tester.ensureSemantics();
      await open(tester);
      await tester.enterText(unlockPin(), '24');
      await tester.pump();
      expect(find.bySemanticsLabel(RegExp('24')), findsNothing);
      expect(
        find.bySemanticsLabel(RegExp('Azaman PIN, 2 of 4 entered')),
        findsOneWidget,
      );
      semantics.dispose();
    });
  });

  group('leaving', () {
    testWidgets('Close goes back to where the person was', (tester) async {
      await open(tester);
      await tester.tap(find.byKey(const ValueKey('unlock-close')));
      await tester.pumpAndSettle();
      expect(unlockPage(), findsNothing);
      expect(find.text('Home'), findsOneWidget);
      expect(answer, isFalse);
      expect(access.state, MoneyAccessState.locked);
    });

    testWidgets('a link that takes the page away does not jam the launcher', (
      tester,
    ) async {
      await open(tester);
      expect(access.isAuthenticating, isTrue);
      router.go('/other');
      await tester.pumpAndSettle();
      expect(unlockPage(), findsNothing);
      expect(access.state, MoneyAccessState.locked, reason: 'can ask again');
    });

    testWidgets('one page at a time', (tester) async {
      await open(tester);
      final context = tester.element(find.text('Home', skipOffstage: false));
      expect(await askForMoney(context), isFalse);
      await tester.pumpAndSettle();
      expect(unlockPage(), findsOneWidget);
    });
  });

  group('a forgotten PIN', () {
    Future<void> newPin(WidgetTester tester, String pin) async {
      for (final key in ['pin-reset-new', 'pin-reset-again']) {
        await tester.enterText(find.byKey(ValueKey(key)), pin);
        await tester.pumpAndSettle();
      }
    }

    Future<void> forget(WidgetTester tester) async {
      await open(
        tester,
        gateway: FakeUnlockServer(
          forgotPin: const PinResetWays(
            email: false,
            google: true,
            apple: false,
          ),
        ),
      );
      final forgot = find.byKey(const ValueKey('unlock-forgot-pin'));
      await tester.ensureVisible(forgot);
      await tester.pumpAndSettle();
      await tester.tap(forgot);
      await tester.pumpAndSettle();
    }

    testWidgets('Google, a new PIN, and money is open, all on one page', (
      tester,
    ) async {
      await forget(tester);
      expect(unlockPage(), findsOneWidget, reason: 'the same page');
      expect(find.byKey(const ValueKey('pin-reset-apple')), findsNothing);
      expect(find.textContaining(RegExp('text|SMS')), findsNothing);
      await tester.tap(find.byKey(const ValueKey('pin-reset-google')));
      await tester.pumpAndSettle();
      await newPin(tester, '4826');
      expect(resets.proofs.single.idToken, 'fresh-google');
      expect(server.tried, ['4826'], reason: 'the server says it is the PIN');
      expectOpen(tester);
    });

    testWidgets('a new PIN of another account opens nothing here', (
      tester,
    ) async {
      await forget(tester);
      resets.ofThisAccount = false;
      await tester.tap(find.byKey(const ValueKey('pin-reset-google')));
      await tester.pumpAndSettle();
      await newPin(tester, '4826');
      expectStillLocked();
      expect(find.textContaining('That PIN is not right'), findsOneWidget);
    });

    testWidgets('back returns to the pad, not to the page before', (
      tester,
    ) async {
      await forget(tester);
      expect(unlockPin(), findsNothing);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(unlockPin(), findsOneWidget);
      expectStillLocked();
    });

    testWidgets('a server that cannot help does not offer it', (tester) async {
      await open(tester);
      expect(find.text('Forgot PIN?'), findsNothing);
    });
  });

  group('an authenticator', () {
    testWidgets('beside a PIN it is one tap away, and back', (tester) async {
      await open(tester, gateway: FakeUnlockServer(code: '123456'));
      final use = find.byKey(const ValueKey('unlock-use-code'));
      await tester.ensureVisible(use);
      await tester.pumpAndSettle();
      await tester.tap(use);
      await tester.pumpAndSettle();
      expect(unlockPin(), findsNothing);
      await tester.enterText(
        find.byKey(const ValueKey('unlock-code')),
        '000000',
      );
      await tester.pumpAndSettle();
      expect(
        find.text('That code is not right. 3 tries left.'),
        findsOneWidget,
      );
      expectStillLocked();
      await tester.enterText(
        find.byKey(const ValueKey('unlock-code')),
        '123456',
      );
      await tester.pumpAndSettle();
      expectOpen(tester);
    });

    testWidgets('without a PIN the page starts on it', (tester) async {
      await open(tester, gateway: FakeUnlockServer(pin: null, code: '123456'));
      expect(find.byKey(const ValueKey('unlock-code')), findsOneWidget);
      expect(find.text('Create your PIN'), findsNothing);
    });

    testWidgets('a PIN the server says is gone stops being asked', (
      tester,
    ) async {
      await open(tester, gateway: FakeUnlockServer(code: '123456'));
      server.pin = null;
      await typeUnlockPin(tester, '2468');
      expect(find.textContaining('No Azaman PIN is set'), findsOneWidget);
      expect(find.byKey(const ValueKey('unlock-code')), findsOneWidget);
      expectStillLocked();
    });
  });

  group('a first PIN', () {
    testWidgets('chosen, typed again, stored by the server, then checked', (
      tester,
    ) async {
      await open(tester, gateway: FakeUnlockServer(pin: null));
      expect(find.text('Create your PIN'), findsOneWidget);
      await typeUnlockPin(tester, '2580');
      expect(find.text('Type it again'), findsOneWidget);
      expect(server.created, isEmpty);
      await typeUnlockPin(tester, '2580');
      expect(server.created, ['2580']);
      expect(server.tried, ['2580']);
      expectOpen(tester);
      final kept = await SharedPreferences.getInstance();
      for (final value in kept.getKeys().map(kept.get)) {
        expect('$value', isNot(contains('2580')));
      }
    });

    testWidgets('easy ones are refused in plain words', (tester) async {
      await open(tester, gateway: FakeUnlockServer(pin: null));
      for (final weak in ['0000', '1234', '4321', '1212']) {
        await typeUnlockPin(tester, weak);
        expect(find.byKey(const ValueKey('unlock-error')), findsOneWidget);
        expect(find.text('Create your PIN'), findsOneWidget, reason: weak);
      }
      expect(server.created, isEmpty);
    });

    testWidgets('two that differ start again and send nothing', (tester) async {
      await open(tester, gateway: FakeUnlockServer(pin: null));
      await typeUnlockPin(tester, '2580');
      await typeUnlockPin(tester, '2581');
      expect(find.textContaining('were not the same'), findsOneWidget);
      expect(find.text('Create your PIN'), findsOneWidget);
      expect(server.created, isEmpty);
    });

    testWidgets(
      'a phone with a lock must agree, or a stranger could make one',
      (tester) async {
        await open(
          tester,
          phoneLock: FakePhone(),
          gateway: FakeUnlockServer(pin: null),
        );
        await typeUnlockPin(tester, '2580');
        await typeUnlockPin(tester, '2580');
        expect(phone.reasons.last, 'Create your Azaman PIN');
        expect(phone.passcodes.last, isTrue, reason: 'its passcode will do');
        expect(server.created, isEmpty);
        expectStillLocked();
      },
    );

    testWidgets('a refusal says it was not saved and unlocks nothing', (
      tester,
    ) async {
      await open(
        tester,
        gateway: FakeUnlockServer(
          pin: null,
          createRefusal: const AppUnlockRefusal('PIN_LOCKED'),
        ),
      );
      await typeUnlockPin(tester, '2580');
      await typeUnlockPin(tester, '2580');
      expect(find.textContaining('was not saved'), findsOneWidget);
      expect(server.tried, isEmpty);
      expectStillLocked();
    });

    testWidgets('saved but not checked is not an unlock', (tester) async {
      await open(
        tester,
        gateway: FakeUnlockServer(
          pin: null,
          refusal: const AppUnlockRefusal('UNLOCK_UNAVAILABLE'),
        ),
      );
      await typeUnlockPin(tester, '2580');
      await typeUnlockPin(tester, '2580');
      expect(server.created, ['2580']);
      expect(find.textContaining('Your PIN is saved'), findsOneWidget);
      expectStillLocked();
    });

    testWidgets('one made elsewhere meanwhile is asked for', (tester) async {
      await open(
        tester,
        gateway: FakeUnlockServer(
          pin: null,
          createRefusal: const AppUnlockRefusal('PIN_CURRENT_REQUIRED'),
        ),
      );
      server.pin = '2468';
      await typeUnlockPin(tester, '2580');
      await typeUnlockPin(tester, '2580');
      expect(find.textContaining('already has a PIN'), findsOneWidget);
      expect(server.tried, isEmpty);
      await typeUnlockPin(tester, '2468');
      expectOpen(tester);
    });
  });

  group('asking at a payment', () {
    Future<bool> pay(BuildContext context) =>
        askBeforePaying(context, reason: 'Send this');

    testWidgets('locked: the page, and then the payment', (tester) async {
      await open(tester, ask: pay);
      expectStillLocked();
      await typeUnlockPin(tester, '2468');
      expectOpen(tester);
    });

    testWidgets('unlocked: nothing is asked', (tester) async {
      await open(tester, phoneLock: FakePhone(answer: true), ask: pay);
      expectOpen(tester);
      answer = null;
      await tester.tap(find.text('Home'));
      await tester.pumpAndSettle();
      expect(answer, isTrue);
      expect(phone.asked, 1);
    });

    testWidgets('unlocked, for who chose to be asked every time: again', (
      tester,
    ) async {
      await open(
        tester,
        phoneLock: FakePhone(answer: true, every: true),
        ask: pay,
      );
      phone.answer = false;
      answer = null;
      await tester.tap(find.text('Home'));
      await tester.pumpAndSettle();
      expect(phone.reasons.last, 'Send this');
      expect(unlockPage(), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('unlock-close')));
      await tester.pumpAndSettle();
      expect(answer, isFalse);
      expect(access.canViewMoney, isTrue, reason: 'only the payment stopped');
    });
  });

  group('whose finger it is', () {
    testWidgets('a friend\'s finger opens nothing: the pad is all there is', (
      tester,
    ) async {
      await open(tester, phoneLock: FakePhone(on: false, answer: true));
      expect(phone.asked, 0);
      expectStillLocked();
    });

    testWidgets('after the first right PIN it is offered once', (tester) async {
      await open(
        tester,
        phoneLock: FakePhone(on: false, answer: true, asks: true),
      );
      await typeUnlockPin(tester, '2468');
      expectStillLocked();
      await tester.tap(find.byKey(const ValueKey('unlock-finger-yes')));
      await tester.pumpAndSettle();
      expect(phone.on, isTrue);
      expectOpen(tester);
    });

    testWidgets('no keeps the PIN, and money still opens', (tester) async {
      await open(
        tester,
        phoneLock: FakePhone(on: false, answer: true, asks: true),
      );
      await typeUnlockPin(tester, '2468');
      await tester.tap(find.byKey(const ValueKey('unlock-finger-no')));
      await tester.pumpAndSettle();
      expect(phone.on, isFalse);
      expect(phone.asks, isFalse);
      expect(phone.asked, 0);
      expectOpen(tester);
    });

    testWidgets('changed fingers lead to the PIN, and it says why', (
      tester,
    ) async {
      await open(
        tester,
        phoneLock: FakePhone(answer: true, fingersChanged: true),
      );
      expect(phone.asked, 0);
      expect(find.textContaining('have changed'), findsOneWidget);
      expectStillLocked();
    });
  });

  group('leaving the app', () {
    void go(WidgetTester tester, List<AppLifecycleState> states) =>
        states.forEach(tester.binding.handleAppLifecycleStateChanged);
    const out = [
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
      AppLifecycleState.paused,
    ];
    const back = [
      AppLifecycleState.hidden,
      AppLifecycleState.inactive,
      AppLifecycleState.resumed,
    ];

    testWidgets('a PIN answered after they left opens nothing', (tester) async {
      final slow = _SlowServer();
      await open(tester, gateway: slow);
      await tester.enterText(unlockPin(), '2468');
      await tester.pump();
      go(tester, out);
      slow.gate.complete();
      go(tester, back);
      await tester.pumpAndSettle();
      expectStillLocked();
      await typeUnlockPin(tester, '2468');
      expectOpen(tester);
    });

    testWidgets('leaving at the finger question asks for the PIN again', (
      tester,
    ) async {
      await open(
        tester,
        phoneLock: FakePhone(on: false, answer: true, asks: true),
      );
      await typeUnlockPin(tester, '2468');
      go(tester, out);
      go(tester, back);
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('unlock-finger-yes')), findsNothing);
      expectStillLocked();
    });
  });

  testWidgets('nothing overflows at 200% text on a small phone', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 568);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await open(tester, phoneLock: FakePhone(on: false, asks: true));
    expect(tester.takeException(), isNull);
    expectStillLocked();
    await typeUnlockPin(tester, '2468');
    expect(find.byKey(const ValueKey('unlock-finger-yes')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the demo says it is a demo', (tester) async {
    await open(tester, gateway: DemoAppUnlockGateway());
    expect(find.text('Demo: the PIN is 1234.'), findsOneWidget);
  });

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
      Matcher refuses(String code) =>
          throwsA(isA<AppUnlockRefusal>().having((e) => e.code, 'code', code));

      expect((await gateway.capabilities()).pinConfigured, isFalse);
      expect(gateway.verifyPin('1234'), refuses('PIN_NOT_CONFIGURED'));
      await gateway.createPin('2580');
      expect((await gateway.capabilities()).pinConfigured, isTrue);
      await gateway.verifyPin('2580');
      expect(gateway.verifyPin('1234'), refuses('PIN_INVALID'));
      expect(
        gateway.createPin('7391'),
        refuses('PIN_CURRENT_REQUIRED'),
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
