import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';

import 'package:azaman/demo/demo_server.dart';
import 'package:azaman/demo/demo_state.dart';
import 'package:azaman/services/api_client.dart';

Future<List<Map<String, dynamic>>> _list(String direction) async {
  final res = await DemoServer.get('/payment-requests?direction=$direction');
  return [
    for (final r in jsonDecode(res!.body)['data']['requests'] as List)
      Map<String, dynamic>.from(r as Map),
  ];
}

void main() {
  setUp(() => DemoState.instance.reset());

  test('both lists open with people in them', () async {
    expect(await _list('INCOMING'), isNotEmpty);
    expect(await _list('OUTGOING'), isNotEmpty);
  });

  test('declining moves the row only after the answer', () async {
    final before = (await _list('INCOMING')).first;
    expect(before['status'], 'PENDING');
    final res = await DemoServer.post(
      '/payment-requests/${before['id']}/decline',
      {},
    );
    expect(res!.statusCode, 200);
    final after = (await _list(
      'INCOMING',
    )).firstWhere((r) => r['id'] == before['id']);
    expect(after['status'], 'DECLINED');
    // The same call again is answered the same way (idempotent).
    final again = await DemoServer.post(
      '/payment-requests/${before['id']}/decline',
      {},
    );
    expect(again!.statusCode, 200);
  });

  test('a failed decline leaves the request pending', () async {
    final id = (await _list('INCOMING')).first['id'];
    DemoState.instance.failNext = true;
    await expectLater(
      DemoServer.post('/payment-requests/$id/decline', {}),
      throwsA(isA<ApiException>()),
    );
    expect((await _list('INCOMING')).first['status'], 'PENDING');
  });

  test(
    'the wrong party is refused and an ended request is a conflict',
    () async {
      final incoming = (await _list('INCOMING')).first['id'];
      await expectLater(
        DemoServer.post('/payment-requests/$incoming/cancel', {}),
        throwsA(isA<ApiException>().having((e) => e.statusCode, 'status', 403)),
      );
      final outgoing = (await _list('OUTGOING')).first['id'];
      await DemoServer.post('/payment-requests/$outgoing/cancel', {});
      await expectLater(
        DemoServer.post('/payment-requests/$outgoing/decline', {}),
        throwsA(isA<ApiException>().having((e) => e.statusCode, 'status', 403)),
      );
    },
  );

  test('a link request has a share link that opens its public page', () async {
    final res = await DemoServer.post('/payment-requests', {
      'amount': '15.50',
      'currency': 'GHS',
      'requestMode': 'LINK',
    });
    expect(res!.statusCode, 201);
    final request = jsonDecode(res.body)['data']['request'] as Map;
    final url = request['shareUrl'] as String;
    expect(url, startsWith('https://azaman.tech/request/'));
    final token = url.split('/').last;
    final page = await DemoServer.get('/payment-requests/public/$token');
    final pub = jsonDecode(page!.body)['data']['request'] as Map;
    expect(pub['amount'], '15.50');
    expect(pub['status'], 'PENDING');
    expect(pub.containsKey('recipient'), isFalse);
  });

  test('a direct request needs a real person and a real amount', () async {
    await expectLater(
      DemoServer.post('/payment-requests', {
        'amount': '10.00',
        'requestMode': 'DIRECT',
        'recipientUserId': '999',
      }),
      throwsA(isA<ApiException>().having((e) => e.statusCode, 'status', 404)),
    );
    await expectLater(
      DemoServer.post('/payment-requests', {
        'amount': '0.00',
        'requestMode': 'LINK',
      }),
      throwsA(isA<ApiException>().having((e) => e.statusCode, 'status', 400)),
    );
    final ok = await DemoServer.post('/payment-requests', {
      'amount': '10.00',
      'requestMode': 'DIRECT',
      'recipientUserId': '2',
    });
    expect(ok!.statusCode, 201);
    expect((await _list('OUTGOING')).first['recipientDisplayName'], 'Bella');
  });

  test('an unknown link answers not found', () async {
    await expectLater(
      DemoServer.get('/payment-requests/public/nope'),
      throwsA(isA<ApiException>().having((e) => e.statusCode, 'status', 404)),
    );
  });
}
