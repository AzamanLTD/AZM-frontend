import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';

import 'package:azaman/azaman_id/azaman_id_repository.dart';
import 'package:azaman/demo/demo_server.dart';
import 'package:azaman/demo/demo_state.dart';
import 'package:azaman/services/api_client.dart';

void main() {
  setUp(() => DemoState.instance.reset());

  test('profile parses into the Azaman ID card', () async {
    final res = await DemoServer.get('/users/profile');
    final card = parseAzamanIdProfile(jsonDecode(res!.body));
    expect(card.azamanNumber, 'AZM-000123456');
    expect(card.name, 'Kwame Mensah');
    expect(card.discoverable, true);
  });

  test('discoverable is kept by the server', () async {
    final res = await DemoServer.put('/users/discoverable', {'enabled': false});
    expect(jsonDecode(res!.body)['data']['discoverable'], false);
    final card = parseAzamanIdProfile(
      jsonDecode((await DemoServer.get('/users/profile'))!.body),
    );
    expect(card.discoverable, false);
  });

  test('lookup: found, own number, nobody', () async {
    final ok = await DemoServer.get('/users/lookup/AZM-000234567');
    expect(parseAzamanIdLookup(jsonDecode(ok!.body)).name, 'Bella Owusu');
    await expectLater(
      DemoServer.get('/users/lookup/AZM-000123456'),
      throwsA(isA<ApiException>().having((e) => e.code, 'c', 'AZAMAN_ID_SELF')),
    );
    await expectLater(
      DemoServer.get('/users/lookup/AZM-999999999'),
      throwsA(isA<ApiException>().having((e) => e.statusCode, 's', 404)),
    );
  });
}
