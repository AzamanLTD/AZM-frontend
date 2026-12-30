// What every test of a page where a business runs itself needs: a server that
// writes down what was said to it, a phone to show the page on, and hands.

import 'dart:convert';

import 'package:azaman/services/api_client.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'secure_storage_stub.dart';

typedef Json = Map<String, dynamic>;
typedef Answer = (int, Json);

/// One thing the app asked the server to do.
typedef Said = ({String method, String path, Json body});

abstract class BusinessServer {
  BusinessServer({this.rights = const ['*'], this.owner = true});

  final bool owner;
  final List<String> rights;
  String get kind;
  final said = <Said>[];
  Map<String, String> lastWriteQuery = const {};

  /// More about the business itself, as /business/me sends it.
  Json get facts => const {};

  /// Refuses the next act with (status, code, message).
  (int, String, String)? refuse;

  Said get last => said.last;

  /// What a read answers; [path] is what follows /business-os, or the whole
  /// path after /api where a door stands outside it.
  Answer read(String path, Map<String, String> query);

  /// What an act answers.
  Answer act(String method, String path, Json body);

  late final client = ApiClient(client: MockClient(_answer));

  Future<http.Response> _answer(http.Request r) async {
    final (status, body) = _decide(r);
    return http.Response.bytes(
      utf8.encode(jsonEncode(body)),
      status,
      headers: {'content-type': 'application/json'},
    );
  }

  Answer _decide(http.Request r) {
    if (r.url.path.endsWith('/business/me')) {
      return (
        200,
        {
          'success': true,
          'business': {'businessName': 'Ours', 'category': kind, ...facts},
          'access': {'isOwner': owner, 'permissions': rights},
        },
      );
    }
    final path = r.url.path.contains('/business-os')
        ? r.url.path.split('/business-os').last
        : r.url.path.replaceFirst(RegExp('^.*?/api(?=/)'), '');
    if (r.method == 'GET') return read(path, r.url.queryParameters);
    final body = r.body.isEmpty
        ? <String, dynamic>{}
        : jsonDecode(r.body) as Json;
    lastWriteQuery = r.url.queryParameters;
    said.add((method: r.method, path: path, body: body));
    if (refuse case final no?) {
      refuse = null;
      return (no.$1, {'success': false, 'code': no.$2, 'message': no.$3});
    }
    return act(r.method, path, body);
  }
}

Finder byKey(String key) => find.byKey(ValueKey(key));

Future<void> settle(WidgetTester tester) async {
  for (var i = 0; i < 8; i++) {
    await tester.pump(const Duration(milliseconds: 200));
  }
}

Future<void> tapKey(WidgetTester tester, String key) async {
  await tester.ensureVisible(byKey(key).last);
  await tester.pump();
  await tester.tap(byKey(key).last);
  await settle(tester);
}

Future<void> typeIn(WidgetTester tester, String key, String text) async {
  await tester.enterText(byKey(key), text);
  await tester.pump();
}

Future<void> showPage(
  WidgetTester tester,
  BusinessServer server,
  Widget page, {
  double text = 1,
  Size size = const Size(390, 844),
  List<Override> more = const [],
}) async {
  stubSecureStorage(token: 'signed-in');
  SharedPreferences.setMockInitialValues({});
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [apiClientProvider.overrideWithValue(server.client), ...more],
      child: MaterialApp(
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: TextScaler.linear(text)),
          child: child!,
        ),
        home: page,
      ),
    ),
  );
  await settle(tester);
}
