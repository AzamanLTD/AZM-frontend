// The password of today is checked before a new one is asked for, one step at
// a time, and this phone stays signed in when the change has ended the rest.
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:azaman/screens/change_password_screen.dart';
import 'package:azaman/screens/settings/security/security_facts.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/services/socket_service.dart';
import 'package:azaman/widgets/security/step_words.dart';

import '../../support/chat_server_fake.dart';

typedef _Answer = (int, Map<String, Object?>);

void main() {
  late List<(String, Map<String, dynamic>)> sent;
  late _Answer check;
  late _Answer change;

  setUp(() {
    useSecureStorage({'auth_token': 'old', 'refresh_token': 'r1'});
    sent = [];
    check = (200, {'success': true});
    change = (
      200,
      {'success': true, 'accessToken': 'new', 'refreshToken': 'r2'},
    );
  });

  Finder box(String name) => find.byKey(ValueKey('change-password-$name'));

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  Future<void> show(WidgetTester tester, {double text = 1}) async {
    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final api = ApiClient(
      client: MockClient((request) async {
        final path = request.url.path;
        if (request.method != 'POST') return http.Response('{}', 200);
        sent.add((
          path.split('/security').last,
          jsonDecode(request.body) as Map<String, dynamic>,
        ));
        final (status, body) = path.endsWith('/verify') ? check : change;
        return http.Response(jsonEncode(body), status);
      }),
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [securityApiClientProvider.overrideWithValue(api)],
        child: MaterialApp(
          home: MediaQuery(
            data: MediaQueryData(
              size: const Size(360, 640),
              textScaler: TextScaler.linear(text),
              disableAnimations: true,
            ),
            child: const ChangePasswordScreen(),
          ),
        ),
      ),
    );
    await settle(tester);
  }

  Future<void> press(WidgetTester tester, String name) async {
    await tester.ensureVisible(box(name));
    await tester.pump();
    await tester.tap(box(name));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
  }

  Future<void> passCheck(WidgetTester tester) async {
    await tester.enterText(box('current'), 'the old one');
    await press(tester, 'check');
    await tester.pump(StepTick.sayRight);
    await settle(tester);
  }

  Future<void> typeNew(WidgetTester tester, String a, [String? b]) async {
    await tester.enterText(box('new'), a);
    await tester.enterText(box('again'), b ?? a);
    await press(tester, 'save');
    await settle(tester);
  }

  testWidgets('one step at a time, and this phone stays signed in', (
    tester,
  ) async {
    await show(tester);
    expect(find.byType(TextField), findsOneWidget);
    expect(box('new'), findsNothing);

    await tester.enterText(box('current'), 'the old one');
    await press(tester, 'check');
    expect(sent.single.$1, '/password/verify');
    expect(sent.single.$2, {'currentPassword': 'the old one'});
    expect(find.text('Password is correct'), findsOneWidget);
    expect(find.byType(TextField), findsNothing);

    await tester.pump(StepTick.sayRight);
    await settle(tester);
    expect(box('current'), findsNothing);
    await typeNew(tester, 'a brand new one');
    expect(sent.last.$1, '/change-password');
    expect(sent.last.$2, {
      'currentPassword': 'the old one',
      'newPassword': 'a brand new one',
    });
    expect(find.text('Your password is changed'), findsOneWidget);
    const storage = FlutterSecureStorage();
    expect(await storage.read(key: 'auth_token'), 'new');
    expect(await storage.read(key: 'refresh_token'), 'r2');
    SocketService.instance.disconnect();
    await tester.pump(const Duration(seconds: 30));
  });

  testWidgets('a wrong password goes no further', (tester) async {
    check = (400, {'code': 'PASSWORD_INCORRECT', 'message': 'No.'});
    await show(tester);
    await press(tester, 'check');
    expect(find.text('Enter your current password.'), findsOneWidget);
    expect(sent, isEmpty);

    await tester.enterText(box('current'), 'a guess');
    await press(tester, 'check');
    expect(find.text('That is not your current password.'), findsOneWidget);
    expect(find.text('Password is correct'), findsNothing);
    expect(
      tester.widget<TextField>(find.byType(TextField)).controller!.text,
      '',
    );
  });

  testWidgets('too many tries is said, and nothing moves', (tester) async {
    check = (429, {'message': 'Too many wrong tries. Try again later.'});
    await show(tester);
    await tester.enterText(box('current'), 'a guess');
    await press(tester, 'check');
    expect(box('current'), findsOneWidget);
    expect(box('new'), findsNothing);
    expect(find.byKey(const ValueKey('change-password-error')), findsOneWidget);
  });

  testWidgets('a server without the check never has it claimed', (
    tester,
  ) async {
    check = (404, {'message': 'Route not found'});
    await show(tester);
    await tester.enterText(box('current'), 'the old one');
    await press(tester, 'check');
    expect(find.text('Password is correct'), findsNothing);
    expect(box('new'), findsOneWidget);
  });

  testWidgets('the new one is checked here before it is sent', (tester) async {
    await show(tester);
    await passCheck(tester);
    await typeNew(tester, 'short');
    expect(find.text('Use at least 8 characters.'), findsOneWidget);
    await typeNew(tester, 'the old one');
    expect(
      find.text('That is the password you have now. Choose another one.'),
      findsOneWidget,
    );
    await typeNew(tester, 'a brand new one', 'a brand new two');
    expect(find.text('Those two are not the same.'), findsOneWidget);
    expect(sent, hasLength(1));
  });

  testWidgets('a password refused at the end goes back to the first step', (
    tester,
  ) async {
    change = (400, {'code': 'PASSWORD_INCORRECT', 'message': 'No.'});
    await show(tester);
    await passCheck(tester);
    await typeNew(tester, 'a brand new one');
    expect(
      find.text('That is not your current password. Nothing was changed.'),
      findsOneWidget,
    );
    expect(box('current'), findsOneWidget);
    expect(find.text('Your password is changed'), findsNothing);
  });

  testWidgets('a fault at the end keeps what was typed', (tester) async {
    change = (500, {'message': 'boom'});
    await show(tester);
    await passCheck(tester);
    await typeNew(tester, 'a brand new one');
    expect(find.text('Your password is changed'), findsNothing);
    expect(
      tester.widget<TextField>(find.byType(TextField).first).controller!.text,
      'a brand new one',
    );
  });

  testWidgets('fits a small phone with large text', (tester) async {
    await show(tester, text: 2);
    expect(tester.takeException(), isNull);
    await passCheck(tester);
    expect(tester.takeException(), isNull);
  });
}
