// An account made with Google or Apple picks its username here, and anybody
// changes theirs; only the server's yes closes the question.
import 'dart:async';
import 'dart:convert';

import 'package:azaman/models/user_model.dart';
import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/screens/settings/contact_details.dart';
import 'package:azaman/screens/settings/your_account_screen.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/utils/new_handle_rules.dart';
import 'package:azaman/widgets/username_form.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../../support/chat_server_fake.dart' show SignedInMember;

class _Server extends ApiClient {
  final asked = <Object?>[];
  final checked = <String>[];
  String? mayChangeFrom;
  Completer<http.Response>? pendingCheck;
  bool confirm = true;

  @override
  Future<http.Response> get(
    String endpoint, {
    Map<String, String>? headers,
    bool requireAuth = true,
  }) async {
    if (endpoint == '/users/handle') {
      return http.Response(
        jsonEncode({'success': true, 'mayChangeFrom': mayChangeFrom}),
        200,
      );
    }
    final name = Uri.parse(endpoint).queryParameters['handle']!;
    checked.add(name);
    if (pendingCheck != null) return pendingCheck!.future;
    if (name == 'support') {
      return http.Response(
        jsonEncode({
          'status': 'INVALID',
          'message': 'That username is reserved.',
        }),
        200,
      );
    }
    return http.Response(
      jsonEncode(
        name == 'ama_o'
            ? {
                'status': 'TAKEN',
                'suggestions': ['ama_gh', 'ama2', 'Ama_2'],
              }
            : {'status': 'AVAILABLE'},
      ),
      200,
    );
  }

  @override
  Future<http.Response> put(
    String endpoint,
    Map<String, dynamic> body, {
    Map<String, String>? headers,
    bool requireAuth = true,
    String? idempotencyKey,
  }) async {
    expect(endpoint, '/users/handle');
    asked.add(body['handle']);
    if (body['handle'] == 'ama_o') {
      throw ApiException(
        message: 'Somebody has that username. Choose a different one.',
        statusCode: 409,
        code: 'HANDLE_TAKEN',
        body: {
          'suggestions': ['ama_gh', 'ama2', 'Ama_2'],
        },
      );
    }
    return http.Response(
      jsonEncode({'success': confirm, 'username': body['handle']}),
      200,
    );
  }
}

void main() {
  late _Server server;

  Future<void> open(WidgetTester tester, String username) async {
    SharedPreferences.setMockInitialValues({});
    server = _Server();
    tester.view
      ..physicalSize = const Size(390, 844)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          apiClientProvider.overrideWithValue(server),
          authProvider.overrideWith((ref) => SignedInMember()),
          currentUserProvider.overrideWith(
            (ref) => Stream.value(
              User(
                id: '7',
                username: username,
                email: 'a@example.com',
                token: 't',
                role: 'USER',
                azamanId: 'AZM-000123456',
              ),
            ),
          ),
          contactDetailsProvider.overrideWith(
            (ref) async => const ContactDetails(),
          ),
        ],
        child: const MaterialApp(home: YourAccountScreen()),
      ),
    );
    await tester.pump(const Duration(milliseconds: 100));
  }

  Future<void> press(WidgetTester tester, Finder f) async {
    await tester.ensureVisible(f);
    await tester.tap(f);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 700));
  }

  final row = find.byKey(const ValueKey('choose-username'));
  final field = find.byKey(const ValueKey('username-field'));
  final save = find.byKey(const ValueKey('username-save'));

  testWidgets('a username nobody chose is never shown, only asked about', (
    tester,
  ) async {
    await open(tester, 'member_3f9a01b2c4d5');
    expect(find.textContaining('member_'), findsNothing);
    expect(find.text('Azaman ID: AZM-000-123-456'), findsOneWidget);
    await press(tester, row);

    await tester.enterText(field, 'a b');
    await press(tester, save);
    expect(find.text('No spaces, but underscores work.'), findsOneWidget);
    expect(server.asked, isEmpty);

    // Taken: the reason, and free ones to pick with a tap.
    await tester.enterText(field, '@Ama_O');
    await press(tester, save);
    expect(server.asked, ['ama_o']);
    expect(field, findsOneWidget);
    await press(tester, find.text('@ama_gh'));
    await press(tester, save);
    expect(server.asked, ['ama_o', 'ama_gh']);
    expect(field, findsNothing);
  });

  testWidgets('whether a username is free is said while it is typed', (
    tester,
  ) async {
    await open(tester, 'member_3f9a01b2c4d5');
    await press(tester, row);
    await tester.enterText(field, 'am');
    await tester.enterText(field, 'ama_o');
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump();
    expect(server.checked, ['ama_o']);
    expect(find.text('Somebody has that username.'), findsOneWidget);
    await tester.tap(find.text('@ama_2'));
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump();
    expect(find.text('@ama_2 is free.'), findsOneWidget);
    expect(server.asked, isEmpty);
  });

  testWidgets('invalid new handles never reach either endpoint', (
    tester,
  ) async {
    await open(tester, 'member_3f9a01b2c4d5');
    await press(tester, row);
    expect(find.text(NewHandleRules.help), findsOneWidget);
    for (final raw in [
      'kofi',
      '_kofi',
      '2kofi',
      '@@kofi_gh',
      'a' * 25,
      'kofi.o',
      'ama@example.com',
    ]) {
      await tester.enterText(field, raw);
      await tester.pump(const Duration(milliseconds: 500));
      await press(tester, save);
      expect(
        find.text(NewHandleRules.problem(NewHandleRules.normalise(raw))!),
        findsOneWidget,
      );
    }
    expect(server.checked, isEmpty);
    expect(server.asked, isEmpty);
  });

  testWidgets(
    'server decides reserved names and negative acknowledgements keep the field open',
    (tester) async {
      await open(tester, 'member_3f9a01b2c4d5');
      await press(tester, row);
      await tester.enterText(field, ' @Support ');
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump();
      expect(server.checked, ['support']);
      expect(find.text('That username is reserved.'), findsOneWidget);
      server.confirm = false;
      await tester.enterText(field, '@New_Name');
      await press(tester, save);
      expect(server.asked, ['new_name']);
      expect(field, findsOneWidget);
    },
  );

  testWidgets('a late availability reply cannot overwrite a failed claim', (
    tester,
  ) async {
    await open(tester, 'member_3f9a01b2c4d5');
    await press(tester, row);
    final pending = server.pendingCheck = Completer<http.Response>();
    await tester.enterText(field, 'Ama_o');
    await tester.pump(const Duration(milliseconds: 500));
    expect(server.checked, ['ama_o']);
    await press(tester, save);
    pending.complete(http.Response('{"status":"AVAILABLE"}', 200));
    await tester.pump();
    expect(find.text('@ama_o is free.'), findsNothing);
    expect(find.text('@ama_gh'), findsOneWidget);
    expect(find.text('@ama2'), findsNothing);
  });

  test('boundary lengths and suggestions match new claims only', () {
    expect(NewHandleRules.problem('a' * 5), isNull);
    expect(NewHandleRules.problem('a' * 24), isNull);
    expect(
      NewHandleRules.problem(NewHandleRules.normalise('Kwame')),
      isNotNull,
    );
    expect(
      NewHandleRules.suggestions([
        null,
        'kofi',
        '12345',
        'KoFi_1',
        '@kofi_1',
        'Other_1',
        'sarah',
        'fourth',
      ]),
      ['kofi_1', 'other_1', 'sarah'],
    );
  });

  final change = find.byKey(const ValueKey('change-username'));

  testWidgets('a chosen username is shown, and can be changed', (tester) async {
    await open(tester, 'kofi');
    expect(find.text('@kofi'), findsOneWidget);
    expect(row, findsNothing);
    await press(tester, change);
    expect(find.text('Change your username'), findsOneWidget);
    await tester.enterText(field, 'kofi_gh');
    await press(tester, save);
    expect(server.asked, ['kofi_gh']);
    expect(field, findsNothing);
  });

  testWidgets('changed lately: the day is said before anything is typed', (
    tester,
  ) async {
    await open(tester, 'kofi');
    server.mayChangeFrom = '2027-01-25T12:00:00.000Z';
    await press(tester, change);
    expect(find.textContaining('again on 25 January'), findsOneWidget);
    expect(field, findsNothing);
  });

  test('a username to begin with, from the name', () {
    expect(usernameFromName('Ama Serwaa Owusu'), 'ama_serwaa');
    expect(usernameFromName('  Kofi '), '');
    expect(usernameFromName('  Kofii '), 'kofii');
    expect(usernameFromName('ama@example.com'), '');
    expect(usernameFromName('7 Ama'), '');
    expect(usernameFromName('Ọ'), '');
    expect(usernameFromName(null), '');
  });
}
