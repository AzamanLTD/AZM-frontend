// The page a PIN link opens: straight at the new PIN, and nothing says it is
// set before the server does. The link goes through the real router, which must
// not keep its secret in the address.
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/router/app_router.dart' show createAppRouter;
import 'package:azaman/router/auth_guard.dart';
import 'package:azaman/router/route_registry.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/services/pin_reset.dart';
import 'package:azaman/utils/support_contact.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';

final _secret = 'aB3_-' * 8 + 'xyz';

class _Server implements PinReset {
  PinResetWays can = const PinResetWays(email: true, google: true, apple: true);
  final asked = <String>[];
  final confirmed = <(String?, String, String)>[];
  final refusals = <ApiException>[];

  @override
  Future<PinResetWays> ways() async => can;

  @override
  Future<String> askByEmail(String email) async {
    asked.add(email);
    return 'If an account uses that email address, we have sent it a message.';
  }

  @override
  Future<void> confirm(
    PinResetProof proof, {
    required String newPin,
    String authenticatorCode = '',
  }) async {
    confirmed.add((proof.token, newPin, authenticatorCode));
    if (refusals.isNotEmpty) throw refusals.removeAt(0);
  }
}

ApiException _refusal(String code, String message) =>
    ApiException(message: message, statusCode: 400, code: code);

void main() {
  late _Server server;

  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    AuthGuard.isAuthenticated = false;
    pinResetSecret.value = null;
    server = _Server();
  });

  Future<GoRouter> open(
    WidgetTester tester, {
    String? link,
    double textScale = 1,
  }) async {
    tester.view.physicalSize = const Size(1170, 2532);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final tp = ThemeProvider();
    await tester.runAsync(() async {
      while (!tp.isLoaded) {
        await Future<void>.delayed(const Duration(milliseconds: 1));
      }
    });
    final router = createAppRouter();
    addTearDown(router.dispose);
    router.go(link ?? '/reset-pin#$_secret');
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          themeProvider.overrideWith((ref) => tp),
          pinResetProvider.overrideWithValue(server),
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
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump(const Duration(milliseconds: 400));
    return router;
  }

  Finder at(String key) => find.byKey(ValueKey(key));

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(milliseconds: 200));
    }
  }

  Future<void> type(WidgetTester tester, String key, String text) async {
    await tester.enterText(at(key), text);
    await settle(tester);
  }

  testWidgets('the link opens straight at the new PIN, and is not kept in the '
      'address', (tester) async {
    final router = await open(tester);
    expect(find.text('Choose a new PIN'), findsOneWidget);
    expect(
      router.routerDelegate.currentConfiguration.uri.toString(),
      AzRoutes.resetPin,
    );
    expect(pinResetSecret.value, isNull);

    await type(tester, 'pin-reset-new', '4826');
    expect(find.text('Type it again'), findsOneWidget);
    expect(server.confirmed, isEmpty);
    await type(tester, 'pin-reset-again', '4826');
    expect(server.confirmed, [(_secret, '4826', '')]);
    expect(find.text('Your new PIN is set.'), findsOneWidget);
  });

  testWidgets('the keys on the page write the PIN', (tester) async {
    await open(tester);
    for (final digit in ['4', '8', '2']) {
      await tester.tap(at('pin-key-$digit'));
      await tester.pump();
    }
    await tester.tap(at('pin-key-delete'));
    for (final digit in ['2', '6']) {
      await tester.tap(at('pin-key-$digit'));
      await tester.pump();
    }
    await settle(tester);
    expect(find.text('Type it again'), findsOneWidget);
  });

  testWidgets('an easy PIN and two that differ are refused here', (
    tester,
  ) async {
    await open(tester);
    await type(tester, 'pin-reset-new', '1994');
    expect(find.textContaining('looks like a year'), findsOneWidget);
    await type(tester, 'pin-reset-new', '4826');
    await type(tester, 'pin-reset-again', '4827');
    expect(find.textContaining('were not the same'), findsOneWidget);
    expect(at('pin-reset-new'), findsOneWidget);
    expect(server.confirmed, isEmpty);
  });

  testWidgets('an authenticator is asked for, and the PIN is not typed twice', (
    tester,
  ) async {
    server.refusals.addAll([
      _refusal('RESET_TOTP_REQUIRED', 'Enter your authenticator code.'),
      _refusal('RESET_TOTP_DENIED', 'That code is not right.'),
    ]);
    await open(tester);
    await type(tester, 'pin-reset-new', '4826');
    await type(tester, 'pin-reset-again', '4826');
    expect(find.text('Authenticator code'), findsOneWidget);
    expect(at('pin-reset-error'), findsNothing, reason: 'asked, not refused');
    for (final code in ['111111', '222222']) {
      await tester.enterText(at('pin-reset-authenticator'), code);
      await tester.tap(find.text('Save my new PIN'));
      await settle(tester);
    }
    expect(server.confirmed.map((c) => (c.$2, c.$3)), [
      ('4826', ''),
      ('4826', '111111'),
      ('4826', '222222'),
    ]);
    expect(find.text('Your new PIN is set.'), findsOneWidget);
  });

  testWidgets('a link that is over offers a new one by email only, for nobody '
      'is signed in', (tester) async {
    server.refusals.add(
      _refusal('RESET_INVALID', 'That link is wrong, was used or is too old.'),
    );
    await open(tester);
    await type(tester, 'pin-reset-new', '4826');
    await type(tester, 'pin-reset-again', '4826');
    expect(find.textContaining('was used or is too old'), findsOneWidget);
    expect(at('pin-reset-google'), findsNothing);
    await tester.tap(at('pin-reset-by-email'));
    await settle(tester);
    await tester.enterText(at('pin-reset-email'), 'ama@example.com');
    await tester.tap(find.text('Email me a link'));
    await settle(tester);
    expect(server.asked, ['ama@example.com']);
    expect(
      find.textContaining('If an account uses that email'),
      findsOneWidget,
    );
  });

  testWidgets('a server that cannot email says so and gives the way out', (
    tester,
  ) async {
    server.can = const PinResetWays(email: false, google: true, apple: true);
    await open(tester, link: AzRoutes.resetPin);
    expect(find.textContaining('cannot send emails yet'), findsOneWidget);
    expect(at('pin-reset-by-email'), findsNothing);
    final opened = <Uri>[];
    final before = openMail;
    openMail = (uri) async {
      opened.add(uri);
      return true;
    };
    addTearDown(() => openMail = before);
    await tester.tap(find.text('Write to support'));
    await settle(tester);
    expect(opened.single.path, kSupportEmail);
  });

  testWidgets('nothing overflows at twice the text size', (tester) async {
    await open(tester, textScale: 2);
    expect(tester.takeException(), isNull);
    expect(at('pin-reset-new'), findsOneWidget);
  });
}
