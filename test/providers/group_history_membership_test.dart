import 'dart:async';
import 'dart:convert';

import 'package:azaman/models/chat_message.dart';
import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/providers/premium_chat_provider.dart';
import 'package:azaman/providers/group_chat_provider.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/services/direct_history.dart';
import 'package:azaman/services/socket_service.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../support/chat_server_fake.dart';

Map<String, dynamic> _group(String id, {Map<String, dynamic>? changes}) => {
  'id': id,
  'name': 'Book club',
  'status': 'ACTIVE',
  'members': [
    {
      'id': 'member-1',
      'userId': me,
      'joinedAt': '2026-10-01T11:00:00.000Z',
      ...?changes,
    },
  ],
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(sqfliteFfiInit);
  late Future<http.Response> Function(http.Request) answer;
  http.runWithClient(() => apiClient, () => MockClient((req) => answer(req)));
  late Database db;
  late DirectHistory history;
  late ProviderContainer container;
  late FakeChatSocket socket;
  http.Response response(Object body, [int status = 200]) =>
      http.Response(jsonEncode(body), status);
  Future<List<ChatMessage>> read(String id) =>
      history.restoreGroup('7', id, 'member');
  setUp(() async {
    socket = prepareChat();
    useSecureStorage({});
    db = await databaseFactoryFfi.openDatabase(inMemoryDatabasePath);
    history = DirectHistory(database: db);
    container = ProviderContainer(
      overrides: [
        authProvider.overrideWith((ref) => SignedInMember()),
        directHistoryProvider.overrideWithValue(history),
      ],
    );
    for (final id in ['one', 'two']) {
      await history.saveGroup('7', id, 'member', [
        ChatMessage(
          id: 'message',
          localId: 'local',
          senderId: '2',
          isMe: false,
          text: 'received',
          kind: MessageKind.text,
          status: MessageStatus.delivered,
          timestamp: timeOf(1),
        ),
      ]);
      expect(await read(id), hasLength(1));
    }
  });
  tearDown(() async {
    container.dispose();
    SocketService.instance.rawSocketForTesting = null;
    await db.close();
  });

  test(
    'group messages reopen from the saved inbox before history responds and vanish on removal',
    () async {
      const params = ChatContextParams(
        context: ChatContext.group,
        contextId: 'g1',
      );
      final chat = premiumChatProvider(params);
      answer = (req) async => req.url.path.endsWith('/messages')
          ? response({
              'messages': [row(2), row(1)],
            })
          : response({
              'success': true,
              'groups': [_group('g1')],
            });
      await container.read(groupListProvider.future);
      container.listen(chat, (_, __) {});
      for (int i = 0; i < 50 && container.read(chat).isLoading; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
      expect(container.read(chat).messages.map((m) => m.id), ['m2', 'm1']);
      expect((await history.savedGroups('7')).single.name, 'Book club');
      expect((await history.deviceUsage('7'))?.messages, 2);
      container.dispose();
      container = ProviderContainer(
        overrides: [
          authProvider.overrideWith((ref) => SignedInMember()),
          directHistoryProvider.overrideWithValue(DirectHistory(database: db)),
        ],
      );
      final gate = Completer<http.Response>();
      answer = (req) async => gate.future;
      expect(
        (await container.read(offlineGroupsProvider.future)).single.thread,
        'g1',
      );
      container.listen(chat, (_, __) {});
      for (int i = 0; i < 50 && container.read(chat).messages.isEmpty; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
      expect(container.read(chat).messages.map((m) => m.id), ['m2', 'm1']);
      expect(container.read(chat).isLoading, isTrue);
      socket.receive('group_changed', {'groupId': 'g1', 'member': false});
      expect(container.read(chat).messages, isEmpty);
      gate.complete(
        response({
          'success': true,
          'groups': [_group('g1')],
          'messages': [row(3)],
        }),
      );
      await container.read(groupListProvider.future);
      await Future<void>.delayed(const Duration(milliseconds: 30));
      expect(container.read(chat).messages, isEmpty);
      expect(
        await container.read(directHistoryProvider).savedGroups('7'),
        isEmpty,
      );
    },
  );

  for (final event in ['message_deleted', 'message_edited']) {
    test(
      'a closed group drops stale text after $event without a room ID',
      () async {
        answer = (_) async => response({
          'groups': [_group('one'), _group('two')],
        });
        await container.read(groupListProvider.future);
        socket.receive(event, {'context': 'direct', 'messageId': 'message'});
        expect(await read('one'), hasLength(1));
        final pending = read('one');
        socket.receive(event, {'context': 'group', 'messageId': 'message'});
        expect(await pending, isEmpty);
        expect(await read('one'), isEmpty);
      },
    );
  }

  test('membership uses a real join instant, even on a reused record', () {
    String? token(Map<String, dynamic> group) => GroupSummary.fromJson(
      group,
    ).copyWith(muted: true).historyMembership('7');
    final original = token(_group('one'));
    expect(original, 'member-1:2026-10-01T11:00:00.000Z');
    expect(
      token(_group('one', changes: {'joinedAt': '2026-10-01T12:00:00+01:00'})),
      original,
    );
    expect(
      token(_group('one', changes: {'joinedAt': '2026-10-01T12:01:00+01:00'})),
      isNot(original),
    );
    for (final changes in <Map<String, dynamic>>[
      {'joinedAt': null},
      {'joinedAt': '2026-02-31T12:00:00Z'},
      {'joinedAt': '2026-10-01T11:00:00'},
      {'id': ''},
      {'userId': 8},
      {'userId': '7'},
      {'removedAt': 'broken'},
      {'removedAt': '2026-10-05T11:00:00Z'},
    ]) {
      expect(token(_group('one', changes: changes)), isNull);
    }
    for (final changes in <Map<String, dynamic>>[
      {'status': 'INACTIVE'},
      {'status': null},
      {'disappearAfterSeconds': 60},
      {'susuGroupId': 'bound'},
      {'susuGroup': <String, dynamic>{}},
    ]) {
      expect(token({..._group('one'), ...changes}), isNull);
    }
  });

  test('only a complete list can remove missing memberships', () async {
    for (final data in [
      {'success': true},
      {'success': false, 'groups': []},
      {'success': true, 'groups': [], 'hasMore': true},
      {
        'success': true,
        'groups': [_group('')],
      },
      {'groups': []},
    ]) {
      answer = (_) async => response(data);
      await container.refresh(groupListProvider.future);
      expect(await read('two'), hasLength(1));
    }
    answer = (_) async => response({
      'success': true,
      'groups': [_group('one')],
    });
    await container.refresh(groupListProvider.future);
    expect(await read('one'), hasLength(1));
    expect(await read('two'), isEmpty);
    answer = (_) async => response({'success': true, 'groups': []});
    await container.refresh(groupListProvider.future);
    expect(await read('one'), isEmpty);
  });

  test('a list in flight cannot prune after a live change', () async {
    final request = Completer<http.Response>();
    answer = (_) => request.future;
    final loading = container.read(groupListProvider.future);
    socket.receive('group_changed', {'groupId': 'one', 'member': false});
    request.complete(
      response({
        'success': true,
        'groups': [_group('one')],
      }),
    );
    expect(await loading, isEmpty);
    expect(await read('one'), isEmpty);
    expect(await read('two'), hasLength(1));
  });

  test(
    'confirmed leave erases that group even without a socket echo',
    () async {
      answer = (_) async => response({'success': true});
      await container.read(groupActionsProvider).leave('one');
      await container.read(groupListProvider.future);
      expect(await read('one'), isEmpty);
      expect(await read('two'), hasLength(1));
    },
  );

  for (final code in [403, 404, 500]) {
    test('group detail refusal $code only erases on denied access', () async {
      answer = (_) async => response({'success': false}, code);
      await expectLater(
        container.read(groupDetailProvider('one').future),
        throwsA(isA<ApiException>()),
      );
      expect(await read('one'), code == 500 ? hasLength(1) : isEmpty);
      expect(await read('two'), hasLength(1));
    });
  }
}
