// Many pages each hold their own ApiClient. They share one connection, and a
// sign-in that has run out is renewed once for all of them: the first refresh
// ends the old refresh token, so a second one would sign the person out.

import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:azaman/services/api_client.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Map<String, String> oldSession() {
    final stored = {'auth_token': 'old', 'refresh_token': 'r1'};
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.it_nomads.com/flutter_secure_storage'),
          (call) async {
            final key = call.arguments['key'] as String?;
            if (call.method == 'read') return stored[key];
            if (call.method == 'write') {
              stored[key!] = call.arguments['value'] as String;
            }
            if (call.method == 'delete') stored.remove(key);
            return null;
          },
        );
    return stored;
  }

  for (final stillOrdinary in [true, false]) {
    test(
      'a refreshed token retries only a current ordinary search (ordinary $stillOrdinary)',
      () async {
        final stored = oldSession();
        var allowed = true;
        final sent = <String?>[];
        final client = ApiClient(
          client: MockClient((request) async {
            if (request.url.path.endsWith('/auth/refresh')) {
              allowed = stillOrdinary;
              return http.Response(
                jsonEncode({'accessToken': 'new', 'refreshToken': 'r2'}),
                200,
              );
            }
            expect(request.url.path, endsWith('/messages/search'));
            sent.add(request.headers['Authorization']);
            return sent.length == 1
                ? http.Response(jsonEncode({'code': 'TOKEN_EXPIRED'}), 401)
                : http.Response('{}', 200);
          }),
        );
        final result = client.postWhileCurrent('/messages/search', {
          'query': 'earlier',
          'conversationId': 'f1',
          'context': 'direct',
        }, stillWanted: () => allowed);
        if (stillOrdinary) {
          expect((await result).statusCode, 200);
        } else {
          await expectLater(result, throwsStateError);
        }
        expect(stored['auth_token'], 'new');
        expect(sent, ['Bearer old', if (stillOrdinary) 'Bearer new']);
      },
    );
  }

  test('two pages that meet an expired sign-in refresh it once', () async {
    final stored = oldSession();
    var refreshes = 0;
    final line = MockClient((request) async {
      if (request.url.path.endsWith('/auth/refresh')) {
        refreshes++;
        await Future<void>.delayed(const Duration(milliseconds: 20));
        return http.Response(
          jsonEncode({'accessToken': 'new', 'refreshToken': 'r2'}),
          200,
        );
      }
      return request.headers['Authorization'] == 'Bearer new'
          ? http.Response('{}', 200)
          : http.Response(jsonEncode({'code': 'TOKEN_EXPIRED'}), 401);
    });

    final answers = await Future.wait([
      ApiClient(client: line).get('/one'),
      ApiClient(client: line).get('/two'),
      ApiClient(client: line).get('/three'),
    ]);

    expect(answers.map((a) => a.statusCode), everyElement(200));
    expect(refreshes, 1);
    expect(stored['refresh_token'], 'r2');
  });
}
