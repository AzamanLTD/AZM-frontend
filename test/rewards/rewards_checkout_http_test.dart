// The checkout calls of the rewards repository: the routes, the body, the
// Idempotency-Key on every apply and remove, and how each server answer (the
// exact shapes the backend sends) becomes a result or a named failure.

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

import 'package:azaman/rewards/rewards_repository.dart';
import 'package:azaman/rewards/rewards_text.dart';
import 'package:azaman/services/api_client.dart';

import 'rewards_checkout_fixtures.dart';

class _Api extends ApiClient {
  final List<String> calls = [];
  final Map<String, Object> answers = {};
  Map<String, dynamic>? lastBody;
  String? lastKey;
  Map<String, String>? lastDeleteHeaders;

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
  }) async {
    lastBody = body;
    lastKey = idempotencyKey;
    return _answer('POST $endpoint');
  }

  @override
  Future<http.Response> delete(
    String endpoint, {
    Map<String, String>? headers,
    bool requireAuth = true,
  }) async {
    lastDeleteHeaders = headers;
    return _answer('DELETE $endpoint');
  }
}

http.Response _ok(Map<String, dynamic> body, [int status = 200]) =>
    http.Response(jsonEncode({'success': true, ...body}), status);

ApiException _refusal(int status, String code, String message) =>
    ApiException(message: message, statusCode: status, code: code);

void main() {
  late _Api api;
  late HttpStoreRewardsRepository repo;

  setUp(() {
    api = _Api();
    repo = HttpStoreRewardsRepository(api);
  });

  const quotePath = '/store-rewards/me/grants/g1/quote?orderId=ord-1';
  const applyPath = '/store-rewards/me/grants/g1/apply';

  test('the quote is a GET with the order id and is read as sent', () async {
    api.answers['GET $quotePath'] = _ok({'quote': quoteJson()});
    final q = await repo.quote('g1', 'ord-1');
    expect(q.grantId, 'g1');
    expect(q.applicable, isTrue);
    expect(q.orderTotalCedi, '100.00');
    expect(q.discountCedi, '20.00');
    expect(q.totalAfterCedi, '80.00');
    expect(q.reward?.title, '20% off your next order');
    expect(api.calls, ['GET $quotePath']);
  });

  test('an unknown quote figure stays null, never 0', () async {
    api.answers['GET $quotePath'] = _ok({
      'quote': quoteJson(discount: null, totalAfter: null, applicable: false),
    });
    final q = await repo.quote('g1', 'ord-1');
    expect(q.discountCedi, isNull);
    expect(q.totalAfterCedi, isNull);
    expect(checkoutCedi(q.discountCedi), '—');
    expect(checkoutCedi(q.totalAfterCedi), '—');
  });

  test('a quote that is missing is a refusal, not an empty quote', () async {
    api.answers['GET $quotePath'] = _ok({});
    expect(repo.quote('g1', 'ord-1'), throwsA(isA<RewardsRefused>()));
  });

  test('apply posts only the order id and carries the key', () async {
    api.answers['POST $applyPath'] = _ok({'applied': appliedJson()}, 201);
    final a = await repo.applyToOrder(
      'g1',
      'ord-1',
      idempotencyKey: 'rw-key-0000001',
    );
    expect(api.lastBody, {'orderId': 'ord-1'});
    expect(api.lastKey, 'rw-key-0000001');
    expect(a.discountCedi, '20.00');
    expect(a.orderTotalCedi, '80.00');
    expect(a.escrowFeeCedi, '0.80');
    expect(a.replayed, isFalse);
  });

  test('an apply answer that does not say applied is not an apply', () async {
    api.answers['POST $applyPath'] = _ok({
      'applied': appliedJson()..['applied'] = false,
    });
    expect(
      repo.applyToOrder('g1', 'ord-1', idempotencyKey: 'rw-key-0000002'),
      throwsA(isA<RewardsRefused>()),
    );
    api.answers['POST $applyPath'] = _ok({});
    expect(
      repo.applyToOrder('g1', 'ord-1', idempotencyKey: 'rw-key-0000003'),
      throwsA(isA<RewardsRefused>()),
    );
  });

  test('release is a DELETE with its own key and reads the total', () async {
    api.answers['DELETE $applyPath'] = _ok({'released': releasedJson()});
    final r = await repo.releaseFromOrder(
      'g1',
      idempotencyKey: 'rw-key-0000004',
    );
    expect(api.lastDeleteHeaders?['Idempotency-Key'], 'rw-key-0000004');
    expect(r.orderTotalCedi, '100.00');
    expect(r.escrowFeeCedi, '1.00');
  });

  test('a release answer that still says applied is not a release', () async {
    api.answers['DELETE $applyPath'] = _ok({
      'released': releasedJson()..['applied'] = true,
    });
    expect(
      repo.releaseFromOrder('g1', idempotencyKey: 'rw-key-0000005'),
      throwsA(isA<RewardsRefused>()),
    );
  });

  group('every server refusal keeps its code and has plain words', () {
    final cases = <String, (int, String)>{
      'ORDER_PRICE_CHANGED': (409, 'changed'),
      'ESCROW_PRICE_CHANGED': (409, 'changed'),
      'IDEMPOTENCY_KEY_REUSED': (409, 'already used'),
      'ORDER_HAS_VOUCHER': (409, 'already has a voucher'),
      'VOUCHER_EXPIRED': (409, 'expired'),
      'VOUCHER_REVOKED': (409, 'cancelled'),
      'VOUCHER_REDEEMED': (409, 'already been used'),
      'REWARDS_DISABLED': (409, 'switched off'),
    };
    for (final e in cases.entries) {
      test(e.key, () async {
        api.answers['POST $applyPath'] = _refusal(
          e.value.$1,
          e.key,
          'server words',
        );
        await expectLater(
          repo.applyToOrder('g1', 'ord-1', idempotencyKey: 'rw-key-0000006'),
          throwsA(
            isA<RewardsRefused>()
                .having((f) => f.code, 'code', e.key)
                .having((f) => f.statusCode, 'status', 409),
          ),
        );
        final text = rewardsCheckoutFailureText(
          RewardsRefused('server words', code: e.key, statusCode: 409),
        );
        expect(text.toLowerCase(), contains(e.value.$2));
        expect(text, isNot(contains('USDC')));
      });
    }

    test('an unknown code falls back to the server words', () {
      expect(
        rewardsCheckoutFailureText(
          const RewardsRefused('Try the till.', code: 'SOMETHING_NEW'),
        ),
        'Try the till.',
      );
    });
  });

  test('503 is "not available yet", for a quote, apply and release', () async {
    final unavailable = ApiException(
      message: 'Store rewards are not available yet.',
      statusCode: 503,
      code: 'NOT_INSTALLED',
    );
    api.answers['GET $quotePath'] = unavailable;
    api.answers['POST $applyPath'] = unavailable;
    api.answers['DELETE $applyPath'] = unavailable;
    expect(repo.quote('g1', 'ord-1'), throwsA(isA<RewardsNotAvailable>()));
    expect(
      repo.applyToOrder('g1', 'ord-1', idempotencyKey: 'rw-key-0000007'),
      throwsA(isA<RewardsNotAvailable>()),
    );
    expect(
      repo.releaseFromOrder('g1', idempotencyKey: 'rw-key-0000008'),
      throwsA(isA<RewardsNotAvailable>()),
    );
    expect(
      rewardsCheckoutFailureText(const RewardsNotAvailable()),
      'Vouchers are not available yet.',
    );
  });

  test('a network error is offline', () async {
    api.answers['POST $applyPath'] = const SocketException('down');
    expect(
      repo.applyToOrder('g1', 'ord-1', idempotencyKey: 'rw-key-0000009'),
      throwsA(isA<RewardsOffline>()),
    );
  });

  test('a fresh key per action: valid for the server and never repeated', () {
    final seen = <String>{};
    final pattern = RegExp(r'^[A-Za-z0-9._:-]{8,100}$');
    for (var i = 0; i < 500; i++) {
      final k = newVoucherActionKey();
      expect(pattern.hasMatch(k), isTrue, reason: k);
      expect(seen.add(k), isTrue, reason: 'repeated key $k');
    }
  });

  test('the minimum payable note shows only on the GHS 1.00 floor', () {
    final floor = quoteFromJson(
      quoteJson(totalAfter: '1.00', discount: '9.00'),
    );
    expect(quoteHitsMinimum(floor), isTrue);
    expect(minimumPayableNote(floor), contains('GH₵ 1.00'));
    expect(quoteHitsMinimum(quoteFromJson(quoteJson())), isFalse);
    expect(
      quoteHitsMinimum(quoteFromJson(quoteJson(totalAfter: null))),
      isFalse,
    );
  });
}
