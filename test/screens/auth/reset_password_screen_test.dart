// Resetting a password in the app: what is offered, what is sent, and that
// nothing says "changed" before the server does. A reset link goes through the
// real router, which must not keep its secret in the address.
import 'dart:convert';

import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/router/app_router.dart' show createAppRouter;
import 'package:azaman/router/auth_guard.dart';
import 'package:azaman/router/route_registry.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/services/password_reset.dart';
import 'package:azaman/utils/support_contact.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

final _secret = 'aB3_-' * 8 + 'xyz';

class _Server extends ApiClient {
  Map<String, dynamic> options = {'email': true, 'text': true};
  Exception? optionsFailure;
  int asked = 0;
  final posts = <(String, Map<String, dynamic>)>[];

  /// Thrown by the next confirms, in order, before one succeeds.
  final refusals = <ApiException>[];

  @override
  Future<http.Response> get(
    String endpoint, {
    Map<String, String>? headers,
    bool requireAuth = true,
  }) async {
    asked++;
    expect(endpoint, '/auth/password-reset/options?place=app');
    expect(requireAuth, isFalse);
    if (optionsFailure case final failure?) throw failure;
    return http.Response(jsonEncode(options), 200);
  }

  @override
  Future<http.Response> post(
    String endpoint,
    Map<String, dynamic> body, {
    Map<String, String>? headers,
    bool requireAuth = true,
    String? idempotencyKey,
  }) async {
    expect(requireAuth, isFalse);
    posts.add((endpoint, body));
    if (endpoint == '/auth/password-reset') {
      return http.Response(
        jsonEncode({
          'message': 'If there is an account, it is on its way.',
          if (body['channel'] == 'text') 'requestId': 'r-1',
        }),
        200,
      );
    }
    if (refusals.isNotEmpty) throw refusals.removeAt(0);
    return http.Response('{"success":true}', 200);
  }
}

ApiException _refusal(String code, String message, [int status = 400]) =>
    ApiException(message: message, statusCode: status, code: code);

void main() {
  late _Server server;

  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    AuthGuard.isAuthenticated = false;
    passwordResetSecret.value = null;
    server = _Server();
  });

  Future<GoRouter> open(
    WidgetTester tester, {
    String link = AzRoutes.resetPassword,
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
    router.go(link);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          themeProvider.overrideWith((ref) => tp),
          apiClientProvider.overrideWithValue(server),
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

  Finder field(String key) => find.byKey(ValueKey(key));

  Future<void> tap(WidgetTester tester, String label) async {
    final target = find.text(label);
    await tester.ensureVisible(target);
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(target);
    await tester.pump(const Duration(milliseconds: 50));
    await tester.pump(const Duration(milliseconds: 400));
  }

  Future<void> typePassword(WidgetTester tester, String value) async {
    await tester.enterText(field('reset-password'), value);
    await tester.enterText(field('reset-again'), value);
  }

  testWidgets('asking by email repeats the server and claims nothing more', (
    tester,
  ) async {
    await open(tester);
    await tap(tester, 'Email me a link');
    expect(find.text('Enter your email address.'), findsOneWidget);
    expect(server.posts, isEmpty);

    await tester.enterText(field('reset-email'), ' person@example.com ');
    await tap(tester, 'Email me a link');
    expect(server.posts.single.$2, containsPair('email', 'person@example.com'));
    expect(
      find.text('If there is an account, it is on its way.'),
      findsOneWidget,
    );
    expect(field('reset-password'), findsNothing);
    expect(find.text('Password changed'), findsNothing);
  });

  testWidgets('a texted code sets the password, and only then says so', (
    tester,
  ) async {
    await open(tester);
    await tap(tester, 'Use my phone number instead');
    await tester.enterText(field('reset-phone'), '0200000000');
    await tap(tester, 'Text me a code');

    await typePassword(tester, 'short');
    await tester.enterText(field('reset-code'), '482913');
    await tap(tester, 'Save new password');
    expect(find.text('Use at least 8 characters.'), findsOneWidget);
    await typePassword(tester, 'a new password');
    await tester.enterText(field('reset-again'), 'another one');
    await tap(tester, 'Save new password');
    expect(find.text('The two passwords are not the same.'), findsOneWidget);
    expect(server.posts, hasLength(1));

    server.refusals.add(
      _refusal('RESET_INVALID', 'That code is wrong or too old.'),
    );
    await typePassword(tester, 'a new password');
    await tap(tester, 'Save new password');
    expect(find.text('That code is wrong or too old.'), findsOneWidget);
    expect(find.text('Password changed'), findsNothing);

    // A mistyped code can be typed again.
    await tester.enterText(field('reset-code'), '482914');
    await tap(tester, 'Save new password');
    expect(server.posts.last.$1, '/auth/password-reset/confirm');
    expect(server.posts.last.$2, {
      'requestId': 'r-1',
      'code': '482914',
      'newPassword': 'a new password',
    });
    expect(find.text('Password changed'), findsOneWidget);
    expect(field('reset-password'), findsNothing);
    expect(find.text('Sign in'), findsOneWidget);
  });

  testWidgets('a reset link opens signed out and leaves the address', (
    tester,
  ) async {
    final router = await open(
      tester,
      link: 'https://azaman.tech/reset-password#$_secret',
    );
    expect(
      '${router.routeInformationProvider.value.uri}',
      isNot(contains(_secret)),
    );
    expect(
      '${router.routerDelegate.currentConfiguration.uri}',
      AzRoutes.resetPassword,
    );
    expect(passwordResetSecret.value, isNull);
    expect(server.asked, 0);

    // The server asks for the authenticator; a backup code answers it.
    server.refusals.add(
      _refusal('RESET_TOTP_REQUIRED', 'Enter your code.', 403),
    );
    await typePassword(tester, 'a new password');
    await tap(tester, 'Save new password');
    expect(field('reset-error'), findsNothing);
    server.refusals.add(
      _refusal('RESET_TOTP_DENIED', 'That code is not right.', 403),
    );
    await tester.enterText(field('reset-authenticator'), '123456');
    await tap(tester, 'Save new password');
    expect(find.text('That code is not right.'), findsOneWidget);
    await tester.enterText(field('reset-authenticator'), 'K7M2Q-9XR4T');
    await tap(tester, 'Save new password');
    expect(server.posts.last.$2, {
      'token': _secret,
      'newPassword': 'a new password',
      'totpToken': 'K7M2Q-9XR4T',
    });
    expect(find.text('Password changed'), findsOneWidget);
  });

  testWidgets('a used link offers only a new one', (tester) async {
    await open(tester, link: 'azaman://reset-password#$_secret');
    server.refusals.add(
      _refusal('RESET_INVALID', 'That link was used or is too old.'),
    );
    await typePassword(tester, 'a new password');
    await tap(tester, 'Save new password');
    expect(find.text('That link was used or is too old.'), findsOneWidget);
    expect(field('reset-password'), findsNothing);
    await tap(tester, 'Ask for a new link');
    expect(field('reset-email'), findsOneWidget);
    expect(server.asked, 1);
  });

  testWidgets('a second link replaces the one on the page', (tester) async {
    final router = await open(tester, link: '/reset-password#$_secret');
    final next = _secret.split('').reversed.join();
    router.go('/reset-password#$next');
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump(const Duration(milliseconds: 400));
    await typePassword(tester, 'a new password');
    await tap(tester, 'Save new password');
    expect(server.posts.single.$2['token'], next);
  });

  testWidgets('a server that can send nothing points to support', (
    tester,
  ) async {
    server.options = {'email': false, 'text': false};
    await open(tester);
    expect(find.textContaining(kSupportEmail), findsOneWidget);
    expect(find.text('Write to support'), findsOneWidget);
    expect(find.text('Email me a link'), findsNothing);
  });

  testWidgets('only what the server can send is offered', (tester) async {
    server.options = {'email': false, 'text': true};
    await open(tester);
    expect(find.text('Text me a code'), findsOneWidget);
    expect(find.text('Use my email instead'), findsNothing);
  });

  testWidgets('a failed load is not "nothing to send"', (tester) async {
    server.optionsFailure = _refusal('X', 'Down', 500);
    await open(tester);
    expect(find.textContaining('could not be loaded'), findsOneWidget);
    expect(find.textContaining(kSupportEmail), findsNothing);
    server.optionsFailure = null;
    await tap(tester, 'Try again');
    expect(field('reset-email'), findsOneWidget);
  });

  testWidgets('double text and labels: nothing overflows, targets are large', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await open(tester, link: '/reset-password#$_secret', textScale: 2);
    expect(tester.takeException(), isNull);
    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
    handle.dispose();
  });
}
