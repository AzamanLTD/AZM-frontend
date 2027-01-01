// What the app does with a group's live news and refusals: the chat list row
// moves with every message, an open chat hears only its own typing, and a
// member who is out of the group is told so.
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:azaman/models/chat_message.dart';
import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/providers/group_chat_provider.dart';
import 'package:azaman/providers/premium_chat_provider.dart';
import 'package:azaman/screens/group_chat/group_chat_screen.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/services/socket_service.dart';
import 'package:azaman/widgets/inbox/inbox_entry.dart';
import 'package:azaman/widgets/premium_chat_input.dart';
import 'package:azaman/widgets/premium_message_bubble.dart';

import '../support/chat_server_fake.dart';

const _params = ChatContextParams(context: ChatContext.group, contextId: 'g1');

/// The answers of the group routes, by path. A status other than 200 is a
/// refusal.
late Map<String, (int, Object)> _answers;
late List<String> _asked;

Map<String, dynamic> _member(int id, String? username) => {
  'id': 'm$id',
  'userId': id,
  'role': 'MEMBER',
  'user': {'id': id, 'username': username},
};

Map<String, dynamic> _latest(
  String id,
  String text,
  int minute, {
  int from = 2,
  String type = 'TEXT',
}) => {
  'id': id,
  'messageType': type,
  'content': text,
  'createdAt': timeOf(minute).toIso8601String(),
  'senderId': from,
  'senderUsername': from == me ? 'me' : 'ama',
};

Map<String, dynamic> _group(String id, {Map? latest, int? unread}) => {
  'id': id,
  'name': 'Group $id',
  'members': [_member(me, 'me'), _member(2, 'ama')],
  'updatedAt': timeOf(0).toIso8601String(),
  'latestMessage': ?latest,
  'unreadCount': ?unread,
};

void main() {
  late FakeChatSocket socket;

  http.runWithClient(
    () => apiClient,
    () => MockClient((request) async {
      final path = request.url.path.split('/group-chats').last;
      _asked.add('${request.method} $path');
      final (status, body) = _answers[path] ?? (200, {'success': true});
      return http.Response(
        jsonEncode(body),
        status,
        headers: const {'content-type': 'application/json; charset=utf-8'},
      );
    }),
  );

  setUp(() {
    useSecureStorage({});
    _asked = [];
    _answers = {};
    socket = FakeChatSocket();
    SocketService.instance.rawSocketForTesting = socket;
  });
  tearDown(() => SocketService.instance.rawSocketForTesting = null);

  ProviderContainer container() {
    final c = ProviderContainer(
      overrides: [authProvider.overrideWith((ref) => SignedInMember())],
    );
    addTearDown(c.dispose);
    return c;
  }

  group('the chat list', () {
    late ProviderContainer c;
    List<GroupSummary> rows() => c.read(groupListProvider).requireValue;

    Future<void> read(List<Map<String, dynamic>> groups) async {
      _answers[''] = (200, {'groups': groups});
      c = container();
      await c.read(groupListProvider.future);
    }

    test('the three latest writers move once per eligible message', () async {
      await read([
        {
          ..._group('g1', latest: _latest('m1', 'hello', 1)),
          'members': [
            _member(2, 'ama'),
            _member(31, 'kojo'),
            _member(32, 'efua'),
            _member(33, 'kwame'),
          ],
          'recentSenderIds': [2, 31, 32],
        },
      ]);
      void send(int from, int minute, {String type = 'TEXT'}) =>
          socket.receive('group_activity', {
            'groupId': 'g1',
            'latestMessage': _latest(
              'm$minute',
              'hi',
              minute,
              from: from,
              type: type,
            ),
          });
      expect(rows().single.recentSenderIds, [2, 31, 32]);
      send(32, 3);
      send(32, 3);
      send(31, 2);
      expect(rows().single.recentSenderIds, [32, 2, 31]);
      send(33, 4);
      send(33, 5);
      send(31, 6, type: 'SYSTEM');
      send(31, 7, type: 'DISAPPEARING');
      send(88, 8);
      expect(rows().single.recentSenderIds, [33, 32, 2]);
    });

    test('a message moves the row, counts it, and tells who wrote', () async {
      await read([
        _group('g1', latest: _latest('a', 'old', 1), unread: 1),
        _group('g2', latest: _latest('b', 'newer', 2), unread: 0),
      ]);
      socket.receive('group_activity', {
        'groupId': 'g1',
        'latestMessage': _latest('c', 'on my way', 5),
      });
      final sorted = [for (final g in rows()) InboxEntry.fromGroup(g)]
        ..sort(InboxEntry.compare);
      expect(sorted.first.id, 'g1');
      expect(sorted.first.preview, 'ama: on my way');
      expect(sorted.first.unread, 2);
    });

    test('the inbox uses bound member IDs before a reused handle', () async {
      await read([
        _group(
          'g1',
          latest: {
            ..._latest('a', 'Hello @ama', 1),
            'metadata': {
              'mentionsV1': [
                {'userId': 7, 'handle': 'ama'},
              ],
            },
          },
          unread: 1,
        ),
      ]);
      expect(
        InboxEntry.fromGroup(
          rows().first,
          currentUsername: 'ama',
          currentUserId: 9,
        ).mentioned,
        isFalse,
      );
      expect(
        InboxEntry.fromGroup(
          rows().first,
          currentUsername: 'renamed',
          currentUserId: 7,
        ).mentioned,
        isTrue,
      );
      socket.receive('group_activity', {
        'groupId': 'g1',
        'latestMessage': _latest('b', 'Email help@ama or ask @amanda', 2),
      });
      expect(
        InboxEntry.fromGroup(
          rows().first,
          currentUsername: 'ama',
          currentUserId: 9,
        ).mentioned,
        isFalse,
      );
    });

    test('my own message and a repeated event are not unread', () async {
      await read([_group('g1', latest: _latest('a', 'x', 1), unread: 0)]);
      final mine = {
        'groupId': 'g1',
        'latestMessage': _latest('b', 'hello', 2, from: me),
      };
      socket.receive('group_activity', mine);
      socket.receive('group_activity', mine);
      expect(rows().single.unread, 0);
      expect(InboxEntry.fromGroup(rows().single).preview, 'You: hello');
    });

    test('an unknown count stays unknown', () async {
      await read([_group('g1')]);
      socket.receive('group_activity', {
        'groupId': 'g1',
        'latestMessage': _latest('b', 'hi', 2),
      });
      expect(rows().single.unread, isNull);
    });

    test('a group this phone does not know is read from the server', () async {
      await read([_group('g1')]);
      _answers[''] = (
        200,
        {
          'groups': [_group('g1'), _group('new')],
        },
      );
      socket.receive('group_changed', {'groupId': 'new', 'member': true});
      await pumpEventQueue();
      expect(rows().map((g) => g.id), ['g1', 'new']);
    });

    test('a group this member is out of leaves the list at once', () async {
      await read([_group('g1'), _group('g2')]);
      socket.receive('group_changed', {'groupId': 'g1', 'member': false});
      expect(rows().map((g) => g.id), ['g2']);
    });

    test('reading the newest message clears the count', () async {
      await read([_group('g1', latest: _latest('a', 'x', 1), unread: 4)]);
      c.read(groupListProvider.notifier).seen('g1');
      expect(rows().single.unread, 0);
    });
  });

  group('an open chat', () {
    late ProviderContainer c;
    PremiumChatState chat() => c.read(premiumChatProvider(_params));

    Future<PremiumChatNotifier> open() async {
      _answers['/g1/messages-v2'] = (
        200,
        {
          'messages': [row(1), row(2, from: me)],
        },
      );
      _answers['/g1/messages'] = _answers['/g1/messages-v2']!;
      c = container();
      c.listen(premiumChatProvider(_params), (_, __) {});
      await pumpEventQueue();
      expect(chat().messages, hasLength(2));
      return c.read(premiumChatProvider(_params).notifier);
    }

    test('a group receipt binds a tag and an edit can remove it', () async {
      final notifier = await open();
      await notifier.sendTextMessage('Meet @ama');
      final draft = chat().messages.first;
      expect(draft.text, 'Meet @ama');
      expect(draft.metadata?['mentionsV1'], isNull);
      const bindings = [
        {'userId': 2, 'handle': 'ama'},
      ];
      socket.receive('message_ack', {
        'localId': draft.localId,
        'id': 'bound',
        'metadata': {'mentionsV1': bindings},
      });
      expect(chat().messages.first.metadata?['mentionsV1'], bindings);
      socket.receive('message_edited', {
        'context': 'group',
        'groupId': 'g1',
        'messageId': 'bound',
        'newContent': 'Meet later',
        'metadata': {'mentionsV1': []},
      });
      expect(chat().messages.first.metadata?['mentionsV1'], isEmpty);
      socket.receive('message_ack', {
        'localId': draft.localId,
        'id': 'bound',
        'metadata': {'mentionsV1': bindings},
      });
      expect(chat().messages.first.metadata?['mentionsV1'], isEmpty);
    });

    test('shows only the typing of its own chat', () async {
      await open();
      socket.receive('typing_started', {
        'userId': 2,
        'context': 'group',
        'contextId': 'g2',
      });
      socket.receive('typing_started', {
        'userId': 3,
        'context': 'friend',
        'contextId': 'g1',
      });
      socket.receive('group_typing_started', {'userId': 4, 'groupId': 'g2'});
      socket.receive('friend_typing', {'friendId': 5, 'isTyping': true});
      expect(chat().typingUserIds, isEmpty);
      socket.receive('typing_started', {
        'userId': 2,
        'context': 'group',
        'contextId': 'g1',
      });
      expect(chat().typingUserIds, {'2'});
    });

    test('a photo keeps the disappearing timer', () async {
      final notifier = await open();
      notifier.setDisappearTimer(60);
      await notifier.sendMediaMessage(
        mediaUrl: 'https://x/p.jpg',
        mediaType: 'image',
        messageType: 'IMAGE',
      );
      final sent = socket.sent.lastWhere((e) => e.$1 == 'send_group_message');
      expect((sent.$2 as Map)['disappearAfterSeconds'], 60);
    });

    test('a refused edit is told in plain words', () async {
      final notifier = await open();
      final told = <String>[];
      notifier.notices.listen(told.add);
      socket.receive('edit_error', {'reason': 'too_old', 'messageId': 'm2'});
      socket.receive('edit_error', {'reason': 'too_old', 'messageId': 'else'});
      await pumpEventQueue();
      expect(told, ['You can only edit a message for 15 minutes.']);
    });

    test('a delete shows only when the server says it happened', () async {
      final notifier = await open();
      final told = <String>[];
      notifier.notices.listen(told.add);
      ChatMessage m2() => chat().messages.firstWhere((m) => m.id == 'm2');

      notifier.deleteMessage('m2');
      expect(m2().isDeleted, isFalse);
      socket.acks['delete_message']!({'ok': false, 'reason': 'failed'});
      await pumpEventQueue();
      expect(m2().isDeleted, isFalse);
      expect(told, ['Not deleted. Try again.']);

      notifier.deleteMessage('m2');
      socket.acks['delete_message']!({'ok': true});
      expect(m2().isDeleted, isTrue);
      expect(told, hasLength(1));
    });

    test(
      'a refusal said twice is told once, and offline is not sent',
      () async {
        final notifier = await open();
        final told = <String>[];
        notifier.notices.listen(told.add);
        notifier.editMessage('m2', 'later');
        socket.receive('edit_error', {'reason': 'too_old', 'messageId': 'm2'});
        socket.acks['edit_message']!({'ok': false, 'reason': 'too_old'});
        await pumpEventQueue();
        expect(told, ['You can only edit a message for 15 minutes.']);

        final before = socket.sent.length;
        socket.connected = false;
        notifier.reactToMessage('m2', '🔥');
        await pumpEventQueue();
        expect(told.last, 'Reaction not added. You are offline.');
        expect(socket.sent, hasLength(before));
      },
    );

    test(
      'a send refused because I am out says so and offers it back',
      () async {
        final notifier = await open();
        _answers['/g1'] = (404, {'message': 'Group not found'});
        await notifier.sendTextMessage('hello');
        final mine = chat().messages.first;
        socket.receive('group_error', {
          'reason': 'not_member',
          'localId': mine.localId,
        });
        await pumpEventQueue();
        expect(chat().messages.first.status, MessageStatus.failed);
        expect(notifier.failureReason(mine.localId), kNoLongerInGroup);
        expect(chat().noLongerMember, isTrue);
      },
    );

    test('a refusal about another group changes nothing here', () async {
      await open();
      _answers['/g1'] = (200, {'group': _group('g1')});
      socket.receive('group_error', {'reason': 'not_member'});
      await pumpEventQueue();
      expect(_asked, contains('GET /g1'));
      expect(chat().noLongerMember, isFalse);
    });

    test('removed and added back, live', () async {
      await open();
      socket.receive('group_changed', {'groupId': 'g1', 'member': false});
      expect(chat().noLongerMember, isTrue);
      socket.receive('group_changed', {'groupId': 'g1', 'member': true});
      expect(chat().noLongerMember, isFalse);
      await pumpEventQueue();
    });
  });

  group('the group chat screen', () {
    Future<void> show(WidgetTester tester) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authProvider.overrideWith((ref) => SignedInMember()),
            susuInitiationStatusProvider.overrideWith((ref, id) async => null),
          ],
          child: const MaterialApp(home: GroupChatScreen(groupId: 'g1')),
        ),
      );
      for (var i = 0; i < 8; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
    }

    void screenTest(String name, Future<void> Function(WidgetTester) body) {
      testWidgets(name, (tester) async {
        _answers['/g1'] = (
          200,
          {
            'group': {
              ..._group('g1'),
              'members': [
                _member(me, 'me'),
                _member(2, 'ama'),
                _member(3, null),
                {..._member(4, 'amos'), 'removedAt': '2026-01-01T00:00:00Z'},
              ],
            },
          },
        );
        await body(tester);
        await tester.pumpWidget(const SizedBox());
        await tester.pump(const Duration(seconds: 30));
      });
    }

    screenTest('a failed load is not an empty chat, and can be tried again', (
      tester,
    ) async {
      for (final path in ['/g1/messages', '/g1/messages-v2']) {
        _answers[path] = (500, {'message': 'x'});
      }
      await show(tester);
      expect(find.text("Couldn't load this chat."), findsOneWidget);
      expect(find.text('No messages here yet.'), findsNothing);

      for (final path in ['/g1/messages', '/g1/messages-v2']) {
        _answers[path] = (200, {'messages': []});
      }
      await tester.tap(find.text('Try again'));
      await tester.pump(const Duration(milliseconds: 200));
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.text('No messages here yet.'), findsOneWidget);
    });

    screenTest('the header says who is typing', (tester) async {
      await show(tester);
      expect(find.text('3 members'), findsOneWidget);
      socket.receive('typing_started', {
        'userId': 2,
        'context': 'group',
        'contextId': 'g1',
      });
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text('ama is typing…'), findsOneWidget);
    });

    screenTest('only people in the group who have a name are offered after @', (
      tester,
    ) async {
      await show(tester);
      await tester.enterText(find.byType(TextField).first, '@');
      await tester.pump(const Duration(milliseconds: 200));
      expect(tester.takeException(), isNull);
      expect(find.text('@ama'), findsOneWidget);
      expect(find.text('@amos'), findsNothing);
      expect(find.text('@me'), findsNothing);
      expect(find.text('@null'), findsNothing);
    });

    screenTest('the picker ignores email and replaces a whole name mid-word', (
      tester,
    ) async {
      await show(tester);
      final input = find.byType(TextField).first;
      await tester.enterText(input, 'help@ama');
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.text('@ama'), findsNothing);
      final controller = tester.widget<TextField>(input).controller!;
      controller.value = const TextEditingValue(
        text: 'Ask @amanda, please',
        selection: TextSelection.collapsed(offset: 7),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      await tester.tap(find.text('@ama'));
      await tester.pump();
      expect(controller.text, 'Ask @ama, please');
      expect(controller.selection.extentOffset, 8);
      expect(find.text('@ama'), findsNothing);
    });

    screenTest('edit a tag inline and keep the unsent group draft', (
      tester,
    ) async {
      socket.connected = true;
      for (final path in ['/g1/messages', '/g1/messages-v2']) {
        _answers[path] = (
          200,
          {
            'messages': [row(1, from: me)],
          },
        );
      }
      await show(tester);
      await tester.enterText(find.byType(TextField).first, 'My unsent draft');
      await tester.pump();
      final bubble = tester.widget<PremiumMessageBubble>(
        find.byType(PremiumMessageBubble).first,
      );
      bubble.onEdit!(bubble.message);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      final editor = find.byKey(const ValueKey('chat_inline_edit'));
      expect(find.byType(AlertDialog), findsNothing);
      await tester.enterText(editor, 'Ask @am');
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      await tester.tap(find.text('@ama'));
      await tester.pump();
      expect(tester.widget<TextField>(editor).controller!.text, 'Ask @ama ');
      await tester.tap(find.byTooltip('Save edit'));
      await tester.pump();
      expect(find.text('Saving changes'), findsOneWidget);
      expect(
        socket.sent.lastWhere((e) => e.$1 == 'edit_message').$2['newContent'],
        'Ask @ama',
      );
      socket.acks['edit_message']!({
        'ok': true,
        'metadata': {
          'mentionsV1': [
            {'userId': 2, 'handle': 'ama'},
          ],
        },
      });
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(editor, findsNothing);
      final saved = tester
          .widget<PremiumMessageBubble>(find.byType(PremiumMessageBubble).first)
          .message;
      expect(saved.metadata?['mentionsV1'], [
        {'userId': 2, 'handle': 'ama'},
      ]);
      expect(
        tester.widget<TextField>(find.byType(TextField).first).controller!.text,
        'My unsent draft',
      );
    });

    screenTest('losing membership closes an edit and its member suggestions', (
      tester,
    ) async {
      for (final path in ['/g1/messages', '/g1/messages-v2']) {
        _answers[path] = (
          200,
          {
            'messages': [row(1, from: me)],
          },
        );
      }
      await show(tester);
      final bubble = tester.widget<PremiumMessageBubble>(
        find.byType(PremiumMessageBubble).first,
      );
      bubble.onEdit!(bubble.message);
      await tester.pump();
      final editor = find.byKey(const ValueKey('chat_inline_edit'));
      await tester.enterText(editor, 'Hello @am');
      await tester.pump();
      expect(find.text('@ama'), findsOneWidget);
      socket.receive('group_changed', {'groupId': 'g1', 'member': false});
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(editor, findsNothing);
      expect(find.text('@ama'), findsNothing);
      expect(socket.sent.where((e) => e.$1 == 'edit_message'), isEmpty);
    });

    screenTest('notes about people are lines that name them, not bubbles', (
      tester,
    ) async {
      Map<String, dynamic> note(int n, Map<String, dynamic> meta) => {
        'id': 'n$n',
        'groupId': 'g1',
        'senderId': null,
        'type': 'SYSTEM',
        'content': 'Member note',
        'metadata': meta,
        'createdAt': timeOf(n).toIso8601String(),
      };
      final detail = (_answers['/g1']!.$2 as Map)['group'] as Map;
      detail['formerMembers'] = [
        {
          'userId': 9,
          'user': {'id': 9, 'username': 'kojo'},
        },
      ];
      final page = {
        'messages': [
          note(6, {'kind': 'ADMIN_ADDED', 'targetUserId': me}),
          note(5, {'kind': 'MEMBER_LEFT', 'targetUserId': 9}),
          note(4, {'kind': 'MEMBER_REMOVED', 'targetUserId': 404}),
          note(3, {'kind': 'MEMBER_ADDED', 'actorId': 2, 'targetUserId': me}),
          note(2, {'kind': 'GROUP_RENAMED', 'actorId': me, 'name': 'Kin'}),
          note(1, {'kind': 'SOMETHING_NEW'}),
        ],
      };
      for (final path in ['/g1/messages', '/g1/messages-v2']) {
        _answers[path] = (200, page);
      }
      await show(tester);
      for (final said in [
        'You are now an admin',
        'kojo left',
        'Someone was removed',
        'ama added you',
        'You renamed the group to "Kin"',
        'Member note',
      ]) {
        expect(find.text(said), findsOneWidget, reason: said);
      }
      expect(find.byType(PremiumMessageBubble), findsNothing);
    });

    screenTest('someone removed sees why they cannot write', (tester) async {
      await show(tester);
      expect(find.byType(PremiumChatInput), findsOneWidget);
      socket.receive('group_changed', {'groupId': 'g1', 'member': false});
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.byType(PremiumChatInput), findsNothing);
      expect(find.text(kNoLongerInGroup), findsOneWidget);
    });
  });
}
