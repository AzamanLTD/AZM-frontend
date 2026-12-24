// The three requests a password reset makes, and the secret of a reset link.
import 'dart:convert';

import 'package:azaman/router/deep_link.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/services/password_reset.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

final _secret = 'aB3_-' * 8 + 'xyz';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late List<http.Request> sent;
  PasswordReset reset(int status, Map<String, dynamic> body) => PasswordReset(
    ApiClient(
      client: MockClient((request) async {
        sent.add(request);
        return http.Response(jsonEncode(body), status);
      }),
    ),
  );
  Map<String, dynamic> lastBody() =>
      jsonDecode(sent.last.body) as Map<String, dynamic>;

  setUp(() => sent = []);

  test('offers only what the server says it can send', () async {
    expect(await reset(200, {'email': true, 'text': false}).options(), (
      email: true,
      text: false,
    ));
    expect(sent.single.url.path, endsWith('/auth/password-reset/options'));
    expect(sent.single.url.queryParameters, {'place': 'app'});
  });

  test('a server without the route can send neither', () async {
    expect(await reset(404, {'message': 'Not found'}).options(), (
      email: false,
      text: false,
    ));
  });

  test('a server that fails is a failure, not "nothing to send"', () async {
    await expectLater(
      reset(500, {'message': 'Down'}).options(),
      throwsA(isA<ApiException>()),
    );
  });

  test('asks by email or by text for the app, signed in or not', () async {
    final byEmail = await reset(200, {
      'message': 'If there is an account, a link is on its way.',
    }).askByEmail('person@example.com');
    expect(byEmail.message, 'If there is an account, a link is on its way.');
    expect(byEmail.requestId, isNull);
    expect(lastBody(), {
      'channel': 'email',
      'email': 'person@example.com',
      'place': 'app',
    });
    expect(sent.last.headers.keys, isNot(contains('Authorization')));

    final byText = await reset(200, {
      'message': 'Sent',
      'requestId': 'r-1',
    }).askByText('0200000000');
    expect(byText.requestId, 'r-1');
    expect(lastBody(), {
      'channel': 'text',
      'phoneNumber': '0200000000',
      'place': 'app',
    });
  });

  test('a link gives its secret, a text its request and code', () async {
    await reset(200, {'success': true}).confirm(
      ResetProof.link(_secret),
      newPassword: 'a new password',
      code: 'ignored',
    );
    expect(lastBody(), {'token': _secret, 'newPassword': 'a new password'});

    await reset(200, {'success': true}).confirm(
      const ResetProof.text('r-1'),
      newPassword: 'a new password',
      code: '482913',
      authenticatorCode: 'K7M2Q-9XR4T',
    );
    expect(lastBody(), {
      'requestId': 'r-1',
      'code': '482913',
      'newPassword': 'a new password',
      'totpToken': 'K7M2Q-9XR4T',
    });
  });

  test('only a whole secret after the # is one', () {
    expect(_secret.length, 43);
    Uri link(String after) =>
        Uri.parse('https://azaman.tech/reset-password$after');
    expect(passwordResetSecretIn(link('#$_secret')), _secret);
    expect(passwordResetSecretIn(link('')), isNull);
    expect(passwordResetSecretIn(link('#short')), isNull);
    expect(passwordResetSecretIn(link('?token=$_secret')), isNull);
    expect(passwordResetSecretIn(link('#${_secret}x')), isNull);
  });

  test('the azaman:// form keeps the secret; other links lose the #', () {
    for (final link in [
      'azaman://reset-password',
      'azaman://reset-password/',
    ]) {
      expect(
        azamanDeepLinkToLocation(Uri.parse('$link#$_secret')),
        '/reset-password#$_secret',
        reason: link,
      );
    }
    expect(
      azamanDeepLinkToLocation(Uri.parse('azaman://trade/t-9#part')),
      '/trade/t-9',
    );
  });
}
