import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';

import 'package:azaman/demo/demo_server.dart';
import 'package:azaman/demo/demo_state.dart';
import 'package:azaman/demo/handlers/orders_handlers.dart';
import 'package:azaman/marketplace/shop/shop_fulfilment.dart';
import 'package:azaman/services/api_client.dart';

Future<Map<String, dynamic>> _checkout({
  String profile = 'retail-001',
  String? fulfilment,
  String? addressId,
}) async {
  final res = await DemoServer.post('/storefront/$profile/checkout', {
    'currency': 'GHS',
    'paymentMode': 'ESCROW',
    if (fulfilment != null) 'fulfilment': fulfilment,
    if (addressId != null) 'addressId': addressId,
    'items': [
      {'productId': 'prod-tshirt', 'quantity': 1},
    ],
  });
  return Map<String, dynamic>.from(
    jsonDecode(res!.body)['data']['order'] as Map,
  );
}

Future<void> _fund(Map<String, dynamic> order) =>
    DemoServer.post('/escrow/fund', {'escrowId': order['escrow']['id']});

Future<ShopOrderView> _mine(String id) async => ShopOrderView.fromJson(
  Map<String, dynamic>.from(
    jsonDecode((await DemoServer.get('/me/shop-orders/$id'))!.body)['order']
        as Map,
  ),
);

Future<ShopOrderView> _staff(String id) async {
  final res = await DemoServer.get('/business-os/shop/orders?view=open');
  final list = jsonDecode(res!.body)['orders'] as List;
  return ShopOrderView.fromJson(
    Map<String, dynamic>.from(
      list.firstWhere((o) => (o as Map)['id'] == id) as Map,
    ),
  );
}

void main() {
  setUp(() {
    DemoState.instance.reset();
    DemoOrder.step = const Duration(hours: 1);
  });
  tearDown(() => DemoOrder.step = const Duration(seconds: 15));

  test('addresses: one saved, add, refuse an empty one, remove', () async {
    var list = jsonDecode((await DemoServer.get('/me/addresses'))!.body);
    expect((list['addresses'] as List).single['isDefault'], true);
    await expectLater(
      DemoServer.post('/me/addresses', {'line1': ' '}),
      throwsA(isA<ApiException>().having((e) => e.statusCode, 'status', 400)),
    );
    final add = await DemoServer.post('/me/addresses', {
      'label': 'Work',
      'line1': '4 Ring Road',
      'area': 'Cantonments',
      'city': 'Accra',
    });
    expect(add!.statusCode, 201);
    final saved = SavedAddress.fromJson(
      Map<String, dynamic>.from(jsonDecode(add.body)['address'] as Map),
    );
    expect(saved.oneLine, '4 Ring Road, Cantonments, Accra');
    await DemoServer.delete('/me/addresses/${saved.id}');
    list = jsonDecode((await DemoServer.get('/me/addresses'))!.body);
    expect(list['addresses'], hasLength(1));
  });

  test(
    'a delivery needs one of my addresses, and the store must deliver',
    () async {
      await expectLater(
        DemoServer.post('/storefront/retail-001/checkout', {
          'fulfilment': 'DELIVERY',
          'items': [
            {'productId': 'prod-tshirt', 'quantity': 1},
          ],
        }),
        throwsA(
          isA<ApiException>().having((e) => e.code, 'code', 'ADDRESS_REQUIRED'),
        ),
      );
      await expectLater(
        DemoServer.post('/storefront/retail-002/checkout', {
          'fulfilment': 'DELIVERY',
          'addressId': 'addr-1',
          'items': [
            {'productId': 'prod-tshirt', 'quantity': 1},
          ],
        }),
        throwsA(
          isA<ApiException>().having(
            (e) => e.code,
            'code',
            'DELIVERY_NOT_OFFERED',
          ),
        ),
      );
      final both = jsonDecode(
        (await DemoServer.get(
          '/storefront/retail-001/fulfilment-options',
        ))!.body,
      );
      expect(both['options'], {'pickup': true, 'delivery': true});
    },
  );

  test('an unpaid order has no steps done and no code', () async {
    final o = await _checkout(fulfilment: 'PICKUP');
    final v = await _mine(o['id'] as String);
    expect(v.payment, 'WAITING');
    expect(v.pickupCode, isNull);
    expect(v.steps.where((s) => s.done), isEmpty);
  });

  test(
    'a paid pickup order moves placed, accepted, packed, ready; handover needs the code',
    () async {
      final o = await _checkout(fulfilment: 'PICKUP');
      final id = o['id'] as String;
      await _fund(o);
      var v = await _mine(id);
      expect(v.stage, 'PLACED');
      expect(v.pickupCode, hasLength(6));
      expect(v.canHandOver, isFalse);

      // The store works its way through the steps.
      for (final next in ['ACCEPTED', 'PACKED', 'READY']) {
        await DemoServer.post('/business-os/shop/orders/$id/stage', {
          'stage': next,
        });
      }
      await expectLater(
        DemoServer.post('/business-os/shop/orders/$id/stage', {
          'stage': 'READY',
        }),
        throwsA(isA<ApiException>().having((e) => e.statusCode, 'status', 409)),
      );
      v = await _mine(id);
      expect(v.stage, 'READY');
      final staff = await _staff(id);
      expect(staff.canHandOver, isTrue);
      expect(staff.pickupCode, isNull, reason: 'the code is the customer\'s');

      await expectLater(
        DemoServer.post('/business-os/shop/orders/$id/handover', {
          'code': '000000',
        }),
        throwsA(
          isA<ApiException>().having(
            (e) => e.code,
            'code',
            'PICKUP_CODE_MISMATCH',
          ),
        ),
      );
      final done = await DemoServer.post(
        '/business-os/shop/orders/$id/handover',
        {'code': v.pickupQr},
      );
      expect(done!.statusCode, 200);
      v = await _mine(id);
      expect(v.handedOver, isTrue);
      expect(v.pickupCode, isNull);
      final status = jsonDecode(
        (await DemoServer.get('/storefront/me/orders/$id'))!.body,
      );
      expect(status['data']['order']['status'], 'DELIVERED');
    },
  );

  test('five wrong codes lock the handover until a new code is made', () async {
    final o = await _checkout(fulfilment: 'PICKUP');
    final id = o['id'] as String;
    await _fund(o);
    for (final next in ['ACCEPTED', 'PACKED', 'READY']) {
      await DemoServer.post('/business-os/shop/orders/$id/stage', {
        'stage': next,
      });
    }
    for (var i = 0; i < 5; i++) {
      await expectLater(
        DemoServer.post('/business-os/shop/orders/$id/handover', {
          'code': '111111',
        }),
        throwsA(
          isA<ApiException>().having(
            (e) => e.code,
            'code',
            i == 4 ? 'PICKUP_LOCKED' : 'PICKUP_CODE_MISMATCH',
          ),
        ),
      );
    }
    expect((await _staff(id)).canRelease, isFalse);
    expect((await _staff(id)).pickupLocked, isTrue);
    var v = await _mine(id);
    expect(v.pickupLocked, isTrue);
    await expectLater(
      DemoServer.post('/business-os/shop/orders/$id/handover', {
        'code': v.pickupCode,
      }),
      throwsA(
        isA<ApiException>().having((e) => e.code, 'code', 'PICKUP_LOCKED'),
      ),
    );
    final fresh = await DemoServer.post('/me/shop-orders/$id/pickup-code', {});
    expect(fresh!.statusCode, 200);
    v = await _mine(id);
    expect(v.pickupLocked, isFalse);
    expect((await _staff(id)).canRelease, isTrue);
    final ok = await DemoServer.post('/business-os/shop/orders/$id/handover', {
      'code': v.pickupCode,
    });
    expect(ok!.statusCode, 200);
  });

  test(
    'a delivery goes out for delivery and arrives by itself, then the member can say got it',
    () async {
      DemoOrder.step = const Duration(milliseconds: 40);
      final o = await _checkout(fulfilment: 'DELIVERY', addressId: 'addr-1');
      final id = o['id'] as String;
      await _fund(o);
      var v = await _mine(id);
      expect(v.isDelivery, isTrue);
      expect(v.deliveryAddress!.line1, '12 Oxford Street');
      await Future<void>.delayed(const Duration(milliseconds: 140));
      v = await _mine(id);
      expect(v.stage, 'OUT_FOR_DELIVERY');
      await Future<void>.delayed(const Duration(milliseconds: 120));
      v = await _mine(id);
      expect(v.stage, 'HANDED_OVER');
      final got = await DemoServer.post('/escrow/satisfy', {
        'escrowId': o['escrow']['id'],
      });
      expect(got!.statusCode, 200);
    },
  );

  test('a problem report freezes the steps', () async {
    final o = await _checkout(fulfilment: 'PICKUP');
    final id = o['id'] as String;
    await _fund(o);
    await DemoServer.post('/escrow/dispute', {'escrowId': o['escrow']['id']});
    final v = await _mine(id);
    expect(v.status, 'DISPUTED');
    expect(v.nextStages, isEmpty);
    await expectLater(
      DemoServer.post('/business-os/shop/orders/$id/stage', {
        'stage': 'ACCEPTED',
      }),
      throwsA(isA<ApiException>().having((e) => e.statusCode, 'status', 409)),
    );
  });

  test('the finished order in the history reads as handed over', () async {
    final v = await _mine('ord-demo-h2');
    expect(v.stage, 'HANDED_OVER');
    expect(v.pickupCode, isNull);
  });
}
