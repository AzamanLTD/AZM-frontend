import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

import 'package:azaman/demo/demo_server.dart';
import 'package:azaman/demo/demo_state.dart';
import 'package:azaman/services/api_client.dart';

void main() {
  setUp(() => DemoState.instance.reset());

  test(
    'launch edition starts off in demo and the switch turns it on',
    () async {
      var res = await DemoServer.get('/config/launch-edition');
      var body = jsonDecode(res!.body) as Map;
      expect(body['launchEdition'], false);
      expect(body['lockedFeatures'], isEmpty);

      DemoState.instance.launchEdition = true;
      res = await DemoServer.get('/config/launch-edition');
      body = jsonDecode(res!.body) as Map;
      expect(body['launchEdition'], true);
      expect((body['lockedFeatures'] as List), contains('wallet_tools'));
    },
  );

  test(
    'early access: 201 first time, 200 already joined, listed in mine',
    () async {
      final first = await DemoServer.post('/early-access', {'feature': 'susu'});
      expect(first!.statusCode, 201);
      final again = await DemoServer.post('/early-access', {'feature': 'susu'});
      expect(again!.statusCode, 200);
      expect(jsonDecode(again.body)['alreadyJoined'], true);
      final mine = await DemoServer.get('/early-access/mine');
      expect(jsonDecode(mine!.body)['features'], ['susu']);
    },
  );

  test('unknown feature is refused', () async {
    expect(
      () => DemoServer.post('/early-access', {'feature': 'nope'}),
      throwsA(isA<ApiException>()),
    );
  });

  test('fail next change fails once, reads unaffected', () async {
    DemoState.instance.failNext = true;
    await DemoServer.get('/config/launch-edition');
    expect(DemoState.instance.failNext, true);
    await expectLater(
      DemoServer.post('/early-access', {'feature': 'bills'}),
      throwsA(isA<ApiException>().having((e) => e.statusCode, 'status', 503)),
    );
    final ok = await DemoServer.post('/early-access', {'feature': 'bills'});
    expect(ok!.statusCode, 201);
  });

  test('flaky fails every third change; offline fails everything', () async {
    DemoState.instance.network = DemoNetwork.flaky;
    await DemoServer.post('/early-access', {'feature': 'save'});
    await DemoServer.post('/early-access', {'feature': 'susu'});
    await expectLater(
      DemoServer.post('/early-access', {'feature': 'bills'}),
      throwsA(isA<ApiException>()),
    );
    DemoState.instance.network = DemoNetwork.offline;
    await expectLater(
      DemoServer.get('/config/launch-edition'),
      throwsA(isA<http.ClientException>()),
    );
  });

  test('reset forgets everything', () async {
    await DemoServer.post('/early-access', {'feature': 'send'});
    DemoState.instance.reset();
    final mine = await DemoServer.get('/early-access/mine');
    expect(jsonDecode(mine!.body)['features'], isEmpty);
  });
}
