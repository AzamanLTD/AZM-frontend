// Block and report against the demo server: kept for the session, and read back
// the way the real server would say it.
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';

import 'package:azaman/demo/demo_server.dart';
import 'package:azaman/demo/demo_state.dart';
import 'package:azaman/safety/safety_service.dart';
import 'package:azaman/services/api_client.dart';

void main() {
  setUp(() => DemoState.instance.reset());

  Future<Map<String, dynamic>> read(String path) async =>
      jsonDecode((await DemoServer.get(path))!.body) as Map<String, dynamic>;

  Future<List<int>> blocked() async => [
    for (final row in (await read('/blocks'))['blocks'] as List)
      BlockedPerson.fromJson(row)!.id,
  ];

  test('blocking and unblocking, twice each', () async {
    expect(await blocked(), isEmpty);
    for (var i = 0; i < 2; i++) {
      final res = await DemoServer.post('/blocks', {'userId': 2});
      expect(jsonDecode(res!.body)['blocked'], isTrue);
    }
    await DemoServer.post('/blocks', {'userId': 3});
    expect(await blocked(), [3, 2]);
    final bella = (await read('/blocks'))['blocks'].last['user'] as Map;
    expect(bella['username'], 'Bella');

    for (var i = 0; i < 2; i++) {
      final res = await DemoServer.delete('/blocks/2');
      expect(jsonDecode(res!.body)['blocked'], isFalse);
    }
    expect(await blocked(), [3]);
  });

  test('the friend row says it and the stories go', () async {
    Future<Object?> bella() async =>
        ((await read('/friends'))['friends'] as List).firstWhere(
          (f) => f['friend']['id'] == 2,
        )['blockedByMe'];
    Future<bool> hasStories() async =>
        ((await read('/stories/feed'))['groups'] as List).any(
          (g) => g['authorId'] == 2,
        );
    expect(await bella(), isFalse);
    expect(await hasStories(), isTrue);
    await DemoServer.post('/blocks', {'userId': 2});
    expect(await bella(), isTrue);
    expect(await hasStories(), isFalse);
  });

  test('the same report twice is one report', () async {
    const body = {'targetType': 'STORY', 'targetId': 's-1', 'reason': 'SPAM'};
    final first = await DemoServer.post('/reports', body);
    final second = await DemoServer.post('/reports', body);
    expect(first!.statusCode, 201);
    expect(second!.statusCode, 200);
    expect(
      jsonDecode(second.body)['report']['id'],
      jsonDecode(first.body)['report']['id'],
    );
  });

  test('a report without a known reason is refused', () async {
    Future<void> send() async {
      await DemoServer.post('/reports', {
        'targetType': 'STORY',
        'targetId': 's-1',
        'reason': 'BORING',
      });
    }

    await expectLater(send(), throwsA(isA<ApiException>()));
  });
}
