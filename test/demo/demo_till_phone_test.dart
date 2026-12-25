import 'dart:convert';

import 'package:azaman/demo/demo_server.dart';
import 'package:azaman/demo/demo_state.dart';
import 'package:azaman/demo/handlers/till_phone_handlers.dart';
import 'package:azaman/till_phone/till_phone_data.dart';
import 'package:flutter_test/flutter_test.dart';

Future<dynamic> _get(String path) async =>
    jsonDecode((await DemoServer.get(path))!.body);
Future<TillBasket> _basket([String id = 'demo-basket-1']) async =>
    TillBasket.read((await _get('/me/till-baskets/$id'))['basket'])!;
void _wait(int seconds) => DemoTillClock.ahead += Duration(seconds: seconds);

void main() {
  setUp(() {
    DemoState.instance.reset();
    DemoTillClock.ahead = Duration.zero;
  });
  tearDown(() => DemoTillClock.ahead = Duration.zero);

  test('the code, a basket that grows, and a receipt that adds up', () async {
    await DemoServer.post('/me/shopping-code', {});
    expect((await _get('/me/till-baskets'))['baskets'], isEmpty);
    _wait(10);
    expect((await _basket()).lines, hasLength(1));
    _wait(9);
    expect((await _basket()).lines, hasLength(4));
    _wait(4);
    final late = await _basket();
    expect(late.lines, hasLength(3));
    expect(late.takenOff.single.name, 'Bath soap');
    expect(late.total, '129.00');
    _wait(8);
    final done = await _basket();
    expect(done.stage, BasketStage.done);
    expect((await _get('/me/till-baskets'))['baskets'], isEmpty);
    final receipt = TillReceipt.read(
      (await _get('/me/till-receipts/${done.orderId}'))['receipt'],
    );
    expect(
      (receipt.total, receipt.given, receipt.change),
      ('129.00', '150.00', '21.00'),
    );
    expect((await _get('/me/till-receipts'))['receipts'], hasLength(2));
  });

  test('"not mine" ends it and leaves no receipt', () async {
    await DemoServer.post('/me/shopping-code', {});
    _wait(10);
    await DemoServer.post('/me/till-baskets/demo-basket-1/not-mine', {});
    _wait(60);
    expect((await _basket()).stage, BasketStage.closed);
    expect((await _get('/me/till-receipts'))['receipts'], hasLength(1));
  });

  test('a scanned receipt is kept, and can be taken off again', () async {
    final seen = TillReceipt.read(
      (await _get('/public/receipts/x'))['receipt'],
    );
    expect(seen.kept, isFalse);
    await DemoServer.post('/me/till-receipts/keep', {'link': 'x'});
    expect((await _get('/me/till-receipts'))['receipts'], hasLength(2));
    await DemoServer.delete('/me/till-receipts/${seen.orderId}');
    expect((await _get('/me/till-receipts'))['receipts'], hasLength(1));
  });
}
