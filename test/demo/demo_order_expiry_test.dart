import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';

import 'package:azaman/data/demo_seed_data.dart';
import 'package:azaman/demo/demo_server.dart';
import 'package:azaman/demo/demo_state.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/utils/order_expiry.dart';

Future<List<Map<String, dynamic>>> _orders() async {
  final res = await DemoServer.get('/storefront/me/orders');
  return ((jsonDecode(res!.body)['data']['orders']) as List)
      .cast<Map<String, dynamic>>();
}

void main() {
  setUp(() => DemoState.instance.reset());
  tearDown(() => DemoState.instance.reset());

  test('the demo starts with one unpaid order (about 12 min left) and one cancelled', () async {
    final orders = await _orders();
    final unpaid = orders.firstWhere((o) => o['id'] == 'ord-demo-x2');
    expect(unpaid['status'], 'AWAITING_PAYMENT');
    final left = DateTime.parse(unpaid['expiresAt']).difference(DateTime.now());
    expect(left.inMinutes, inInclusiveRange(11, 12));
    final gone = orders.firstWhere((o) => o['id'] == 'ord-demo-x1');
    expect(gone['status'], 'CANCELLED');
    expect(gone['cancelReason'], 'UNPAID_TIMEOUT');
  });

  test('fast-forwarding cancels the unpaid order and adds a notification', () async {
    DemoState.instance.clockSkew = const Duration(minutes: 20);
    final orders = await _orders();
    final o = orders.firstWhere((o) => o['id'] == 'ord-demo-x2');
    expect(o['status'], 'CANCELLED');
    expect(o['cancelReason'], 'UNPAID_TIMEOUT');
    final rows = (DemoSeedData.notifications()['notifications'] as List)
        .cast<Map>();
    expect(
      rows.any(
        (n) =>
            (n['actionPayload'] as Map?)?['type'] == kNotifOrderExpired &&
            (n['actionPayload'] as Map?)?['orderId'] == 'ord-demo-x2',
      ),
      isTrue,
    );
  });

  test('paying an expired order is refused with the reason', () async {
    DemoState.instance.clockSkew = const Duration(minutes: 20);
    expect(
      () => DemoServer.post('/escrow/fund', {'escrowId': 'esc-ord-demo-x2'}),
      throwsA(
        isA<ApiException>()
            .having((e) => e.code, 'code', 'ORDER_EXPIRED')
            .having((e) => e.message, 'message', contains('not paid in time')),
      ),
    );
  });

  test('reset puts the clock back', () {
    DemoState.instance.clockSkew = const Duration(hours: 1);
    DemoState.instance.reset();
    expect(orderExpiryClockSkew, Duration.zero);
  });
}
