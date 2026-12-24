// Signing in with the PIN: what goes over the wire, what this phone keeps, and
// when it forgets.
import 'dart:convert';

import 'package:azaman/config.dart';
import 'package:azaman/models/user_model.dart';
import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/router/deep_link.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/services/app_unlock_gateway.dart';
import 'package:azaman/services/known_phone.dart';
import 'package:azaman/services/pin_sign_in.dart';
import 'package:azaman/services/sign_in_answer.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

const _storage = FlutterSecureStorage();

User _user({String id = 'u1', String? name = 'Efua Mensah', String? picture}) =>
    User(
      id: id,
      username: 'efua',
      displayName: name,
      email: 'efua@example.com',
      token: 't',
      role: 'USER',
      profilePictureUrl: picture,
    );

Map<String, dynamic> _answer({String id = 'u1', String? deviceToken}) => {
  'success': true,
  'token': 'access',
  'refreshToken': 'refresh',
  'user': {
    'id': id,
    'username': 'efua',
    'displayName': 'Efua Mensah',
    'email': 'efua@example.com',
    'role': 'USER',
  },
  'deviceToken': ?deviceToken,
};

/// Answers each call in turn and keeps what was sent.
class _Wire {
  final sent = <(String, Map<String, dynamic>)>[];
  final answers = <(int, Map<String, dynamic>)>[];

  late final api = ApiClient(
    client: MockClient((request) async {
      sent.add((
        request.url.path,
        jsonDecode(request.body) as Map<String, dynamic>,
      ));
      expect(request.headers['Authorization'], isNull);
      final (status, body) = answers.removeAt(0);
      return http.Response(jsonEncode(body), status);
    }),
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late _Wire wire;
  late KnownPhones phones;
  late List<String> opened;
  late AuthStatus outcome;
  late PinSignIn service;

  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
    wire = _Wire();
    phones = KnownPhones();
    opened = [];
    outcome = AuthStatus.authenticated;
    service = PinSignIn(wire.api, phones, (user) async {
      opened.add(user.id);
      return outcome;
    });
  });

  group('what this phone keeps', () {
    test('the secret of a sign-in, with a name and picture to greet by; and it '
        'survives a sign-out', () async {
      await phones.signedIn(_user(picture: 'https://x.test/p.jpg'), 'secret-1');
      await ApiClient().clearAuthData();
      final kept = (await KnownPhones().load())!;
      expect(
        (kept.userId, kept.secret, kept.name, kept.username, kept.picture),
        ('u1', 'secret-1', 'Efua Mensah', 'efua', 'https://x.test/p.jpg'),
      );
      expect(kept.email, 'efua@example.com');
    });

    test('nothing without a secret from the server', () async {
      await phones.signedIn(_user(), null);
      expect(phones.current, isNull);
      expect(await _storage.read(key: 'known_phone'), isNull);
    });

    test('the same account without a new secret stays known, with its newest '
        'name', () async {
      await phones.signedIn(_user(), 'secret-1');
      await phones.signedIn(_user(name: 'Efua Boateng'), null);
      final kept = (await KnownPhones().load())!;
      expect((kept.secret, kept.name), ('secret-1', 'Efua Boateng'));
    });

    test('another account ends it', () async {
      await phones.signedIn(_user(), 'secret-1');
      await phones.signedIn(_user(id: 'u2'), null);
      expect(phones.current, isNull);
      expect(await KnownPhones().load(), isNull);
    });

    test('a refreshed profile of another account changes nothing', () async {
      await phones.signedIn(_user(), 'secret-1');
      await phones.follow(_user(id: 'u2', name: 'Kofi'));
      expect(phones.current!.name, 'Efua Mensah');
    });

    test('a demo never writes it', () async {
      AppConfig.enableDemoMode();
      addTearDown(AppConfig.leaveDemoMode);
      await phones.signedIn(_user(), 'secret-1');
      expect(phones.current, isNull);
    });

    test('something else in its place is no account', () async {
      for (final junk in ['{', '[]', '{"userId":"u1"}', '{"secret":"s"}']) {
        FlutterSecureStorage.setMockInitialValues({'known_phone': junk});
        expect(await KnownPhones().load(), isNull, reason: junk);
      }
    });
  });

  group('a known phone', () {
    setUp(() => phones.signedIn(_user(), 'secret-1'));

    test('its secret and the PIN open the session', () async {
      wire.answers.add((200, _answer()));
      await service.onKnownPhone(phones.current!, '4826');
      expect(wire.sent.single.$1, endsWith('/auth/pin-signin'));
      expect(wire.sent.single.$2, {'device': 'secret-1', 'pin': '4826'});
      expect(opened, ['u1']);
      expect(await _storage.read(key: 'auth_token'), 'access');
      expect(await _storage.read(key: 'refresh_token'), 'refresh');
      expect(phones.current!.secret, 'secret-1');
    });

    test('a wrong PIN opens nothing, keeps the phone and says how many tries '
        'are left', () async {
      wire.answers.add((
        401,
        {
          'code': 'PIN_INVALID',
          'message': 'That PIN is not right.',
          'attemptsLeft': 2,
        },
      ));
      Object? refusal;
      try {
        await service.onKnownPhone(phones.current!, '1111');
      } catch (e) {
        refusal = e;
      }
      expect(pinSignInWords(refusal!), 'That PIN is not right. 2 tries left.');
      expect(pinNoLongerOpens(refusal), isFalse);
      expect(phones.current, isNotNull);
      expect(opened, isEmpty);
      expect(await _storage.read(key: 'auth_token'), isNull);
    });

    for (final (status, code) in [
      (401, 'DEVICE_NOT_TRUSTED'),
      (403, 'FULL_SIGN_IN_REQUIRED'),
    ]) {
      test('$code ends PIN sign-in here', () async {
        wire.answers.add((status, {'code': code, 'message': 'Sign in fully.'}));
        await expectLater(
          service.onKnownPhone(phones.current!, '4826'),
          throwsA(predicate(pinNoLongerOpens)),
        );
        expect(await KnownPhones().load(), isNull);
      });
    }

    test('an answer without a token signs nobody in', () async {
      wire.answers.add((200, _answer()..remove('token')));
      await expectLater(
        service.onKnownPhone(phones.current!, '4826'),
        throwsA(isA<IncompleteSignIn>()),
      );
      expect(opened, isEmpty);
      expect(await _storage.read(key: 'auth_token'), isNull);
    });

    test('a profile that does not load is not a sign-in', () async {
      outcome = AuthStatus.unauthenticated;
      wire.answers.add((200, _answer()));
      await expectLater(
        service.onKnownPhone(phones.current!, '4826'),
        throwsA(isA<IncompleteSignIn>()),
      );
    });

    test('forgetting holds here even when the server cannot be told', () async {
      wire.answers.add((500, {}));
      await service.forget(phones.current!);
      expect(wire.sent.single.$1, endsWith('/auth/pin-signin/forget'));
      expect(wire.sent.single.$2, {'device': 'secret-1'});
      expect(await KnownPhones().load(), isNull);
    });
  });

  group('a new phone', () {
    Future<NewPhoneRequest> ask() {
      wire.answers.add((
        202,
        {'requestId': 'r1', 'codeLength': 8, 'minutes': 10, 'message': 'Look.'},
      ));
      return service.askForNewPhone('efua@example.com', '4826');
    }

    test(
      'the request is still there after a restart; the PIN is not kept',
      () async {
        final request = await ask();
        expect(wire.sent.single.$2, {
          'email': 'efua@example.com',
          'pin': '4826',
        });
        expect(request.said, 'Look.');
        final again = PinSignIn(
          wire.api,
          KnownPhones(),
          (_) async => AuthStatus.authenticated,
        );
        expect((await again.waiting())?.id, 'r1');
        expect('${await _storage.readAll()}', isNot(contains('4826')));
        expect(opened, isEmpty);
      },
    );

    test('one that is too old is gone', () async {
      FlutterSecureStorage.setMockInitialValues({
        'new_phone_request': jsonEncode({
          'id': 'r1',
          'until': DateTime.now()
              .subtract(const Duration(seconds: 1))
              .toIso8601String(),
        }),
      });
      expect(await service.waiting(), isNull);
      expect(await _storage.read(key: 'new_phone_request'), isNull);
    });

    test('the code signs in, and from then on the phone is known', () async {
      final request = await ask();
      wire.answers.add((200, _answer(deviceToken: 'secret-2')));
      await service.confirmNewPhone(request, '12345678');
      expect(wire.sent.last.$1, endsWith('/auth/new-phone/confirm'));
      expect(wire.sent.last.$2, {'requestId': 'r1', 'code': '12345678'});
      expect(opened, ['u1']);
      expect(phones.current!.secret, 'secret-2');
      expect(await service.waiting(), isNull);
    });

    test('a refused code keeps the request; the authenticator goes with the '
        'next try', () async {
      final request = await ask();
      wire.answers.add((403, {'code': 'SSO_TOTP_REQUIRED', 'message': 'Code'}));
      await expectLater(
        service.confirmNewPhone(request, '12345678'),
        throwsA(isA<ApiException>()),
      );
      expect((await service.waiting())?.id, 'r1');
      wire.answers.add((200, _answer(deviceToken: 'secret-2')));
      await service.confirmNewPhone(
        request,
        '12345678',
        authenticatorCode: '654321',
      );
      expect(wire.sent.last.$2['totpToken'], '654321');
    });

    test('a server without the route is said plainly', () async {
      wire.answers.add((404, {'message': 'Route not found'}));
      Object? refusal;
      try {
        await service.askForNewPhone('efua@example.com', '4826');
      } catch (e) {
        refusal = e;
      }
      expect(pinSignInWords(refusal!), contains('Google or Apple'));
    });
  });

  group('a right PIN on the lock makes this phone known', () {
    late User? here;
    late Map<String, dynamic> sent;

    HttpAppUnlockGateway gateway(Map<String, dynamic> data, {User? after}) =>
        HttpAppUnlockGateway(
          ApiClient(
            client: MockClient((request) async {
              sent = jsonDecode(request.body) as Map<String, dynamic>;
              if (after != null) here = after;
              return http.Response(
                jsonEncode({'success': true, 'data': data}),
                200,
              );
            }),
          ),
          phones: phones,
          account: () => here,
        );

    setUp(() => here = _user());

    test('it asks, and keeps the secret', () async {
      await gateway({
        'unlocked': true,
        'deviceToken': 'secret-3',
      }).verifyPin('4826');
      expect(sent, {'pin': '4826', 'rememberDevice': true});
      expect(phones.current!.secret, 'secret-3');
      await gateway({'unlocked': true}).verifyPin('4826');
      expect(sent['device'], 'secret-3');
      expect(phones.current!.secret, 'secret-3');
    });

    test('not for an account that has left in the meantime', () async {
      await gateway({
        'unlocked': true,
        'deviceToken': 'secret-3',
      }, after: _user(id: 'u2')).verifyPin('4826');
      expect(phones.current, isNull);
    });
  });

  test('the link keeps its code for the router to take', () {
    expect(
      azamanDeepLinkToLocation(Uri.parse('azaman://approve-phone#12345678')),
      '/approve-phone#12345678',
    );
    expect(newPhoneCodeIn(Uri.parse('/approve-phone#12345678')), '12345678');
    for (final other in ['', '#1234567', '#123456789', '#1234567a']) {
      expect(newPhoneCodeIn(Uri.parse('/approve-phone$other')), isNull);
    }
  });
}
