import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';

import 'package:azaman/demo/demo_server.dart';
import 'package:azaman/demo/demo_state.dart';
import 'package:azaman/services/api_client.dart';

Future<double> _balance() async {
  final b = jsonDecode((await DemoServer.get('/auth/me/1'))!.body);
  return (b['user']['availableBalance'] as num).toDouble();
}

void main() {
  setUp(() => DemoState.instance.reset());

  test('stations list prices and pumps', () async {
    final r = jsonDecode((await DemoServer.get('/demo/fuel/stations'))!.body);
    expect((r['stations'] as List), hasLength(4));
    // Which pumps are in use and the wallet in cedi come with the list.
    expect((r['stations'] as List).first['busy'], [2, 5, 6]);
    expect(double.tryParse('${r['walletGhs']}'), isNotNull);
  });

  test('a pump in use is refused and nothing is charged', () async {
    final before = await _balance();
    await expectLater(
      DemoServer.post('/demo/fuel/pay', {
        'stationId': 'fuel-1',
        'pump': 2,
        'fuel': 'PETROL',
        'amountGhs': '50',
      }),
      throwsA(isA<ApiException>()),
    );
    expect(await _balance(), before);
  });

  test(
    'paying at a pump charges after the answer and returns litres',
    () async {
      final before = await _balance();
      final r = jsonDecode(
        (await DemoServer.post('/demo/fuel/pay', {
          'stationId': 'fuel-1',
          'pump': 3,
          'fuel': 'PETROL',
          'amountGhs': '149.90',
        }))!.body,
      );
      expect(r['receipt']['litres'], '10.00');
      expect(r['receipt']['paidAt'], isNotNull);
      expect(double.tryParse('${r['receipt']['walletGhs']}'), isNotNull);
      expect(await _balance(), lessThan(before));
    },
  );

  test('a pump that does not exist and a tiny fill are refused', () async {
    await expectLater(
      DemoServer.post('/demo/fuel/pay', {
        'stationId': 'fuel-2',
        'pump': 9,
        'fuel': 'PETROL',
        'amountGhs': '50',
      }),
      throwsA(isA<ApiException>()),
    );
    await expectLater(
      DemoServer.post('/demo/fuel/pay', {
        'stationId': 'fuel-2',
        'pump': 1,
        'fuel': 'LPG',
        'amountGhs': '50',
      }),
      throwsA(isA<ApiException>()),
    );
  });
}
