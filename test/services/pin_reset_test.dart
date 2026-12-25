// The requests a new PIN makes, and the link that starts one.
import 'dart:convert';

import 'package:azaman/router/deep_link.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/services/app_unlock_gateway.dart';
import 'package:azaman/services/pin_reset.dart';
import 'package:azaman/services/sso_service.dart' show SsoProvider;
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

final _secret = 'aB3_-' * 8 + 'xyz';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late List<http.Request> sent;
  late http.Response answer;

  setUp(() {
    FlutterSecureStorage.setMockInitialValues({'auth_token': 'mine'});
    sent = [];
    answer = http.Response('{"success":true}', 200);
  });

  PinReset reset() => PinReset(
    ApiClient(
      client: MockClient((request) async {
        sent.add(request);
        return answer;
      }),
    ),
  );
  Map<String, dynamic> body() =>
      jsonDecode(sent.last.body) as Map<String, dynamic>;

  test('what the server can do is its own answer, never a guess', () async {
    answer = http.Response('{"email":false,"google":true,"apple":false}', 200);
    final ways = await reset().ways();
    expect((ways.email, ways.google, ways.apple), (false, true, false));
    answer = http.Response('{"message":"Not found"}', 404);
    expect((await reset().ways()).any, isFalse);
    answer = http.Response('{"message":"Down"}', 503);
    await expectLater(reset().ways(), throwsA(isA<ApiException>()));
  });

  test('a link proves itself, without the session', () async {
    await reset().confirm(PinResetProof.link(_secret), newPin: '4826');
    expect(sent.single.url.path, endsWith('/auth/pin-reset/confirm'));
    expect(sent.single.headers['Authorization'], isNull);
    expect(body(), {'token': _secret, 'newPin': '4826'});
  });

  test('Google proves the account that is signed in', () async {
    await reset().confirm(
      const PinResetProof.provider(SsoProvider.google, 'fresh'),
      newPin: '4826',
      authenticatorCode: '123456',
    );
    expect(sent.single.url.path, endsWith('/security/pin/reset'));
    expect(sent.single.headers['Authorization'], 'Bearer mine');
    expect(body(), {
      'provider': 'google',
      'idToken': 'fresh',
      'newPin': '4826',
      'totpToken': '123456',
    });
  });

  test('a server without email is said in plain words', () {
    final words = pinResetWords(
      ApiException(
        message: 'x',
        statusCode: 503,
        code: 'RESET_CHANNEL_UNAVAILABLE',
      ),
    );
    expect(words, startsWith('Azaman cannot send emails right now.'));
  });

  test('capabilities carry the ways, and an older server has none', () {
    expect(AppUnlockCapabilities.fromJson(const {}).forgotPin, isNull);
    final ways = AppUnlockCapabilities.fromJson(const {
      'forgotPin': {'email': false, 'google': true, 'apple': false},
    }).forgotPin!;
    expect((ways.email, ways.google, ways.apple), (false, true, false));
  });

  test('azaman://reset-pin keeps the secret for the router to take', () {
    for (final link in ['azaman://reset-pin', 'azaman://reset-pin/']) {
      expect(
        azamanDeepLinkToLocation(Uri.parse('$link#$_secret')),
        '/reset-pin#$_secret',
      );
    }
    expect(
      azamanDeepLinkToLocation(Uri.parse('azaman://susu/invite/x#$_secret')),
      '/susu/invite/x',
    );
  });
}
