// Store rewards: the models and the plain words, against the exact server
// shapes. The rule under test: an unknown value is null and reads "—", never 0.

import 'package:flutter_test/flutter_test.dart';

import 'package:azaman/rewards/rewards_models.dart';
import 'package:azaman/rewards/rewards_text.dart';

import 'rewards_fixtures.dart';

void main() {
  group('StoreProgress', () {
    test('reads the server shape', () {
      final s = StoreProgress.fromJson(
        storeJson(rules: [orderRule(), spendRule(), streakRule()]),
      )!;
      expect(s.businessProfileId, 'biz1');
      expect(s.businessName, 'Kofi Kitchen');
      expect(s.isActive, isTrue);
      expect(s.orderCount, 7);
      expect(s.vouchersAvailable, 1);
      expect(s.rules, hasLength(3));
      expect(s.rules[1].remaining, 75.0);
      expect(s.streak, 3);
    });

    test('unknown stays null, never 0', () {
      final s = StoreProgress.fromJson(
        storeJson(orderCount: null, vouchersAvailable: null, rules: []),
      )!;
      expect(s.orderCount, isNull);
      expect(s.vouchersAvailable, isNull);
      expect(s.closestRule, isNull);
      expect(s.streak, isNull);
    });

    test('a store row without an id is dropped', () {
      expect(StoreProgress.fromJson({'businessName': 'x'}), isNull);
      expect(StoreProgress.fromJson('nope'), isNull);
    });

    test('closest rule is the one nearest to done', () {
      final s = StoreProgress.fromJson(
        storeJson(rules: [spendRule(), orderRule(current: 4, remaining: 1)]),
      )!;
      expect(s.closestRule!.ruleId, 'rule-orders');
      expect(s.closestRule!.fraction, closeTo(0.8, 1e-9));
    });

    test('a server target of 0 is unknown, not full', () {
      final r = RuleProgress.fromJson(
        orderRule(target: 0, current: 0, remaining: 0),
      );
      expect(r.fraction, isNull);
    });

    test('a streak past the target uses the server cycle position', () {
      final r = RuleProgress.fromJson(streakRule(current: 5));
      // 5 weeks on a target of 4 is 1 into the next cycle: 3 remaining.
      expect(r.remaining, 3);
      expect(r.fraction, closeTo(0.25, 1e-9));
    });
  });

  group('plain words', () {
    test('rule headlines', () {
      expect(
        ruleHeadline(RuleProgress.fromJson(orderRule())),
        '2 more orders to Free coffee',
      );
      expect(
        ruleHeadline(
          RuleProgress.fromJson(orderRule(remaining: 1, current: 4)),
        ),
        '1 more order to Free coffee',
      );
      expect(
        ruleHeadline(RuleProgress.fromJson(spendRule())),
        'GHS 75.00 more to 10% off',
      );
      expect(
        ruleHeadline(RuleProgress.fromJson(streakRule())),
        '1 more week in a row to Date night',
      );
    });

    test('unknown remaining is a dash', () {
      final r = RuleProgress.fromJson({
        'ruleId': 'x',
        'kind': 'ORDER_COUNT',
        'reward': null,
        'progress': {
          'unit': 'orders',
          'current': null,
          'target': 5,
          'remaining': null,
        },
      });
      expect(ruleHeadline(r), kUnknown);
      expect(ruleDetail(r), isNull);
    });

    test('streak label only for a real positive streak', () {
      expect(
        streakLabel(StoreProgress.fromJson(storeJson(rules: [streakRule()]))!),
        '3-week streak',
      );
      expect(
        streakLabel(StoreProgress.fromJson(storeJson(rules: [orderRule()]))!),
        isNull,
      );
      expect(
        streakLabel(
          StoreProgress.fromJson(storeJson(rules: [streakRule(current: 0)]))!,
        ),
        isNull,
      );
    });

    test('voucher conditions', () {
      final v = Voucher.fromJson(voucherJson())!;
      expect(
        voucherCondition(v.reward),
        '20% off your next order on GHS 50.00 or more',
      );
      expect(
        voucherCondition(
          VoucherReward.fromJson({
            'type': 'DISCOUNT_FIXED',
            'amountOffCedi': '15.00',
            'minSpendCedi': null,
          }),
        ),
        'GHS 15.00 off your next order',
      );
      expect(
        voucherCondition(
          VoucherReward.fromJson({'type': 'FREE_ITEM', 'itemName': 'Coffee'}),
        ),
        'Free Coffee',
      );
      expect(voucherCondition(null), isNull);
    });

    test('cedi helpers show a dash when unknown', () {
      expect(cediFromString(null), kUnknown);
      expect(cediFromString('abc'), kUnknown);
      expect(cediFromString('12.5'), 'GHS 12.50');
      expect(cediFromNumber(null), kUnknown);
    });

    test('code grouping and initials', () {
      expect(groupCode('ABCD2345'), 'ABCD 2345');
      expect(initialOf('kofi kitchen'), 'K');
      expect(initialOf(null), kUnknown);
      expect(initialOf('  '), kUnknown);
    });
  });

  group('voucher, draw, code, preferences', () {
    test('voucher status helpers', () {
      expect(Voucher.fromJson(voucherJson())!.isAvailable, isTrue);
      expect(Voucher.fromJson(voucherJson(status: 'REDEEMED'))!.isUsed, isTrue);
      expect(Voucher.fromJson({'status': 'AVAILABLE'}), isNull);
    });

    test('a draw never says won unless the server said so', () {
      final none = DrawStatus.fromJson(drawJson(lastDraw: null));
      expect(none.lastDraw, isNull);
      final lost = DrawStatus.fromJson(
        drawJson(
          lastDraw: {
            'weekKey': '2026-W50',
            'status': 'DONE',
            'youWon': false,
            'winnersDrawn': 1,
            'namedWinners': ['ama'],
          },
        ),
      );
      expect(lost.lastDraw!.youWon, isFalse);
      expect(lost.lastDraw!.namedWinners, ['ama']);
      final unknown = DrawStatus.fromJson(drawJson(myEntries: null));
      expect(unknown.myEntries, isNull);
    });

    test('code response needs all three fields', () {
      expect(
        VoucherCode.fromJson({
          'success': true,
          'grantId': 'g1',
          'code': 'ABCD2345',
          'codeExpiresAt': '2026-12-15T12:10:00.000Z',
        })!.code,
        'ABCD2345',
      );
      expect(VoucherCode.fromJson({'grantId': 'g1', 'code': 'X'}), isNull);
    });

    test('preferences are unknown when the server omits them', () {
      expect(RewardPreferences.fromJson(null).nameInDraw, isNull);
      expect(
        RewardPreferences.fromJson({
          'nameInDraw': true,
          'notify': false,
        }).nameInDraw,
        isTrue,
      );
    });
  });
}
