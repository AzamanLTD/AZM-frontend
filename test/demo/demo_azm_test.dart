import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';

import 'package:azaman/demo/demo_server.dart';
import 'package:azaman/demo/demo_state.dart';
import 'package:azaman/services/azm_reward_service.dart';

Future<Map<String, dynamic>> _json(Future<dynamic> f) async =>
    jsonDecode((await f).body) as Map<String, dynamic>;

void main() {
  setUp(() => DemoState.instance.reset());

  test('the demo AZM history parses in the real shape and adds up', () async {
    final body = await _json(DemoServer.get('/azm/history?limit=20'));
    final data = body['data'] as Map<String, dynamic>;
    final rewards = (data['rewards'] as List)
        .map((r) => AzmRewardEntry.fromJson(r as Map<String, dynamic>))
        .toList();
    expect(rewards, isNotEmpty);
    for (var i = 0; i + 1 < rewards.length; i++) {
      expect(
        rewards[i].balanceAfter - rewards[i].amount,
        closeTo(rewards[i + 1].balanceAfter, 0.001),
      );
    }
    expect(data['pagination']['hasMore'], false);
  });

  test('the demo summary and rates parse and agree with the history', () async {
    final summary = AzmSummary.fromJson(
      (await _json(DemoServer.get('/azm/summary')))['data'],
    );
    final history = await _json(DemoServer.get('/azm/history?limit=20'));
    final sum = (history['data']['rewards'] as List).fold<double>(
      0,
      (s, r) => s + (r['amount'] as num),
    );
    expect(summary.totalEarned, closeTo(sum, 0.001));
    expect(summary.currentBalance, greaterThan(0));
    final rates = AzmRates.fromJson(
      (await _json(DemoServer.get('/azm/rates')))['data'],
    );
    expect(rates.tradeComplete, 5);
  });
}
