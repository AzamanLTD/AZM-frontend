import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';

import 'package:azaman/demo/demo_server.dart';
import 'package:azaman/demo/demo_state.dart';
import 'package:azaman/demo/handlers/onboarding_handlers.dart';
import 'package:azaman/models/user_model.dart';
import 'package:azaman/services/api_client.dart';

Map<String, dynamic> _j(dynamic r) =>
    jsonDecode(r.body as String) as Map<String, dynamic>;

Future<String> _check(String h) async =>
    _j(await DemoServer.get('/handles/check?handle=$h'))['status'] as String;

void main() {
  setUp(() {
    DemoState.instance.reset();
    DemoOnboardingRules.hold = const Duration(minutes: 5);
    DemoOnboardingRules.referralTries = 5;
  });

  test(
    'a name is checked: free, taken with suggestions, invalid with a reason',
    () async {
      expect(await _check('kwesi_t'), 'AVAILABLE');
      final taken = _j(await DemoServer.get('/handles/check?handle=Bella'));
      expect(taken['status'], 'TAKEN');
      expect(taken['suggestions'], isNotEmpty);
      expect(
        _j(await DemoServer.get('/handles/check?handle=ab'))['reason'],
        'TOO_SHORT',
      );
      expect(
        _j(await DemoServer.get('/handles/check?handle=admin'))['reason'],
        'RESERVED',
      );
      expect(
        _j(await DemoServer.get('/handles/check?handle=no%20way'))['reason'],
        'BAD_CHARACTER',
      );
    },
  );

  test(
    'registration accepts automatic handles without a name reservation',
    () async {
      final response = _j(
        await DemoServer.post('/auth/register', {
          'automaticHandle': true,
          'email': 'ama@example.com',
          'password': 'Strong!123',
        }),
      );
      expect(response['user']['username'], isNotEmpty);
      expect(response['accessToken'], isNotEmpty);
    },
  );

  test(
    'a taken name cannot be held; a held name can be registered once',
    () async {
      await expectLater(
        DemoServer.post('/handles/hold', {'handle': 'lamar', 'deviceId': 'd'}),
        throwsA(isA<ApiException>().having((e) => e.statusCode, 'status', 409)),
      );
      final hold = _j(
        await DemoServer.post('/handles/hold', {
          'handle': 'kwesi_t',
          'deviceId': 'd',
        }),
      );
      expect(hold['held'], true);
      final res = await DemoServer.post('/auth/register', {
        'username': 'kwesi_t',
        'email': 'kwesi@example.com',
        'password': 'a-good-pass',
        'handleHoldId': hold['holdId'],
      });
      expect(res!.statusCode, 201);
      final body = _j(res);
      expect(body['accessToken'], isNotEmpty);
      final user = User.fromJson({
        ...Map<String, dynamic>.from(body['user'] as Map),
        'token': body['accessToken'],
      });
      expect(user.username, 'kwesi_t');
      await expectLater(
        DemoServer.post('/auth/register', {
          'username': 'kwesi_t',
          'email': 'kwesi@example.com',
          'password': 'a-good-pass',
          'handleHoldId': hold['holdId'],
        }),
        throwsA(
          isA<ApiException>().having(
            (e) => e.code,
            'code',
            'HANDLE_HOLD_EXPIRED',
          ),
        ),
      );
    },
  );

  test(
    'an expired hold, a weak password and a used email are each refused',
    () async {
      DemoOnboardingRules.hold = Duration.zero;
      final hold = _j(
        await DemoServer.post('/handles/hold', {
          'handle': 'late_one',
          'deviceId': 'd',
        }),
      );
      await expectLater(
        DemoServer.post('/auth/register', {
          'username': 'late_one',
          'email': 'late@example.com',
          'password': 'a-good-pass',
          'handleHoldId': hold['holdId'],
        }),
        throwsA(
          isA<ApiException>().having(
            (e) => e.code,
            'code',
            'HANDLE_HOLD_EXPIRED',
          ),
        ),
      );
      await expectLater(
        DemoServer.post('/auth/register', {
          'username': 'fresh_one',
          'email': 'fresh@example.com',
          'password': 'short',
        }),
        throwsA(
          isA<ApiException>().having((e) => e.code, 'code', 'WEAK_PASSWORD'),
        ),
      );
      await expectLater(
        DemoServer.post('/auth/register', {
          'username': 'fresh_one',
          'email': 'taken@example.com',
          'password': 'a-good-pass',
        }),
        throwsA(
          isA<ApiException>().having((e) => e.code, 'code', 'EMAIL_TAKEN'),
        ),
      );
    },
  );

  test(
    'the demo member is set up; a new account is not until it is completed',
    () async {
      var d = _j(await DemoServer.get('/users/onboarding'))['data'] as Map;
      expect(d['completed'], true);
      await DemoServer.post('/auth/register', {
        'username': 'new_one',
        'email': 'new@example.com',
        'password': 'a-good-pass',
      });
      d = _j(await DemoServer.get('/users/onboarding'))['data'] as Map;
      expect(d['completed'], false);
      await DemoServer.put('/users/onboarding', {
        'howHeard': 'FRIEND_OR_FAMILY',
      });
      await DemoServer.put('/users/onboarding', {
        'interests': ['EAT', 'RIDE'],
      });
      d = _j(await DemoServer.get('/users/onboarding'))['data'] as Map;
      expect((d['answers'] as Map)['howHeard'], 'FRIEND_OR_FAMILY');
      await expectLater(
        DemoServer.put('/users/onboarding', {'howHeard': 'NOPE'}),
        throwsA(isA<ApiException>().having((e) => e.statusCode, 'status', 400)),
      );
      await expectLater(
        DemoServer.put('/users/onboarding', {
          'interests': ['REAL_ESTATE'],
        }),
        throwsA(isA<ApiException>().having((e) => e.statusCode, 'status', 400)),
      );
      await DemoServer.post('/users/onboarding/complete', {});
      d = _j(await DemoServer.get('/users/onboarding'))['data'] as Map;
      expect(d['completed'], true);
    },
  );

  test(
    'referral codes: works, past its window, own code, unknown, then too many tries',
    () async {
      final ok = _j(
        await DemoServer.post('/referrals/apply', {'code': 'bella10'}),
      );
      expect((ok['referrer'] as Map)['username'], 'Bella');
      Future<String?> code(String c) async {
        try {
          await DemoServer.post('/referrals/apply', {'code': c});
          return null;
        } on ApiException catch (e) {
          return e.code;
        }
      }

      expect(await code('EXPIRED1'), 'WINDOW_CLOSED');
      expect(await code('YOURS'), 'CODE_NOT_USABLE');
      expect(await code('NOPE'), 'UNKNOWN_CODE');
      expect(await code('NOPE2'), 'UNKNOWN_CODE');
      expect(await code('NOPE3'), 'UNKNOWN_CODE');
      expect(await code('NOPE4'), 'RATE_LIMITED');
    },
  );

  test(
    'early access: a bad contact is refused before anything is saved',
    () async {
      await expectLater(
        DemoServer.post('/early-access', {'feature': 'susu', 'email': 'nope'}),
        throwsA(
          isA<ApiException>().having((e) => e.code, 'code', 'INVALID_EMAIL'),
        ),
      );
      await expectLater(
        DemoServer.post('/early-access', {'feature': 'susu', 'phone': '12'}),
        throwsA(
          isA<ApiException>().having((e) => e.code, 'code', 'INVALID_PHONE'),
        ),
      );
      final mine = _j(await DemoServer.get('/early-access/mine'));
      expect(mine['features'], isEmpty);
      final ok = await DemoServer.post('/early-access', {
        'feature': 'susu',
        'email': 'kwesi@example.com',
      });
      expect(ok!.statusCode, 201);
    },
  );
}
