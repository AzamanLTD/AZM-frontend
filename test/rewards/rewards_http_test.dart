// The HTTP repository: the routes it calls, and how server answers become the
// three honest failures (not available yet, offline, refused).

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

import 'package:azaman/rewards/rewards_repository.dart';
import 'package:azaman/services/api_client.dart';

import 'rewards_fixtures.dart';

class _Api extends ApiClient {
  final List<String> calls = [];
  final Map<String, Object> answers = {};

  http.Response _answer(String key) {
    calls.add(key);
    final a = answers[key];
    if (a is Exception) throw a;
    if (a is http.Response) return a;
    throw StateError('no answer scripted for $key');
  }

  @override
  Future<http.Response> get(
    String endpoint, {
    Map<String, String>? headers,
    bool requireAuth = true,
  }) async => _answer('GET $endpoint');

  @override
  Future<http.Response> post(
    String endpoint,
    Map<String, dynamic> body, {
    Map<String, String>? headers,
    bool requireAuth = true,
    String? idempotencyKey,
  }) async => _answer('POST $endpoint');

  @override
  Future<http.Response> put(
    String endpoint,
    Map<String, dynamic> body, {
    Map<String, String>? headers,
    bool requireAuth = true,
  }) async {
    lastPutBody = body;
    return _answer('PUT $endpoint');
  }

  Map<String, dynamic>? lastPutBody;
}

http.Response _ok(Map<String, dynamic> body) =>
    http.Response(jsonEncode({'success': true, ...body}), 200);

void main() {
  late _Api api;
  late HttpStoreRewardsRepository repo;

  setUp(() {
    api = _Api();
    repo = HttpStoreRewardsRepository(api);
  });

  test('stores, grants, draw and preferences hit the PR routes', () async {
    api.answers['GET /store-rewards/me/stores'] = _ok({
      'stores': [storeJson()],
    });
    api.answers['GET /store-rewards/me/grants'] = _ok({
      'grants': [voucherJson()],
    });
    api.answers['GET /store-rewards/me/stores/biz1/draw'] = _ok({
      'draw': drawJson(),
    });
    api.answers['GET /store-rewards/me/preferences'] = _ok({
      'preferences': {'nameInDraw': false, 'notify': true},
    });
    expect((await repo.stores()).single.businessName, 'Kofi Kitchen');
    expect((await repo.grants()).single.id, 'g1');
    expect((await repo.draw('biz1')).myEntries, 4);
    expect((await repo.preferences()).nameInDraw, isFalse);
  });

  test('requesting a code posts to the grant and reads the code', () async {
    api.answers['POST /store-rewards/me/grants/g1/code'] = _ok({
      'grantId': 'g1',
      'code': 'ABCD2345',
      'codeExpiresAt': '2026-12-15T12:10:00.000Z',
    });
    final code = await repo.requestCode('g1');
    expect(code.code, 'ABCD2345');
    expect(code.grantId, 'g1');
  });

  test('saving the name preference sends only nameInDraw', () async {
    api.answers['PUT /store-rewards/me/preferences'] = _ok({
      'preferences': {'nameInDraw': true, 'notify': true},
    });
    final p = await repo.setNameInDraw(true);
    expect(p.nameInDraw, isTrue);
    expect(api.lastPutBody, {'nameInDraw': true});
  });

  test('503 NOT_INSTALLED is "not available yet"', () async {
    api.answers['GET /store-rewards/me/stores'] = ApiException(
      message: 'Store rewards are not available yet.',
      statusCode: 503,
      code: 'NOT_INSTALLED',
    );
    expect(repo.stores(), throwsA(isA<RewardsNotAvailable>()));
  });

  test(
    'a route that does not exist (404 without a code) is not available',
    () async {
      api.answers['GET /store-rewards/me/grants'] = ApiException(
        message: 'Not found',
        statusCode: 404,
      );
      expect(repo.grants(), throwsA(isA<RewardsNotAvailable>()));
    },
  );

  test(
    'a missing voucher (404 with a code) is a refusal, not "not available"',
    () async {
      api.answers['POST /store-rewards/me/grants/g9/code'] = ApiException(
        message: 'Voucher not found.',
        statusCode: 404,
        code: 'GRANT_NOT_FOUND',
      );
      expect(
        repo.requestCode('g9'),
        throwsA(
          isA<RewardsRefused>()
              .having((e) => e.code, 'code', 'GRANT_NOT_FOUND')
              .having((e) => e.message, 'message', 'Voucher not found.'),
        ),
      );
    },
  );

  test('a network error is offline', () async {
    api.answers['GET /store-rewards/me/stores'] = const SocketException('down');
    expect(repo.stores(), throwsA(isA<RewardsOffline>()));
  });

  test('an unreadable body is a refusal, not an empty list', () async {
    api.answers['GET /store-rewards/me/stores'] = http.Response('<html>', 200);
    expect(repo.stores(), throwsA(isA<RewardsRefused>()));
  });
}
