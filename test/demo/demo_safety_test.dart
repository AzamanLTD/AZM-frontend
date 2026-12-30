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

  test(
    'returning from a chat keeps archive and mute separate until reset',
    () async {
      Future<Map> first() async =>
          ((await read('/friends'))['friends'] as List).first as Map;
      final id = (await first())['friendshipId'];
      final path = '/friends/$id/chat-preferences';
      expect((await DemoServer.put(path, {'archived': true}))!.statusCode, 200);
      expect((await first())['archived'], isTrue);
      expect((await first())['muted'], isNot(true));
      await DemoServer.put(path, {'muted': true});
      await DemoServer.put(path, {'archived': false});
      expect((await first())['archived'], isFalse);
      expect((await first())['muted'], isTrue);
      await expectLater(
        DemoServer.put(path, {'muted': 'false'}),
        throwsA(isA<ApiException>().having((e) => e.statusCode, 'status', 400)),
      );
      expect((await first())['muted'], isTrue);
      DemoState.instance.reset();
      expect((await first())['muted'], isNot(true));
    },
  );

  test(
    'group preferences survive a refresh without affecting friends',
    () async {
      Future<Map> group() async =>
          ((await read('/group-chats'))['groups'] as List).first as Map;
      final id = (await group())['id'];
      final path = '/group-chats/$id/chat-preferences';
      expect((await DemoServer.put(path, {'archived': true}))!.statusCode, 200);
      expect((await group())['archived'], isTrue);
      expect((await group())['muted'], isNot(true));
      await expectLater(
        DemoServer.put('/friends/$id/chat-preferences', {'muted': true}),
        throwsA(isA<ApiException>().having((e) => e.statusCode, 'status', 404)),
      );
      expect((await group())['muted'], isNot(true));
    },
  );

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
