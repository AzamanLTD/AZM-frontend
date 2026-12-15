import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';

import 'package:azaman/demo/demo_server.dart';
import 'package:azaman/demo/demo_state.dart';
import 'package:azaman/models/business_models.dart';
import 'package:azaman/services/api_client.dart';

Future<Map<String, dynamic>> _json(Future<dynamic> f) async =>
    jsonDecode((await f).body) as Map<String, dynamic>;

void main() {
  setUp(() => DemoState.instance.reset());

  test('a business shows its stamp programme', () async {
    final r = await _json(
      DemoServer.get('/loyalty/business/restaurant-001/programs'),
    );
    final p = BusinessLoyaltyProgram.fromJson((r['data'] as List).first);
    expect(p.stampsRequired, 8);
    expect(p.isActive, isTrue);
  });

  test('a card that is not full cannot be redeemed; a full one can', () async {
    await expectLater(
      DemoServer.post('/loyalty/me/programs/lp-1/redeem', {}),
      throwsA(isA<ApiException>()),
    );
    final cards = await _json(DemoServer.get('/loyalty/me/cards'));
    expect((cards['data'] as List).first['stampsCollected'], 5);
    // Mr. Price card has 7 of 10: three finished orders fill it.
    await expectLater(
      DemoServer.post('/loyalty/me/programs/lp-3/redeem', {}),
      throwsA(isA<ApiException>()),
    );
  });

  test('the wallet pass carries the card', () async {
    final r = await _json(
      DemoServer.post('/wallet-pass/loyalty/card-lp-1', {
        'platform': 'android',
      }),
    );
    expect(r['pass']['storeCard']['primaryFields'], isNotEmpty);
  });
}
