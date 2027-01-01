import 'dart:convert';
import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/router/route_registry.dart';
import 'package:azaman/screens/auth/identity_setup_screen.dart';
import 'package:azaman/services/account_setup_check.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/services/phone_verification_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../support/chat_server_fake.dart' show SignedInMember;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
  });

  test('only a complete mobile number is previewed and submitted', () {
    for (final input in [
      '0244123456',
      '244123456',
      '+233 244 123 456',
      '233244123456',
    ]) {
      expect(setupNumber(input), '+233244123456');
    }
    expect(setupNumber('+44 7700 900123'), '+447700900123');
    expect(setupNumber('0244123456/0244123457'), isNull);
    expect(setupNumber('0244123456 ext 4'), isNull);
    expect(setupNumber('02441234'), isNull);
    expect(setupNumber('02441234567'), isNull);
  });

  test(
    'the server resumes a required account without changing legacy setup',
    () async {
      Future<AccountSetup?> check(String response, {bool fresh = false}) =>
          pendingAccountSetup(
            ApiClient(
              client: MockClient((_) async => http.Response(response, 200)),
            ),
            fresh: fresh,
          );
      expect(await check('{"data":{"completed":true}}'), isNull);
      expect(
        await check('{"data":{"completed":false}}'),
        containsPair('identityRequired', false),
      );
      expect(
        await check('not json', fresh: true),
        containsPair('identityRequired', true),
      );
      expect(
        await check(
          '{"data":{"completed":false,"identityRequired":true,"handleChosen":true,"phoneVerified":false}}',
        ),
        {
          'identityRequired': true,
          'handleChosen': true,
          'phoneVerified': false,
        },
      );
    },
  );

  test(
    'pending identity survives a restart and stays scoped to its owner',
    () async {
      Future<AccountSetup?> check(String owner, String response) =>
          pendingAccountSetup(
            ApiClient(
              client: MockClient((_) async => http.Response(response, 200)),
            ),
            owner: owner,
          );
      await check(
        'a',
        '{"data":{"identityRequired":true,"handleChosen":true,"completed":false}}',
      );
      expect(await check('b', 'offline'), isNull);
      expect(await check('a', '{"data":{"completed":false}}'), {
        'identityRequired': true,
        'handleChosen': true,
        'phoneVerified': false,
      });
      expect(await check('a', 'offline'), {
        'identityRequired': true,
        'handleChosen': true,
        'phoneVerified': false,
      });
      expect(await check('a', '{"data":{"completed":true}}'), isNull);
      expect(await check('a', 'offline'), isNull);
    },
  );

  Future<void> tap(WidgetTester t, String label) async {
    final button = find.text(label);
    await t.ensureVisible(button);
    await t.pumpAndSettle();
    await t.tap(button);
    await t.pumpAndSettle();
  }

  Future<List<http.Request>> setup(
    WidgetTester t, {
    bool handleChosen = false,
    bool phoneVerified = false,
    bool refuseHandle = false,
  }) async {
    final requests = <http.Request>[];
    var completions = 0;
    final api = ApiClient(
      client: MockClient((request) async {
        requests.add(request);
        final body = jsonDecode(request.body);
        final result = switch (request.url.path) {
          '/api/users/handle' => {
            'success': !refuseHandle,
            'username': body['handle'],
          },
          '/api/security/phone/send-otp' => {'success': true},
          '/api/security/phone/verify-otp' => {
            'success': true,
            'phoneNumber': body['phoneNumber'],
          },
          '/api/users/onboarding/complete' => {
            'success': true,
            'data': {'completed': ++completions > 1},
          },
          _ => throw StateError(request.url.path),
        };
        return http.Response(
          jsonEncode(result),
          200,
          headers: {'content-type': 'application/json'},
        );
      }),
    );
    final router = GoRouter(
      initialLocation: AzRoutes.onboarding,
      routes: [
        GoRoute(
          path: AzRoutes.onboarding,
          builder: (_, _) => IdentitySetupScreen(
            handleChosen: handleChosen,
            phoneVerified: phoneVerified,
            service: PhoneVerificationService.withClient(api),
          ),
        ),
        GoRoute(
          path: AzRoutes.shell,
          builder: (_, _) => const Scaffold(body: Text('Entered home')),
        ),
      ],
    );
    addTearDown(router.dispose);
    await t.pumpWidget(
      ProviderScope(
        overrides: [
          authProvider.overrideWith(
            (_) => SignedInMember(
              username: handleChosen ? 'ama_test' : 'member_3f9a01b2c4d5',
            ),
          ),
          apiClientProvider.overrideWith((_) => api),
          themeProvider.overrideWith((_) => ThemeProvider()),
        ],
        child: MaterialApp.router(routerConfig: router),
      ),
    );
    await t.pumpAndSettle();
    return requests;
  }

  testWidgets(
    'Ghana prefix is never doubled on a compact phone with larger type',
    (t) async {
      t.view
        ..physicalSize = const Size(320, 640)
        ..devicePixelRatio = 1;
      t.platformDispatcher.textScaleFactorTestValue = 1.5;
      addTearDown(t.view.reset);
      addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
      final requests = await setup(t);
      final phone = find.byKey(const ValueKey('identity-phone'));
      expect(find.text('+233  '), findsOneWidget);
      for (final raw in ['0244123456', '233244123456', '+233 24 412 3456']) {
        await t.enterText(phone, raw);
        await t.pump();
        expect(find.text('+233  '), findsNothing);
        expect(find.textContaining('+233244123456'), findsOneWidget);
        expect(t.takeException(), isNull);
      }
      await tap(t, 'Send code');
      expect(requests, isEmpty);
      expect(find.text('Entered home'), findsNothing);
    },
  );

  testWidgets('changing the phone never reclaims a handle or reuses a code', (
    t,
  ) async {
    final requests = await setup(t);
    expect(find.text('Do this later'), findsNothing);
    final phone = find.byKey(const ValueKey('identity-phone'));
    final name = find.byKey(const ValueKey('username-field'));
    await t.enterText(name, 'Ama_TEST');
    await t.enterText(phone, '0244123456');
    await t.pump();
    expect(find.textContaining('+233244123456'), findsOneWidget);
    await tap(t, 'Send code');
    expect(jsonDecode(requests.first.body)['handle'], 'ama_test');
    final code = find.byKey(const ValueKey('phone-code-field'));
    await t.enterText(code, '314159');
    await tap(t, 'Change phone number');
    expect(name, findsNothing);
    await t.enterText(phone, '0244123457');
    await tap(t, 'Send code');
    expect(t.widget<TextField>(code).controller!.text, isEmpty);
    await t.enterText(code, '123456');
    await tap(t, 'Verify and continue');
    expect(find.text('Entered home'), findsNothing);
    expect(jsonDecode(requests[3].body), {
      'phoneNumber': '+233244123457',
      'code': '123456',
    });
    await tap(t, 'Continue');
    expect(find.text('Entered home'), findsOneWidget);
    expect(requests.map((r) => r.url.path), [
      '/api/users/handle',
      '/api/security/phone/send-otp',
      '/api/security/phone/send-otp',
      '/api/security/phone/verify-otp',
      '/api/users/onboarding/complete',
      '/api/users/onboarding/complete',
    ]);
  });

  testWidgets('an unconfirmed handle cannot start an SMS challenge', (t) async {
    final requests = await setup(t, refuseHandle: true);
    await t.enterText(find.byKey(const ValueKey('username-field')), 'ama_test');
    await t.enterText(
      find.byKey(const ValueKey('identity-phone')),
      '0244123456',
    );
    await tap(t, 'Send code');
    expect(requests.single.url.path, '/api/users/handle');
    expect(
      find.textContaining('could not confirm the username'),
      findsOneWidget,
    );
  });

  testWidgets('resume after verification only retries completion', (t) async {
    final requests = await setup(t, handleChosen: true, phoneVerified: true);
    await tap(t, 'Continue');
    expect(find.text('Entered home'), findsNothing);
    await tap(t, 'Continue');
    expect(find.text('Entered home'), findsOneWidget);
    expect(requests, hasLength(2));
    expect(
      requests.every((r) => r.url.path == '/api/users/onboarding/complete'),
      isTrue,
    );
  });
}
