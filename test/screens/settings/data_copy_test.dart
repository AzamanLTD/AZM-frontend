// The copy of a person's data is kept only when it arrived whole.

import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:azaman/screens/settings/data_copy_screen.dart';
import 'package:azaman/screens/settings/security/security_facts.dart';
import 'package:azaman/services/api_client.dart';

void main() {
  late List<Uint8List> kept;

  Future<void> pump(
    WidgetTester tester,
    http.Response Function(String path) answer,
  ) async {
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
    kept = [];
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          securityApiClientProvider.overrideWithValue(
            ApiClient(client: MockClient((r) async => answer(r.url.path))),
          ),
          keepFileProvider.overrideWithValue((bytes) async {
            kept.add(bytes);
            return true;
          }),
        ],
        child: const MaterialApp(home: DataCopyScreen()),
      ),
    );
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('data-copy-get')));
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  testWidgets('hands over the whole file', (tester) async {
    await pump(
      tester,
      (_) => http.Response.bytes(
        utf8.encode('{"messages":["Ɛte sɛn"],"complete":true}'),
        200,
      ),
    );
    expect(utf8.decode(kept.single), contains('Ɛte sɛn'));
    expect(find.text('Save the file'), findsOneWidget);
  });

  testWidgets('a file that broke off is not kept', (tester) async {
    await pump(tester, (_) => http.Response('{"messages":["a"', 200));
    expect(kept, isEmpty);
    expect(find.textContaining('did not arrive whole'), findsOneWidget);
    expect(find.byKey(const ValueKey('data-copy-get')), findsOneWidget);
  });

  testWidgets('an older server gives the shorter copy, as what it is', (
    tester,
  ) async {
    await pump(
      tester,
      (path) => path.endsWith('/file')
          ? http.Response('{"message":"Not found"}', 404)
          : http.Response(
              jsonEncode({
                'data': {
                  'contacts': [1, 2],
                },
              }),
              200,
            ),
    );
    expect(kept, isEmpty);
    expect(find.text('Contacts'), findsOneWidget);
    expect(find.text('2'), findsOneWidget);
    expect(find.text('Copy as text'), findsOneWidget);
  });

  testWidgets('says when one is already being made', (tester) async {
    await pump(
      tester,
      (_) => http.Response('{"code":"EXPORT_RUNNING","message":"Wait"}', 429),
    );
    expect(find.textContaining('already being made'), findsOneWidget);
  });
}
