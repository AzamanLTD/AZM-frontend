import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';

import 'package:azaman/demo/demo_server.dart';
import 'package:azaman/demo/demo_state.dart';
import 'package:azaman/demo/handlers/shared_bill_handlers.dart';
import 'package:azaman/models/shared_bill_models.dart';
import 'package:azaman/services/api_client.dart';

const _tab = 'tab-demo-001';

Future<TableBill> _bill() async => TableBill.fromJson(
  jsonDecode((await DemoServer.get('/shared-bills/dine-in/$_tab'))!.body)
      as Map<String, dynamic>,
);

Future<double> _balance() async {
  final res = await DemoServer.get('/auth/me/1');
  return (jsonDecode(res!.body)['user']['availableBalance'] as num).toDouble();
}

void main() {
  setUp(() {
    DemoState.instance.reset();
    DemoBillClock.friendAnswers = const Duration(seconds: 12);
    DemoBillClock.lamarPays = const Duration(seconds: 30);
  });

  test('the bill reads through the real model with three people', () async {
    final b = await _bill();
    expect(b.people, hasLength(3));
    expect(b.billReady, isTrue);
    expect(b.myShare!.amountGhs, '18.34');
    final total = b.bill!.shares.fold<int>(
      0,
      (a, s) => a + pesewas(s.amountGhs),
    );
    expect(total, pesewas(b.totalGhs));
  });

  test('even split changes the parts and they still add up', () async {
    await DemoServer.put('/shared-bills/dine-in/$_tab/split', {'mode': 'EVEN'});
    final b = await _bill();
    expect(b.splitMode, 'EVEN');
    final parts = b.bill!.shares.map((s) => pesewas(s.amountGhs)).toList();
    expect(parts.fold<int>(0, (a, v) => a + v), pesewas(b.totalGhs));
    expect((parts.first - parts.last).abs(), lessThanOrEqualTo(1));
  });

  test('a custom split that does not add up is refused', () async {
    await expectLater(
      DemoServer.put('/shared-bills/dine-in/$_tab/split', {
        'mode': 'CUSTOM',
        'amounts': [
          {'userId': 1, 'amountGhs': '10.00'},
          {'userId': 2, 'amountGhs': '10.00'},
          {'userId': 3, 'amountGhs': '10.00'},
        ],
      }),
      throwsA(isA<ApiException>().having((e) => e.statusCode, 'status', 400)),
    );
    expect((await _bill()).splitMode, 'BY_ITEM');
  });

  test(
    'paying my part charges once, marks it paid and locks the split',
    () async {
      final before = await _balance();
      final mine = (await _bill()).myShare!;
      final res = await DemoServer.post('/shared-bills/dine-in/$_tab/pay', {
        'shareId': mine.id,
        'expectedAmountGhs': mine.amountGhs,
      });
      expect(res!.statusCode, 200);
      final receipt = BillReceipt.fromJson(
        Map<String, dynamic>.from(jsonDecode(res.body)['receipt'] as Map),
      );
      expect(receipt.amountGhs, mine.amountGhs);
      expect(await _balance(), lessThan(before));
      final b = await _bill();
      expect(b.myShare!.isPaid, isTrue);
      expect(b.splitLocked, isTrue);
      await expectLater(
        DemoServer.put('/shared-bills/dine-in/$_tab/split', {'mode': 'EVEN'}),
        throwsA(isA<ApiException>().having((e) => e.statusCode, 'status', 409)),
      );
      await expectLater(
        DemoServer.post('/shared-bills/dine-in/$_tab/pay', {}),
        throwsA(isA<ApiException>().having((e) => e.statusCode, 'status', 409)),
      );
    },
  );

  test(
    'a changed part charges nothing, and a failed pay charges nothing',
    () async {
      final before = await _balance();
      await expectLater(
        DemoServer.post('/shared-bills/dine-in/$_tab/pay', {
          'expectedAmountGhs': '1.00',
        }),
        throwsA(
          isA<ApiException>().having((e) => e.code, 'code', 'SHARE_CHANGED'),
        ),
      );
      DemoState.instance.failNext = true;
      await expectLater(
        DemoServer.post('/shared-bills/dine-in/$_tab/pay', {}),
        throwsA(isA<ApiException>()),
      );
      expect(await _balance(), before);
      expect((await _bill()).myShare!.isPaid, isFalse);
    },
  );

  test(
    '"I\'ll get this" pays everyone still owing and settles the bill',
    () async {
      final b = await _bill();
      final res = await DemoServer.post(
        '/shared-bills/dine-in/$_tab/pay-rest',
        {'expectedAmountGhs': b.restGhs},
      );
      final receipts = jsonDecode(res!.body)['receipts'] as List;
      expect(receipts, hasLength(3));
      final after = await _bill();
      expect(after.bill!.isPaid, isTrue);
      expect(pesewas(after.restGhs), 0);
    },
  );

  test(
    'a friend asked to pay answers later: Bella pays, Ibrah declines',
    () async {
      final asked = await DemoServer.post(
        '/shared-bills/dine-in/$_tab/ask-friend',
        {'friendUserId': 4},
      );
      final id = jsonDecode(asked!.body)['request']['id'] as String;
      var r = BillPayRequest.fromJson(
        Map<String, dynamic>.from(
          jsonDecode(
                (await DemoServer.get('/shared-bills/requests/$id'))!.body,
              )['request']
              as Map,
        ),
      );
      expect(r.status, 'PENDING');
      expect((await _bill()).myShare!.pendingRequestId, id);

      DemoBillClock.friendAnswers = Duration.zero;
      r = BillPayRequest.fromJson(
        Map<String, dynamic>.from(
          jsonDecode(
                (await DemoServer.get('/shared-bills/requests/$id'))!.body,
              )['request']
              as Map,
        ),
      );
      expect(r.status, 'DECLINED');
      expect((await _bill()).myShare!.isPaid, isFalse);

      DemoBillClock.friendAnswers = const Duration(seconds: 12);
    final bella = await DemoServer.post(
        '/shared-bills/dine-in/$_tab/ask-friend',
        {'friendUserId': 2},
      );
      final bellaId = jsonDecode(bella!.body)['request']['id'] as String;
    DemoBillClock.friendAnswers = Duration.zero;
      final paid = BillPayRequest.fromJson(
        Map<String, dynamic>.from(
          jsonDecode(
                (await DemoServer.get('/shared-bills/requests/$bellaId'))!.body,
              )['request']
              as Map,
        ),
      );
      expect(paid.status, 'PAID');
      final b = await _bill();
      expect(b.myShare!.isPaid, isTrue);
      expect(b.myShare!.paidByFriend, isTrue);
    },
  );

  test('a request Bella sent me is paid from my wallet once', () async {
    final before = await _balance();
    final res = await DemoServer.get('/shared-bills/requests/sbr-demo-in');
    final r = BillPayRequest.fromJson(
      Map<String, dynamic>.from(jsonDecode(res!.body)['request'] as Map),
    );
    expect(r.canPay, isTrue);
    expect(r.amountGhs, '24.00');
    final paid = await DemoServer.post(
      '/shared-bills/requests/sbr-demo-in/pay',
      {},
    );
    expect(paid!.statusCode, 200);
    expect(await _balance(), lessThan(before));
    await expectLater(
      DemoServer.post('/shared-bills/requests/sbr-demo-in/pay', {}),
      throwsA(isA<ApiException>().having((e) => e.statusCode, 'status', 409)),
    );
    final receiptId = BillReceipt.fromJson(
      Map<String, dynamic>.from(jsonDecode(paid.body)['receipt'] as Map),
    ).paymentId;
    final again = await DemoServer.get(
      '/shared-bills/payments/$receiptId/receipt',
    );
    expect(again!.statusCode, 200);
  });

  test('declining Bella\'s request changes it only after the answer', () async {
    DemoState.instance.failNext = true;
    await expectLater(
      DemoServer.post('/shared-bills/requests/sbr-demo-in/decline', {}),
      throwsA(isA<ApiException>()),
    );
    var r = jsonDecode(
      (await DemoServer.get('/shared-bills/requests/sbr-demo-in'))!.body,
    )['request'];
    expect(r['status'], 'PENDING');
    await DemoServer.post('/shared-bills/requests/sbr-demo-in/decline', {});
    r = jsonDecode(
      (await DemoServer.get('/shared-bills/requests/sbr-demo-in'))!.body,
    )['request'];
    expect(r['status'], 'DECLINED');
  });
}
