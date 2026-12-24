// The lock in front of the app: it covers everything, loses nothing, and
// never shuts a person out.

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:azaman/models/user_model.dart';
import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/services/app_lock.dart';
import 'package:azaman/services/app_unlock_gateway.dart';
import 'package:azaman/services/money_unlock_flow.dart';
import 'package:azaman/services/pin_reset.dart';
import 'package:azaman/services/sso_gateway.dart';
import 'package:azaman/services/webrtc_service.dart';
import 'package:azaman/widgets/security/app_lock_gate.dart';
import 'package:azaman/widgets/security/app_lock_page.dart';

class _Auth extends AuthProvider {
  _Auth(this._who, this._how);
  User? _who;
  AuthStatus _how;
  int signOuts = 0;

  @override
  User? get user => _who;
  @override
  AuthStatus get status => _how;

  void become(User? who, AuthStatus how) {
    _who = who;
    _how = how;
    notifyListeners();
  }

  @override
  Future<void> logout() async {
    signOuts++;
    become(null, AuthStatus.unauthenticated);
  }
}

class _Phone extends PhoneLock {
  _Phone({this.isReady = true, this.isAllowed = true, this.answer = false});
  final bool isReady;
  final bool isAllowed;
  bool answer;
  int asked = 0;

  @override
  Future<bool> get ready async => isReady;
  @override
  Future<bool> get allowed async => isAllowed;
  @override
  Future<bool> ask(String reason) async {
    asked++;
    return answer;
  }
}

class _Server implements AppUnlockGateway {
  _Server({this.pin = '2468', this.reachable = true, this.forgotPin});
  String? pin;
  final PinResetWays? forgotPin;
  bool reachable;

  @override
  Future<AppUnlockCapabilities> capabilities() async {
    if (!reachable) throw const AppUnlockRefusal('CAPABILITIES_UNAVAILABLE');
    return AppUnlockCapabilities(
      pinConfigured: pin != null,
      authenticatorConfigured: false,
      phoneVerified: false,
      forgotPin: forgotPin,
    );
  }

  @override
  Future<void> verifyPin(String value) async {
    if (!reachable) throw Exception('offline');
    if (value != pin)
      throw const AppUnlockRefusal('PIN_INVALID', attemptsLeft: 4);
  }

  @override
  Future<void> verifyTotp(String token) async => throw UnimplementedError();
}

/// Stores the new PIN as the server would, or for another account.
class _Resets implements PinReset {
  _Resets(this.server);
  final _Server server;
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

class _Google implements SsoGateway {
  @override
  Future<String> acquireGoogleIdToken() async => 'fresh-google';
  @override
  Future<String> acquireAppleIdToken() async => throw UnimplementedError();
}

final _kofi = User(
  id: '7',
  username: 'kofi',
  email: 'kofi@example.com',
  token: 't',
  role: 'USER',
);

void main() {
  late _Auth auth;
  late _Phone phone;
  late _Server server;
  late _Resets resets;
  late WebRTCService calls;
  late ProviderContainer container;
  late GoRouter router;

  Future<void> open(
    WidgetTester tester, {
    bool on = true,
    _Phone? phoneLock,
    _Server? gateway,
  }) async {
    SharedPreferences.setMockInitialValues({appLockKey('7'): on});
    auth = _Auth(_kofi, AuthStatus.authenticated);
    phone = phoneLock ?? _Phone();
    server = gateway ?? _Server();
    resets = _Resets(server);
    calls = WebRTCService();
    container = ProviderContainer(
      overrides: [
        authProvider.overrideWith((ref) => auth),
        currentUserProvider.overrideWith((ref) => Stream.value(_kofi)),
        phoneLockProvider.overrideWithValue(phone),
        appUnlockGatewayProvider.overrideWithValue(server),
        pinResetProvider.overrideWithValue(resets),
        ssoGatewayProvider.overrideWithValue(_Google()),
        webrtcServiceProvider.overrideWithValue(calls),
      ],
    );
    addTearDown(container.dispose);
    router = GoRouter(
      routes: [
        GoRoute(
          path: '/',
          builder: (_, _) => Scaffold(
            appBar: AppBar(title: const Text('Chat with Ama')),
            body: const TextField(key: ValueKey('message')),
          ),
        ),
        GoRoute(path: '/second', builder: (_, _) => const Text('Second page')),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        // On a router, as the app is: who hears the back button first depends
        // on it.
        child: MaterialApp.router(
          routerConfig: router,
          builder: (context, child) => AppLockGate(child: child!),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Finder lockPage() => find.byType(AppLockPage);

  Future<void> leaveFor(WidgetTester tester, Duration away) async {
    // The lock reads the real clock, so the choice is "at once" where the
    // length of the absence does not matter.
    for (final s in const [
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
      AppLifecycleState.paused,
      AppLifecycleState.hidden,
      AppLifecycleState.inactive,
      AppLifecycleState.resumed,
    ]) {
      tester.binding.handleAppLifecycleStateChanged(s);
    }
    await tester.pumpAndSettle();
  }

  testWidgets('it covers the app until the phone says yes', (tester) async {
    await open(tester);
    expect(lockPage(), findsOneWidget);
    expect(phone.asked, 1, reason: 'the sheet opens by itself once');
    expect(
      find.text('Chat with Ama').hitTestable(),
      findsNothing,
      reason: 'nothing behind the lock can be touched',
    );
    phone.answer = true;
    await tester.tap(find.byKey(const ValueKey('app-lock-phone')));
    await tester.pumpAndSettle(const Duration(milliseconds: 500));
    expect(lockPage(), findsNothing);
    expect(find.text('Chat with Ama').hitTestable(), findsOneWidget);
  });

  testWidgets('a screen reader cannot read what is behind it', (tester) async {
    await open(tester);
    expect(find.semantics.byLabel('Chat with Ama'), findsNothing);
    expect(find.semantics.byLabel(RegExp('Azaman is locked')), findsWidgets);
  });

  testWidgets('what was being typed is there after the unlock', (tester) async {
    await open(tester, on: false, phoneLock: _Phone(isAllowed: false));
    expect(lockPage(), findsNothing);
    await tester.enterText(find.byKey(const ValueKey('message')), 'I am on my');
    final lock = container.read(appLockProvider);
    await lock.setOn(true);
    await lock.setWait(Duration.zero);
    await leaveFor(tester, Duration.zero);
    expect(lockPage(), findsOneWidget);

    await tester.enterText(find.byKey(const ValueKey('app-lock-pin')), '2468');
    await tester.pumpAndSettle();
    expect(lockPage(), findsNothing);
    expect(find.text('I am on my'), findsOneWidget);
    final field = tester.widget<EditableText>(find.byType(EditableText));
    expect(field.focusNode.hasFocus, isTrue, reason: 'typing goes on');
  });

  testWidgets('a wrong PIN says so and how many tries are left', (
    tester,
  ) async {
    await open(tester, phoneLock: _Phone(isAllowed: false));
    expect(phone.asked, 0, reason: 'the person chose the PIN');
    expect(find.byKey(const ValueKey('app-lock-phone')), findsNothing);
    await tester.enterText(find.byKey(const ValueKey('app-lock-pin')), '1111');
    await tester.pumpAndSettle();
    expect(find.text('That PIN is not right. 4 tries left.'), findsOneWidget);
    expect(lockPage(), findsOneWidget);
  });

  Future<void> newPin(WidgetTester tester, String pin) async {
    await tester.enterText(find.byKey(const ValueKey('pin-reset-new')), pin);
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey('pin-reset-again')), pin);
    await tester.pumpAndSettle();
  }

  testWidgets('the PIN is typed on the page’s own keys', (tester) async {
    await open(tester, phoneLock: _Phone(isAllowed: false));
    for (final digit in ['2', '4', '6', '8']) {
      await tester.tap(find.byKey(ValueKey('pin-key-$digit')));
      await tester.pump();
    }
    await tester.pumpAndSettle();
    expect(lockPage(), findsNothing);
  });

  testWidgets('a forgotten PIN: Google, a new PIN, and the app is open', (
    tester,
  ) async {
    await open(
      tester,
      phoneLock: _Phone(isAllowed: false),
      gateway: _Server(
        forgotPin: const PinResetWays(email: false, google: true, apple: false),
      ),
    );
    final forgot = find.byKey(const ValueKey('app-lock-forgot-pin'));
    await tester.ensureVisible(forgot);
    await tester.pumpAndSettle();
    await tester.tap(forgot);
    await tester.pumpAndSettle();
    expect(lockPage(), findsOneWidget, reason: 'the same page');
    expect(find.byKey(const ValueKey('pin-reset-apple')), findsNothing);
    expect(find.text('Azaman cannot send emails yet.'), findsOneWidget);
    expect(find.textContaining(RegExp('text|SMS')), findsNothing);
    await tester.tap(find.byKey(const ValueKey('pin-reset-google')));
    await tester.pumpAndSettle();
    await newPin(tester, '4826');
    expect(resets.proofs.single.idToken, 'fresh-google');
    expect(server.pin, '4826');
    expect(lockPage(), findsNothing);
  });

  testWidgets('a server that cannot help does not offer it', (tester) async {
    await open(tester, phoneLock: _Phone(isAllowed: false));
    expect(find.text('Forgot PIN?'), findsNothing);
  });

  testWidgets('a PIN link that opens a locked app is used on the lock', (
    tester,
  ) async {
    await open(tester, phoneLock: _Phone(isAllowed: false));
    pinResetSecret.value = 'the-link';
    await tester.pumpAndSettle();
    expect(find.text('Choose a new PIN'), findsOneWidget);
    expect(pinResetSecret.value, isNull);
    await newPin(tester, '4826');
    expect(resets.proofs.single.token, 'the-link');
    expect(lockPage(), findsNothing);
  });

  testWidgets('a PIN link of another account does not open this one', (
    tester,
  ) async {
    await open(tester, phoneLock: _Phone(isAllowed: false));
    resets.ofThisAccount = false;
    pinResetSecret.value = 'their-link';
    await tester.pumpAndSettle();
    await newPin(tester, '4826');
    expect(lockPage(), findsOneWidget);
    expect(
      find.textContaining('Enter the PIN of this account'),
      findsOneWidget,
    );
  });

  testWidgets('offline, the phone’s own lock is offered in place of the PIN', (
    tester,
  ) async {
    await open(
      tester,
      phoneLock: _Phone(isAllowed: false),
      gateway: _Server(reachable: false),
    );
    expect(find.byKey(const ValueKey('app-lock-pin')), findsNothing);
    phone.answer = true;
    await tester.tap(find.byKey(const ValueKey('app-lock-phone')));
    await tester.pumpAndSettle(const Duration(milliseconds: 500));
    expect(lockPage(), findsNothing);
  });

  testWidgets('signing out is always possible and asks first', (tester) async {
    await open(
      tester,
      phoneLock: _Phone(isReady: false),
      gateway: _Server(reachable: false),
    );
    await tester.tap(find.text('Sign out'));
    await tester.pumpAndSettle();
    expect(auth.signOuts, 0);
    await tester.tap(find.byKey(const ValueKey('app-lock-sign-out')));
    await tester.pumpAndSettle();
    expect(auth.signOuts, 1);
    expect(lockPage(), findsNothing);
  });

  testWidgets('back leaves the app and moves nothing behind the lock', (
    tester,
  ) async {
    await open(tester, on: false);
    final left = <String>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        left.add(call.method);
        return null;
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );
    unawaited(router.push('/second'));
    await tester.pumpAndSettle();
    final lock = container.read(appLockProvider);
    await lock.setOn(true);
    await lock.setWait(Duration.zero);
    await leaveFor(tester, Duration.zero);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(left, contains('SystemNavigator.pop'));
    expect(find.text('Second page'), findsOneWidget);
  });

  test('a call that rings or runs stays in front; an ended one does not', () {
    for (final s in const [
      CallState.ringing,
      CallState.incoming,
      CallState.connecting,
      CallState.connected,
      CallState.reconnecting,
    ]) {
      expect(callStaysInFront(s), isTrue, reason: '$s');
    }
    for (final s in const [
      null,
      CallState.idle,
      CallState.ended,
      CallState.rejected,
      CallState.missed,
      CallState.failed,
    ]) {
      expect(callStaysInFront(s), isFalse, reason: '$s');
    }
  });

  testWidgets('nothing overflows at 200% text on a small phone', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 568);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await open(tester, phoneLock: _Phone(isAllowed: false));
    expect(tester.takeException(), isNull);
    expect(lockPage(), findsOneWidget);
  });
}
