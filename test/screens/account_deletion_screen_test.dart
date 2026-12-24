// Delete account asks the server, shows what the server stored, and never
// claims more: switched off, blocked, asked, waiting, cancelled.

import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:azaman/screens/account_deactivation_screen.dart';
import 'package:azaman/services/account_deletion_service.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/services/sso_gateway.dart';

const _path = '/users/me/deletion-request';

class _Gateway implements SsoGateway {
  final asked = <String>[];

  @override
  Future<String> acquireGoogleIdToken() async {
    asked.add('google');
    return 'google-proof';
  }

  @override
  Future<String> acquireAppleIdToken() async {
    asked.add('apple');
    return 'apple-proof';
  }
}

/// A small copy of the server's process.
class _Server {
  bool enabled = true;
  bool erasureActive = true;
  bool offline = false;
  int statusCode = 200;
  Map<String, dynamic> methods = {'hasPassword': true};
  List<Map<String, dynamic>> blockers = [];
  Map<String, dynamic>? forfeits;
  Map<String, dynamic>? request;
  String? code;
  final bodies = <Map<String, dynamic>>[];
  final calls = <String>[];

  /// Stores the request, then loses the answer on its way back.
  bool loseAnswer = false;

  static Map<String, dynamic> pending({List<Map>? blockers}) => {
    'status': 'PENDING',
    'requestedAt': '2026-12-24T12:00:00.000Z',
    'scheduledFor': '2027-01-23T12:00:00.000Z',
    'canCancel': true,
    'blockers': blockers,
  };

  http.Response _json(int status, Map<String, dynamic> body) => http.Response(
    jsonEncode({'success': status < 400, ...body}),
    status,
    headers: {'content-type': 'application/json'},
  );

  Future<http.Response> handle(http.Request req) async {
    if (offline) throw http.ClientException('off');
    final path = req.url.path.replaceFirst(RegExp('^/api'), '');
    calls.add('${req.method} $path');
    if (path == '/security/sign-in-methods') return _json(200, methods);
    if (req.method == 'GET') {
      if (statusCode != 200) return _json(statusCode, {'message': 'x'});
      return _json(200, {
        'enabled': enabled,
        'graceDays': 30,
        'erasureActive': erasureActive,
        'request': request,
        'blockers': blockers,
        'forfeits': forfeits,
      });
    }
    if (path.endsWith('/cancel')) {
      request = null;
      return _json(200, {'message': 'ok'});
    }
    if (path.endsWith('/acknowledge-forfeit')) return _json(200, {});
    final body = jsonDecode(req.body) as Map<String, dynamic>;
    bodies.add(body);
    if (methods['hasPassword'] == true && body['password'] != 'right') {
      return _json(401, {'code': 'PASSWORD_INVALID', 'message': 'no'});
    }
    if (code != null && body['totpToken'] == '') {
      return _json(401, {'code': '2FA_REQUIRED', 'message': 'code'});
    }
    if (code != null && body['totpToken'] != code) {
      return _json(401, {'message': 'That authenticator code is not right.'});
    }
    request = pending();
    if (loseAnswer) throw http.ClientException('lost');
    return _json(201, {'request': request});
  }
}

void main() {
  late _Server server;
  late _Gateway gateway;

  setUp(() {
    server = _Server();
    gateway = _Gateway();
    SharedPreferences.setMockInitialValues({});
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.it_nomads.com/flutter_secure_storage'),
          (_) async => null,
        );
  });

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 150));
    }
  }

  Future<void> open(WidgetTester tester, {double textScale = 1}) async {
    tester.view.physicalSize = const Size(390, 1800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          accountDeletionServiceProvider.overrideWithValue(
            AccountDeletionService(
              ApiClient(client: MockClient(server.handle)),
            ),
          ),
        ],
        child: MaterialApp(
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: TextScaler.linear(textScale)),
            child: child!,
          ),
          home: AccountDeactivationScreen(ssoGateway: gateway),
        ),
      ),
    );
    await settle(tester);
  }

  Future<void> tap(WidgetTester tester, String text) async {
    await tester.ensureVisible(find.text(text));
    await tester.tap(find.text(text));
    await settle(tester);
  }

  Future<void> answer(WidgetTester tester, String value) async {
    await tester.enterText(
      find.byKey(const ValueKey('second-factor-field')),
      value,
    );
    await tester.pump();
    await tap(tester, 'Ask for deletion');
  }

  for (final (name, set) in <(String, void Function(_Server))>[
    ('switched off', (s) => s.enabled = false),
    ('an older server without the route', (s) => s.statusCode = 404),
  ]) {
    testWidgets('$name: says so and gives the support address', (tester) async {
      set(server);
      await open(tester);
      expect(find.text('Not available in the app yet'), findsOneWidget);
      expect(find.textContaining('support@azaman.me'), findsOneWidget);
      expect(find.text('Delete my account'), findsNothing);
      expect(server.bodies, isEmpty);
    });
  }

  testWidgets('a failed load is a failure that can be tried again', (
    tester,
  ) async {
    server.offline = true;
    await open(tester);
    expect(find.text("Couldn't check your account"), findsOneWidget);
    expect(find.text('Delete my account'), findsNothing);
    server.offline = false;
    await tap(tester, 'Try again');
    expect(find.text('Delete my account'), findsOneWidget);
  });

  testWidgets('lists what is in the way, and looks again', (tester) async {
    server.blockers = [
      {'code': 'OPEN_ORDERS', 'message': 'You have an order that is open.'},
    ];
    await open(tester);
    expect(find.text('You have an order that is open.'), findsOneWidget);
    expect(find.text('Delete my account'), findsNothing);
    server.blockers = [];
    await tap(tester, 'Check again');
    expect(find.text('Delete my account'), findsOneWidget);
  });

  testWidgets('asks with the password and reason, then shows the date', (
    tester,
  ) async {
    await open(tester);
    await tap(tester, 'Privacy');
    await tap(tester, 'Delete my account');
    expect(find.textContaining('after 30 days'), findsWidgets);
    await tap(tester, 'Continue');
    expect(server.bodies, isEmpty, reason: 'nothing leaves before the proof');
    await answer(tester, 'wrong');
    expect(
      find.text('That password did not match. Try again.'),
      findsOneWidget,
    );
    expect(server.request, isNull);
    await answer(tester, 'right');
    expect(server.bodies.last, {
      'reasonCode': 'PRIVACY',
      'password': 'right',
      'totpToken': '',
    });
    expect(
      find.text('Your account will be deleted on 23 January 2027'),
      findsOneWidget,
    );
    expect(find.text('Cancel the deletion'), findsOneWidget);
  });

  testWidgets('the authenticator code is asked for as well as the password', (
    tester,
  ) async {
    server.code = '123456';
    await open(tester);
    await tap(tester, 'Delete my account');
    await tap(tester, 'Continue');
    await answer(tester, 'right');
    expect(server.request, isNull);
    await answer(tester, '000000');
    expect(
      find.text('That code did not work. Enter the current one.'),
      findsOneWidget,
    );
    await answer(tester, '123456');
    expect(server.bodies.last['password'], 'right');
    expect(server.request, isNotNull);
    expect(find.text('Cancel the deletion'), findsOneWidget);
  });

  testWidgets('an account without a password confirms with its provider', (
    tester,
  ) async {
    server.methods = {'hasPassword': false, 'google': false, 'apple': true};
    await open(tester);
    await tap(tester, 'Delete my account');
    await tap(tester, 'Continue');
    expect(gateway.asked, ['apple']);
    expect(server.bodies.single, {
      'ssoProvider': 'apple',
      'ssoIdToken': 'apple-proof',
      'totpToken': '',
    });
    expect(find.text('Cancel the deletion'), findsOneWidget);
  });

  testWidgets('closing the confirmation sends nothing', (tester) async {
    await open(tester);
    await tap(tester, 'Delete my account');
    await tap(tester, 'Keep my account');
    expect(server.calls.where((c) => c.startsWith('POST')), isEmpty);
    expect(find.text('Delete my account'), findsOneWidget);
  });

  testWidgets('points must be given up before the button works', (
    tester,
  ) async {
    server.forfeits = {'azmPoints': '120'};
    await open(tester);
    ElevatedButton button() =>
        tester.widget(find.widgetWithText(ElevatedButton, 'Delete my account'));
    expect(button().onPressed, isNull);
    await tap(tester, 'I will lose 120 points. They cannot be paid out.');
    expect(button().onPressed, isNotNull);
    await tap(tester, 'Delete my account');
    await tap(tester, 'Continue');
    await answer(tester, 'right');
    expect(server.bodies.single['acknowledgeForfeit'], isTrue);
  });

  testWidgets('a request whose answer was lost is found again', (tester) async {
    server.loseAnswer = true;
    await open(tester);
    await tap(tester, 'Delete my account');
    await tap(tester, 'Continue');
    await answer(tester, 'right');
    expect(find.text('Cancel the deletion'), findsOneWidget);
    expect(server.bodies, hasLength(1));
  });

  testWidgets('no date is promised while requests are only recorded', (
    tester,
  ) async {
    server
      ..erasureActive = false
      ..request = _Server.pending();
    await open(tester);
    expect(find.text('Your request is recorded'), findsOneWidget);
    expect(find.textContaining('Nothing is deleted yet'), findsOneWidget);
    expect(find.textContaining('January 2027'), findsNothing);
  });

  testWidgets('shows what it waits for, and cancels', (tester) async {
    server
      ..blockers = [
        {'code': 'WALLET_BALANCE', 'message': 'Your wallet holds money.'},
      ]
      ..forfeits = {'azmPoints': '5'}
      ..request = _Server.pending(
        blockers: [
          {'code': 'OPEN_ORDERS', 'message': 'An old order.'},
          {'code': 'FORFEIT_INCREASED', 'message': 'You earned more points.'},
        ],
      );
    await open(tester);
    expect(find.text('Your wallet holds money.'), findsOneWidget);
    expect(
      find.text('An old order.'),
      findsNothing,
      reason: 'the live list says it is finished',
    );
    await tap(tester, 'Agree to lose 5 points');
    expect(server.calls, contains('POST $_path/acknowledge-forfeit'));
    expect(find.text('Agree to lose 5 points'), findsNothing);

    await tap(tester, 'Cancel the deletion');
    expect(server.calls, contains('POST $_path/cancel'));
    expect(find.text('Your account deletion was cancelled.'), findsOneWidget);
    expect(find.text('Cancel the deletion'), findsNothing);
  });

  testWidgets('a refused cancel keeps the request on screen', (tester) async {
    server.request = _Server.pending();
    await open(tester);
    server.offline = true;
    await tap(tester, 'Cancel the deletion');
    expect(find.text('Your account deletion was cancelled.'), findsNothing);
    server.offline = false;
    await tap(tester, 'Try again');
    expect(find.text('Cancel the deletion'), findsOneWidget);
  });

  testWidgets('large text fits', (tester) async {
    server.forfeits = {'azmPoints': '120', 'discountCredit': '5'};
    await open(tester, textScale: 2);
    expect(tester.takeException(), isNull);
  });
}
