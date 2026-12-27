// The Security page says what the server and the phone said, and nothing
// moves before it is true.

import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:azaman/models/user_model.dart';
import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/screens/security_settings.dart';
import 'package:azaman/screens/settings/security/security_facts.dart';
import 'package:azaman/screens/settings/security/set_password_screen.dart';
import 'package:azaman/screens/settings/settings_kit.dart';
import 'package:azaman/services/account_deletion_service.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/services/app_unlock_gateway.dart';
import 'package:azaman/services/money_open_time.dart';
import 'package:azaman/services/money_unlock_flow.dart';
import 'package:azaman/services/phone_lock.dart';
import 'package:azaman/services/socket_service.dart';
import 'package:azaman/services/sso_gateway.dart';

import '../../support/unlock_test_support.dart';

class _Server {
  Map<String, Object?>? methods = {
    'hasPassword': true,
    'google': true,
    'apple': false,
    'canSetPassword': false,
  };
  Map<String, Object?>? codes = {
    'authenticatorOn': true,
    'left': 0,
    'total': 0,
  };
  List<Map<String, Object?>>? devices = [
    {
      'id': 'b',
      'device': 'Chrome on Windows',
      'createdAt': '2026-05-11T18:12:00',
      'isCurrent': false,
    },
    {
      'id': 'a',
      'device': 'Android App',
      'createdAt': '2026-05-12T09:00:00',
      'isCurrent': true,
    },
  ];
  int othersStatus = 200;
  final sent = <String>[];
  final bodies = <Object?>[];

  ApiClient get api => ApiClient(
    client: MockClient((request) async {
      final path = request.url.path;
      final what = path.substring(path.indexOf('/security'));
      http.Response json(Object? body, [int status = 200]) =>
          http.Response(jsonEncode(body), status);
      if (request.method == 'POST') {
        sent.add(what);
        bodies.add(jsonDecode(request.body));
        if (what.endsWith('/revoke')) {
          devices!.removeWhere((d) => what.contains('/${d['id']}/'));
          return json({'success': true});
        }
        if (what.endsWith('/revoke-others')) {
          if (othersStatus != 200) {
            return json({
              'success': false,
              'code': 'DEVICE_UNKNOWN',
              'message': 'This device could not be recognised.',
            }, othersStatus);
          }
          devices!.removeWhere((d) => d['isCurrent'] != true);
          return json({'success': true, 'revokedCount': 1});
        }
        return json({
          'success': true,
          'accessToken': 'new',
          'refreshToken': 'r2',
        });
      }
      Object? body;
      if (what.endsWith('/sign-in-methods')) body = methods;
      if (what.endsWith('/backup-codes')) body = codes;
      if (what.endsWith('/sessions') && devices != null) {
        body = {'sessions': devices};
      }
      return body == null ? json({'message': 'Not found'}, 404) : json(body);
    }),
  );
}

class _Caps implements AppUnlockGateway {
  _Caps({this.fails = false});
  final bool fails;
  @override
  Future<AppUnlockCapabilities> capabilities() async => fails
      ? throw Exception('no answer')
      : const AppUnlockCapabilities(
          pinConfigured: true,
          authenticatorConfigured: true,
          phoneVerified: false,
        );
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Auth extends AuthProvider {
  @override
  User? get user => User(
    id: 'u1',
    username: 'efua',
    email: 'efua@example.com',
    token: 't',
    role: 'USER',
  );
}

class _Google implements SsoGateway {
  @override
  Future<String> acquireGoogleIdToken() async => 'google-proof';
  @override
  Future<String> acquireAppleIdToken() => throw UnimplementedError();
}

Future<void> _pump(
  WidgetTester tester,
  _Server server, {
  AppUnlockGateway? caps,
  FakePhone? phone,
  Widget page = const SecuritySettingsScreen(),
}) async {
  tester.view
    ..physicalSize = const Size(400, 1900)
    ..devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final api = server.api;
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        securityApiClientProvider.overrideWithValue(api),
        accountDeletionServiceProvider.overrideWithValue(
          AccountDeletionService(api),
        ),
        appUnlockGatewayProvider.overrideWithValue(caps ?? _Caps()),
        phoneLockProvider.overrideWithValue(phone ?? FakePhone(on: false)),
        authProvider.overrideWith((ref) => _Auth()),
      ],
      child: MaterialApp(
        initialRoute: '/page',
        routes: {'/': (_) => const SizedBox(), '/page': (_) => page},
      ),
    ),
  );
  await _settle(tester);
}

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 6; i++) {
    await tester.pump(const Duration(milliseconds: 200));
  }
}

String? _value(WidgetTester tester, String title) => tester
    .widgetList<SettingsRow>(find.byType(SettingsRow))
    .firstWhere((r) => r.title == title)
    .value;

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({'auth_token': 't'});
    securityNow = () => DateTime(2026, 5, 12, 10);
    addTearDown(() => securityNow = DateTime.now);
  });

  testWidgets('says what is on, what is missing and what to do', (
    tester,
  ) async {
    await _pump(tester, _Server());
    expect(find.text('2 of 3 protections are on'), findsOneWidget);
    expect(find.text('Save your backup codes to finish.'), findsOneWidget);
    expect(_value(tester, 'Password'), 'Set');
    expect(_value(tester, 'Google'), 'Linked');
    expect(_value(tester, 'Two-step sign-in'), 'On');
    expect(find.text('Not saved'), findsOneWidget);
    expect(_value(tester, 'Azaman PIN'), 'Set');
    expect(_value(tester, 'Money stays unlocked'), 'Locks at once');
    expect(find.textContaining('Lock Azaman'), findsNothing);
    expect(find.text('Last seen yesterday, 6:12 pm'), findsOneWidget);
    expect(find.text('Unfinished payments'), findsNothing);
  });

  testWidgets('what is missing first is the one to do next', (tester) async {
    final server = _Server()
      ..codes = {'authenticatorOn': false, 'left': 0, 'total': 0};
    await _pump(tester, server, caps: FakeUnlockServer());
    expect(find.text('1 of 3 protections are on'), findsOneWidget);
    expect(find.text('Turn on two-step sign-in next.'), findsOneWidget);
  });

  testWidgets('an answer that did not come reads as not known', (tester) async {
    await _pump(tester, _Server()..devices = null, caps: _Caps(fails: true));
    expect(find.text('We could not check everything'), findsOneWidget);
    expect(_value(tester, 'Two-step sign-in'), '—');
    expect(_value(tester, 'Azaman PIN'), '—');
    expect(find.text('We could not load this'), findsOneWidget);
    expect(find.text('No devices to show'), findsNothing);
  });

  testWidgets('a server from before backup codes has no such row', (
    tester,
  ) async {
    await _pump(
      tester,
      _Server()
        ..codes = null
        ..methods = null,
    );
    expect(find.text('Backup codes'), findsNothing);
    expect(find.text('All your protections are on'), findsOneWidget);
    // Assumed, not known: no value is claimed.
    expect(_value(tester, 'Password'), isNull);
  });

  testWidgets('signs one device out after a yes, and only then', (
    tester,
  ) async {
    final server = _Server();
    await _pump(tester, server);
    expect(find.text('This phone'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('sign-out-b')));
    await _settle(tester);
    expect(server.sent, isEmpty);
    await tester.tap(find.text('Sign it out'));
    await _settle(tester);
    expect(server.sent, ['/security/sessions/b/revoke']);
    expect(find.text('Chrome on Windows'), findsNothing);
    expect(find.text('Android App'), findsOneWidget);
  });

  testWidgets(
    'a refused sign out everywhere else leaves the list and says so',
    (tester) async {
      final server = _Server()..othersStatus = 409;
      await _pump(tester, server);
      await tester.tap(find.byKey(const ValueKey('sign-out-others')));
      await _settle(tester);
      await tester.tap(find.text('Sign them out'));
      await _settle(tester);
      expect(server.sent, ['/security/sessions/revoke-others']);
      expect(find.text('Chrome on Windows'), findsOneWidget);
      expect(find.textContaining('Nobody was signed out.'), findsOneWidget);
    },
  );

  testWidgets('a server that cannot tell this phone apart offers no "else"', (
    tester,
  ) async {
    final server = _Server();
    for (final d in server.devices!) {
      d['isCurrent'] = false;
    }
    await _pump(tester, server);
    expect(find.byKey(const ValueKey('sign-out-others')), findsNothing);
    expect(find.byKey(const ValueKey('sign-out-everywhere')), findsOneWidget);
    expect(
      find.text('We could not tell which of these is this phone.'),
      findsOneWidget,
    );
  });

  testWidgets('money stays unlocked for longer only with proof', (
    tester,
  ) async {
    final phone = FakePhone();
    final server = FakeUnlockServer();
    await _pump(tester, _Server(), phone: phone, caps: server);
    final prefs = await SharedPreferences.getInstance();
    Future<void> pick(String words) async {
      await tester.tap(find.byKey(const ValueKey('money-open-time')));
      await tester.pumpAndSettle();
      await tester.tap(find.text(words).last);
      await tester.pumpAndSettle();
    }

    // The phone says no and the page is left: nothing changes.
    await pick('5 minutes');
    expect(unlockPage(), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(_value(tester, 'Money stays unlocked'), 'Locks at once');
    expect(prefs.getInt(moneyOpenTimeKey('u1')), isNull);

    phone.answer = true;
    await pick('5 minutes');
    expect(_value(tester, 'Money stays unlocked'), '5 minutes');
    expect(prefs.getInt(moneyOpenTimeKey('u1')), 300);

    // Shorter is stricter, so it asks nobody.
    final asked = phone.asked;
    await pick('1 minute');
    expect(_value(tester, 'Money stays unlocked'), '1 minute');
    expect(phone.asked, asked);
  });

  testWidgets('asking at every payment goes on freely and off with proof', (
    tester,
  ) async {
    final phone = FakePhone();
    await _pump(tester, _Server(), phone: phone, caps: FakeUnlockServer());
    final row = find.byKey(const ValueKey('every-payment-switch'));
    await tester.tap(row);
    await tester.pumpAndSettle();
    expect(phone.every, isTrue);
    expect(phone.asked, 0);

    await tester.tap(row);
    await tester.pumpAndSettle();
    expect(unlockPage(), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(phone.every, isTrue);

    phone.answer = true;
    await tester.tap(row);
    await tester.pumpAndSettle();
    expect(phone.every, isFalse);
  });

  testWidgets('a finger alone never turns itself on: the PIN comes first', (
    tester,
  ) async {
    final phone = FakePhone(on: false, answer: true);
    await _pump(tester, _Server(), phone: phone, caps: FakeUnlockServer());
    final row = find.byKey(const ValueKey('fingerprint-switch'));
    await tester.tap(row);
    await tester.pumpAndSettle();
    expect(unlockPage(), findsOneWidget);
    expect(phone.asked, 0, reason: 'no finger will do here');
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(phone.on, isFalse);

    await tester.tap(row);
    await tester.pumpAndSettle();
    await typeUnlockPin(tester, '2468');
    expect(phone.on, isTrue);

    // Off is stricter, so it asks nobody.
    final asked = phone.asked;
    await tester.tap(row);
    await tester.pumpAndSettle();
    expect(phone.on, isFalse);
    expect(phone.asked, asked);
  });

  testWidgets('a fingerprint the phone refused changes nothing', (
    tester,
  ) async {
    final phone = FakePhone(on: false);
    await _pump(tester, _Server(), phone: phone, caps: FakeUnlockServer());
    await tester.tap(find.byKey(const ValueKey('fingerprint-switch')));
    await tester.pumpAndSettle();
    await typeUnlockPin(tester, '2468');
    expect(phone.on, isFalse);
    expect(
      find.text('Your phone did not confirm it was you. It is still off.'),
      findsOneWidget,
    );
  });

  testWidgets('an account without a password sets one with its provider', (
    tester,
  ) async {
    final server = _Server()
      ..methods = {
        'hasPassword': false,
        'google': true,
        'canSetPassword': true,
      };
    await _pump(
      tester,
      server,
      page: SetPasswordScreen(
        methods: const SignInMethods(
          hasPassword: false,
          google: true,
          canSetPassword: true,
        ),
        ssoGateway: _Google(),
      ),
    );
    final save = find.byKey(const ValueKey('set-password-save'));
    await tester.enterText(find.byType(TextField).first, 'long enough');
    await tester.enterText(find.byType(TextField).last, 'not the same');
    await tester.tap(save);
    await _settle(tester);
    expect(find.text('The two passwords are not the same.'), findsOneWidget);
    expect(server.sent, isEmpty);

    await tester.enterText(find.byType(TextField).last, 'long enough');
    await tester.tap(save);
    await _settle(tester);
    expect(server.bodies.single, {
      'newPassword': 'long enough',
      'provider': 'google',
      'idToken': 'google-proof',
    });
    const storage = FlutterSecureStorage();
    expect(await storage.read(key: 'auth_token'), 'new');
    expect(await storage.read(key: 'refresh_token'), 'r2');
    expect(find.byType(SetPasswordScreen), findsNothing);
    SocketService.instance.disconnect();
    await tester.pump(const Duration(seconds: 30));
  });
}
