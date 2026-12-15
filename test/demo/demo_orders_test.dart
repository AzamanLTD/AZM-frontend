import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';

import 'package:azaman/demo/demo_server.dart';
import 'package:azaman/demo/demo_state.dart';
import 'package:azaman/demo/demo_wallet.dart';
import 'package:azaman/demo/handlers/orders_handlers.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/widgets/marketplace/store_order_pay.dart';

Future<Map<String, dynamic>> _checkout() async {
  final res = await DemoServer.post('/storefront/restaurant-001/checkout', {
    'currency': 'GHS',
    'paymentMode': 'ESCROW',
    'items': [
      {'productId': 'dish-jollof', 'quantity': 2},
    ],
  });
  return (jsonDecode(res!.body)['data']['order']) as Map<String, dynamic>;
}

Future<double> _balance() async {
  final res = await DemoServer.get('/auth/me/1');
  return (jsonDecode(res!.body)['user']['availableBalance'] as num).toDouble();
}

void main() {
  setUp(() {
    DemoState.instance.reset();
    DemoOrder.step = const Duration(seconds: 15);
  });

  test('checkout makes an unpaid order the pay sheet can read', () async {
    final order = await _checkout();
    expect(order['status'], 'AWAITING_PAYMENT');
    final pay = StoreOrderPayment.fromOrder(order);
    expect(pay, isNotNull);
    expect(pay!.inCedi, isTrue);
    expect(pay.amountGhs, '77.00');
    expect(pay.feeGhs, '0.77');
  });

  test('balance moves only when fund is answered', () async {
    final before = await _balance();
    final order = await _checkout();
    expect(await _balance(), before);
    await DemoServer.post('/escrow/fund', {'escrowId': order['escrow']['id']});
    expect(await _balance(), lessThan(before));
    final list = jsonDecode(
      (await DemoServer.get('/storefront/me/orders'))!.body,
    );
    final mine = (list['data']['orders'] as List).first;
    expect(mine['status'], 'PAID');
    expect(mine['escrow']['status'], 'FUNDED');
  });

  test('a failed fund leaves the order unpaid and the balance alone', () async {
    final order = await _checkout();
    final before = await _balance();
    DemoState.instance.failNext = true;
    await expectLater(
      DemoServer.post('/escrow/fund', {'escrowId': order['escrow']['id']}),
      throwsA(isA<ApiException>()),
    );
    expect(await _balance(), before);
    final d = jsonDecode(
      (await DemoServer.get('/storefront/me/orders/${order['id']}'))!.body,
    );
    expect(d['data']['order']['status'], 'AWAITING_PAYMENT');
  });

  test('the store hands over on its own clock, then Got it pays it', () async {
    DemoOrder.step = Duration.zero;
    final order = await _checkout();
    final esc = order['escrow']['id'];
    await DemoServer.post('/escrow/fund', {'escrowId': esc});
    final d = jsonDecode(
      (await DemoServer.get('/storefront/me/orders/${order['id']}'))!.body,
    );
    expect(d['data']['order']['status'], 'DELIVERED');
    final done = await DemoServer.post('/escrow/satisfy', {'escrowId': esc});
    expect(jsonDecode(done!.body)['data']['settled'], true);
  });

  test('Got it is refused before handover', () async {
    final order = await _checkout();
    final esc = order['escrow']['id'];
    await DemoServer.post('/escrow/fund', {'escrowId': esc});
    await expectLater(
      DemoServer.post('/escrow/satisfy', {'escrowId': esc}),
      throwsA(isA<ApiException>().having((e) => e.code, 'c', 'NOT_DELIVERED')),
    );
  });

  test('a short wallet is refused with the code the pay sheet reads', () async {
    final order = await _checkout();
    DemoWallet.current.balance = 0.01;
    await expectLater(
      DemoServer.post('/escrow/fund', {'escrowId': order['escrow']['id']}),
      throwsA(
        isA<ApiException>().having((e) => e.code, 'c', 'INSUFFICIENT_BALANCE'),
      ),
    );
  });

  test('a voucher lowers the order and the amount to pay', () async {
    final order = await _checkout();
    await DemoServer.post('/store-rewards/me/grants/vch-1/apply', {
      'orderId': order['id'],
    });
    final d = jsonDecode(
      (await DemoServer.get('/storefront/me/orders/${order['id']}'))!.body,
    );
    final pay = StoreOrderPayment.fromOrder(d['data']['order']);
    expect(pay!.amountGhs, '69.30');
    await DemoServer.delete('/store-rewards/me/grants/vch-1/apply');
    final back = jsonDecode(
      (await DemoServer.get('/storefront/me/orders/${order['id']}'))!.body,
    );
    expect(back['data']['order']['amountGhs'], '77.00');
  });
}
