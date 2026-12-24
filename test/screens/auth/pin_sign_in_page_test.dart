// Signing in with the PIN, on the real sign-in page behind the real router: a
// phone the account knows, a phone it does not, and the link from the email.
import 'dart:convert';

import 'package:azaman/models/user_model.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/router/app_router.dart' show createAppRouter;
import 'package:azaman/router/auth_guard.dart';
import 'package:azaman/router/route_registry.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/services/known_phone.dart';
import 'package:azaman/services/pin_reset.dart';
import 'package:azaman/services/pin_sign_in.dart';
import 'package:azaman/services/sso_gateway.dart';
import 'package:azaman/services/sso_service.dart';
import 'package:azaman/widgets/az_avatar.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _known = KnownPhone(
  userId: 'u1',
  secret: 'secret-1',
  name: 'Efua Mensah',
  username: 'efua',
  email: 'efua@example.com',
);

ApiException _refusal(int status, String code, String message, {int? left}) =>
    ApiException(
      message: message,
      statusCode: status,
      code: code,
      body: {'code': code, 'attemptsLeft': ?left},
    );

/// The server's side of PIN sign-in. A null answer lets the person in.
class _Server implements PinSignIn {
  _Server(this.phones);
  final KnownPhones phones;
  NewPhoneRequest? request;
  final answers = <Object?>[];
  final calls = <String>[];

  void _next(String call) {
    calls.add(call);
    final answer = answers.isEmpty ? null : answers.removeAt(0);
    if (answer != null) throw answer;
    if (!call.startsWith('ask')) AuthGuard.isAuthenticated = true;
  }

  @override
  Future<void> onKnownPhone(KnownPhone phone, String pin) async =>
      _next('known ${phone.userId} $pin');

  @override
  Future<void> forget(KnownPhone phone) async {
    calls.add('forget');
    await phones.forget();
  }

  @override
  Future<NewPhoneRequest> askForNewPhone(String email, String pin) async {
    _next('ask $email $pin');
    return request = NewPhoneRequest(
      id: 'r1',
      until: DateTime.now().add(const Duration(minutes: 10)),
      said: 'If that email and PIN are right, we have sent you an email.',
    );
  }

  @override
  Future<NewPhoneRequest?> waiting() async => request;

  @override
  Future<void> stopWaiting() async => request = null;

  @override
  Future<void> confirmNewPhone(
    NewPhoneRequest request,
    String code, {
    String authenticatorCode = '',
  }) async => _next('confirm ${request.id} $code $authenticatorCode'.trim());
}

class _Reset implements PinReset {
  bool email = true;
  final confirmed = <(SsoProvider?, String?, String)>[];

  @override
  Future<PinResetWays> ways() async =>
      PinResetWays(email: email, google: true, apple: true);

  @override
  Future<String> askByEmail(String email) async => 'We have sent it a message.';

  @override
  Future<void> confirm(
    PinResetProof proof, {
    required String newPin,
    String authenticatorCode = '',
  }) async => confirmed.add((proof.provider, proof.idToken, newPin));
}

String _idToken(String email) =>
    'h.${base64Url.encode(utf8.encode('{"email":"$email"}')).replaceAll('=', '')}.s';

class _Google implements SsoGateway {
  String email = 'efua@example.com';

  @override
  Future<String> acquireGoogleIdToken() async => _idToken(email);

  @override
  Future<String> acquireAppleIdToken() async => _idToken(email);
}

class _Sso extends SsoService {
  _Sso(_Google google) : super(gateway: google);
  final signedInWith = <String>[];

  @override
  Future<SsoResult> signInWithToken(
    WidgetRef ref,
    SsoProvider provider,
    String idToken, {
    String? referredByCode,
  }) async {
    signedInWith.add(idToken);
    AuthGuard.isAuthenticated = true;
    return SsoResult(
      user: User(
        id: 'u1',
        username: 'efua',
        email: 'efua@example.com',
        token: 't',
        role: 'USER',
      ),
      isNewUser: false,
      message: 'Signed in',
    );
  }
}

void main() {
  late KnownPhones phones;
  late _Server server;
  late _Reset reset;
  late _Google google;
  late _Sso sso;

  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    FlutterSecureStorage.setMockInitialValues({});
    AuthGuard.isAuthenticated = false;
    newPhoneCode.value = null;
    phones = KnownPhones();
    server = _Server(phones);
    reset = _Reset();
    google = _Google();
    sso = _Sso(google);
  });

  tearDown(() => AuthGuard.isAuthenticated = false);

  void keepKnown() => FlutterSecureStorage.setMockInitialValues({
    'known_phone': jsonEncode(_known.toJson()),
  });

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 200));
    }
  }

  Future<GoRouter> open(
    WidgetTester tester, {
    String at = AzRoutes.login,
    Size size = const Size(390, 844),
    double textScale = 1,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final tp = ThemeProvider();
    await tester.runAsync(() async {
      while (!tp.isLoaded) {
        await Future<void>.delayed(const Duration(milliseconds: 1));
      }
    });
    final real = createAppRouter();
    addTearDown(real.dispose);
    // Home itself is not what is tested here.
    final router = GoRouter(
      initialLocation: at,
      redirect: real.configuration.topRedirect,
      routes: [
        GoRoute(
          path: AzRoutes.shell,
          builder: (_, _) => const Scaffold(body: Text('Home')),
        ),
        for (final route in real.configuration.routes)
          if (route is GoRoute &&
              const {
                AzRoutes.login,
                AzRoutes.approvePhone,
                AzRoutes.resetPin,
              }.contains(route.path))
            route,
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          themeProvider.overrideWith((ref) => tp),
          knownPhonesProvider.overrideWithValue(phones),
          pinSignInProvider.overrideWithValue(server),
          pinResetProvider.overrideWithValue(reset),
          ssoServiceProvider.overrideWithValue(sso),
          apiClientProvider.overrideWithValue(
            ApiClient(
              client: MockClient(
                (_) async => http.Response(
                  jsonEncode({'success': true, 'onboardingCompleted': true}),
                  200,
                ),
              ),
            ),
          ),
        ],
        child: MaterialApp.router(
          routerConfig: router,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: TextScaler.linear(textScale)),
            child: child!,
          ),
        ),
      ),
    );
    await settle(tester);
    return router;
  }

  Finder at(String key) => find.byKey(ValueKey(key));

  Future<void> tap(WidgetTester tester, Finder what) async {
    await tester.ensureVisible(what);
    await tester.pump();
    await tester.tap(what);
    await settle(tester);
  }

  Future<void> keys(WidgetTester tester, String pin) async {
    for (final digit in pin.split('')) {
      await tester.ensureVisible(at('pin-key-$digit'));
      await tester.tap(at('pin-key-$digit'));
      await tester.pump();
    }
    await settle(tester);
  }

  group('a phone the account knows', () {
    setUp(keepKnown);

    testWidgets('greets the person and lets them in with the PIN', (
      tester,
    ) async {
      await open(tester);
      expect(find.text('Welcome back, Efua.'), findsOneWidget);
      expect(find.text('@efua'), findsOneWidget);
      expect(find.byType(AzAvatar), findsOneWidget);
      expect(at('login-continue-google'), findsNothing);
      expect(find.textContaining('text', findRichText: true), findsNothing);
      await keys(tester, '4826');
      expect(server.calls, ['known u1 4826']);
      expect(find.text('Home'), findsOneWidget);
    });

    testWidgets('a wrong PIN stays here and says how many tries are left', (
      tester,
    ) async {
      server.answers.add(_refusal(401, 'PIN_INVALID', 'No.', left: 1));
      await open(tester);
      await keys(tester, '1111');
      expect(find.text('That PIN is not right. 1 try left.'), findsOneWidget);
      expect(find.text('Home'), findsNothing);
      await keys(tester, '4826');
      expect(server.calls.last, 'known u1 4826');
      expect(find.text('Home'), findsOneWidget);
    });

    for (final code in [
      'DEVICE_NOT_TRUSTED',
      'FULL_SIGN_IN_REQUIRED',
      'PIN_NOT_CONFIGURED',
    ]) {
      testWidgets('$code shows the other ways, and why', (tester) async {
        server.answers.add(_refusal(403, code, 'Sign in another way.'));
        await open(tester);
        await keys(tester, '4826');
        expect(find.text('Sign in another way.'), findsOneWidget);
        expect(find.byKey(const Key('login-continue-google')), findsOneWidget);
      });
    }

    testWidgets('another account: asked first, then this phone forgets', (
      tester,
    ) async {
      await open(tester);
      await tap(tester, at('known-phone-another'));
      await tap(tester, find.text('Cancel'));
      expect(server.calls, isEmpty);
      expect(at('known-phone'), findsOneWidget);
      await tap(tester, at('known-phone-another'));
      await tap(tester, find.text('Use another account').last);
      expect(server.calls, ['forget']);
      expect(find.byKey(const Key('login-continue-google')), findsOneWidget);
      expect(await KnownPhones().load(), isNull);
    });

    testWidgets('a forgotten PIN: Google signs in, then a new PIN, then Home', (
      tester,
    ) async {
      await open(tester);
      await tap(tester, at('known-phone-forgot'));
      await tap(tester, at('pin-reset-google'));
      expect(find.text('Choose a new PIN'), findsOneWidget);
      expect(find.text('Home'), findsNothing);
      await keys(tester, '4826');
      await keys(tester, '4826');
      expect(sso.signedInWith, [_idToken('efua@example.com')]);
      expect(reset.confirmed, [
        (SsoProvider.google, _idToken('efua@example.com'), '4826'),
      ]);
      expect(find.text('Home'), findsOneWidget);
    });

    testWidgets('a forgotten PIN: another Google account opens nothing', (
      tester,
    ) async {
      google.email = 'someone@example.com';
      await open(tester);
      await tap(tester, at('known-phone-forgot'));
      await tap(tester, at('pin-reset-google'));
      expect(sso.signedInWith, isEmpty);
      expect(
        find.textContaining('That is not the Google account of @efua'),
        findsOneWidget,
      );
    });

    testWidgets('a small phone with large text scrolls, never overflows', (
      tester,
    ) async {
      await open(tester, size: const Size(320, 568), textScale: 2);
      expect(tester.takeException(), isNull);
      await keys(tester, '4826');
      expect(find.text('Home'), findsOneWidget);
    });
  });

  group('a new phone', () {
    Future<void> ask(WidgetTester tester) async {
      await tap(tester, find.byKey(const Key('login-email-pin')));
      await tester.enterText(at('new-phone-email'), 'efua@example.com');
      await tap(tester, at('new-phone-next'));
      await keys(tester, '4826');
    }

    testWidgets('email and PIN open nothing; the code from the email does', (
      tester,
    ) async {
      await open(tester);
      await ask(tester);
      expect(server.calls, ['ask efua@example.com 4826']);
      expect(find.text('Look in your email'), findsOneWidget);
      expect(find.text('Home'), findsNothing);
      await tester.enterText(at('new-phone-code'), '12345678');
      await settle(tester);
      expect(server.calls.last, 'confirm r1 12345678');
      expect(find.text('Home'), findsOneWidget);
    });

    testWidgets('a wrong code is answered in place; the authenticator when it '
        'is asked for', (tester) async {
      await open(tester);
      await ask(tester);
      server.answers.addAll([
        _refusal(400, 'APPROVAL_INVALID', 'That code is wrong.'),
        _refusal(403, 'SSO_TOTP_REQUIRED', 'Enter your authenticator code.'),
      ]);
      await tester.enterText(at('new-phone-code'), '00000000');
      await settle(tester);
      expect(find.text('That code is wrong.'), findsOneWidget);
      await tester.enterText(at('new-phone-code'), '12345678');
      await settle(tester);
      expect(find.text('Authenticator code'), findsOneWidget);
      expect(at('new-phone-error'), findsNothing);
      await tester.enterText(at('new-phone-authenticator'), '654321');
      await tap(tester, at('new-phone-sign-in'));
      expect(server.calls.last, 'confirm r1 12345678 654321');
      expect(find.text('Home'), findsOneWidget);
    });

    testWidgets('a server without email says so before anything is typed', (
      tester,
    ) async {
      reset.email = false;
      await open(tester);
      await tap(tester, find.byKey(const Key('login-email-pin')));
      expect(at('new-phone-email'), findsNothing);
      expect(
        find.textContaining('Azaman cannot send emails yet'),
        findsOneWidget,
      );
      await tap(tester, at('new-phone-back'));
      expect(find.byKey(const Key('login-continue-google')), findsOneWidget);
    });

    testWidgets('Azaman was closed while the person read their email: it opens '
        'at the code', (tester) async {
      server.request = NewPhoneRequest(
        id: 'r1',
        until: DateTime.now().add(const Duration(minutes: 5)),
      );
      await open(tester);
      expect(at('new-phone-code'), findsOneWidget);
      await tap(tester, at('new-phone-back'));
      expect(at('new-phone-email'), findsOneWidget);
      expect(server.request, isNull);
    });
  });

  group('the link from the email', () {
    testWidgets('on the phone that asked, it signs in by itself and is not '
        'kept in the address', (tester) async {
      server.request = NewPhoneRequest(
        id: 'r1',
        until: DateTime.now().add(const Duration(minutes: 5)),
      );
      final router = await open(tester, at: '/approve-phone#12345678');
      expect(server.calls, ['confirm r1 12345678']);
      expect(newPhoneCode.value, isNull);
      expect(find.text('Home'), findsOneWidget);
      expect(
        router.routerDelegate.currentConfiguration.uri.toString(),
        AzRoutes.shell,
      );
    });

    testWidgets('on any other phone it opens nothing, and says where it '
        'belongs', (tester) async {
      final router = await open(tester, at: '/approve-phone#12345678');
      expect(server.calls, isEmpty);
      expect(find.text('1234 5678'), findsOneWidget);
      expect(find.textContaining('someone knows your PIN'), findsOneWidget);
      expect(
        router.routerDelegate.currentConfiguration.uri.toString(),
        AzRoutes.approvePhone,
      );
      await tap(tester, at('approve-phone-new-pin'));
      expect(find.text('Forgot your PIN?'), findsOneWidget);
    });

    testWidgets('a phone that is signed in is never signed over', (
      tester,
    ) async {
      AuthGuard.isAuthenticated = true;
      server.request = NewPhoneRequest(
        id: 'r1',
        until: DateTime.now().add(const Duration(minutes: 5)),
      );
      await open(tester, at: '/approve-phone#12345678');
      expect(server.calls, isEmpty);
      expect(at('approve-phone-code'), findsOneWidget);
    });
  });
}
