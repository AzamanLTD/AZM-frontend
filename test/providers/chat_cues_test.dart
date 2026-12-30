import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/providers/friend_provider.dart';
import 'package:azaman/providers/group_chat_provider.dart';
import 'package:azaman/providers/premium_chat_provider.dart';
import 'package:azaman/services/chat_files.dart';
import 'package:azaman/services/chat_sounds.dart';
import 'package:azaman/services/connectivity_service.dart';
import 'package:azaman/services/open_conversations.dart';
import 'package:azaman/services/socket_service.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/chat_server_fake.dart';

class _Groups extends GroupListNotifier {
  _Groups(this.muted);
  final bool muted;

  @override
  Future<List<GroupSummary>> build() async => [
    GroupSummary(
      id: 'g1',
      name: 'School',
      status: 'ACTIVE',
      members: const [],
      updatedAt: DateTime(2026),
      archived: true,
      muted: muted,
    ),
  ];
}

class _ChatRoute extends Fake implements Route<dynamic> {
  @override
  bool isCurrent = true;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late FakeChatServer server;
  setUpAll(() => FakeChatServer.install(() => server));
  for (final kind in [ChatContext.friend, ChatContext.group]) {
    final group = kind == ChatContext.group;
    final params = ChatContextParams(
      context: kind,
      contextId: group ? 'g1' : 'f1',
    );
    final key = '${kind.name}:${params.contextId}';
    final event = group ? 'new_group_message' : 'friend_message';
    late FakeChatSocket socket;
    late ProviderContainer container;
    late _ChatRoute route;
    late List<ChatCue> heard;
    late PremiumChatNotifier chat;
    Future<void> settle(WidgetTester tester) async {
      for (var i = 0; i < 20; i++) {
        await tester.pump(const Duration(milliseconds: 10));
      }
    }

    void groupTests(
      String name,
      Future<void> Function(WidgetTester) body, {
      bool? archivedMute,
    }) {
      testWidgets('${kind.name} $name', (tester) async {
        server = FakeChatServer()..add(1, 5);
        socket = prepareChat();
        useSecureStorage({});
        heard = [];
        ChatSounds.debugPlayer = (cue) async => heard.add(cue);
        route = _ChatRoute();
        OpenConversations.entered(key, route);
        container = ProviderContainer(
          overrides: [
            if (archivedMute != null && group)
              groupListProvider.overrideWith(() => _Groups(archivedMute)),
            chatFilesProvider.overrideWithValue(
              ChatFiles(folder: () async => null),
            ),
            authProvider.overrideWith((ref) => SignedInMember()),
            connectivityProvider.overrideWith((ref) => const Stream.empty()),
          ],
        );
        final open = container.listen(premiumChatProvider(params), (_, __) {});
        chat = container.read(premiumChatProvider(params).notifier);
        try {
          if (archivedMute != null) {
            if (group) {
              await settle(tester);
              container.read(groupListProvider);
              await settle(tester);
              expect(
                container.read(groupListProvider).requireValue.single.archived,
                isTrue,
              );
            } else {
              container.read(friendProvider).friends = [
                {'friendshipId': 'f1', 'archived': true, 'muted': archivedMute},
              ];
            }
          }
          await settle(tester);
          expect(heard, isEmpty);
          await body(tester);
        } finally {
          OpenConversations.left(key, route);
          open.close();
          container.dispose();
          await tester.pump(const Duration(minutes: 3));
          SocketService.instance.rawSocketForTesting = null;
          ChatSounds.resetForTesting();
        }
      });
    }

    for (final muted in [false, true]) {
      groupTests(
        'an open archived chat follows its separate mute setting (muted=$muted)',
        (tester) async {
          await chat.sendTextMessage('from archive');
          await settle(tester);
          final local = container
              .read(premiumChatProvider(params))
              .messages
              .firstWhere((m) => m.isMe)
              .localId;
          expect(heard, isEmpty);
          socket.receive('message_ack', {'localId': local, 'id': 'saved'});
          chat.reactToMessage('m5', '❤️');
          socket.acks['react_to_message']!({'ok': true});
          socket.receive(event, row(7));
          await tester.pump();
          expect(
            heard,
            muted
                ? <ChatCue>[]
                : [ChatCue.sent, ChatCue.reaction, ChatCue.incoming],
          );
          expect(
            ChatSounds.lastOutcome(ChatCue.sent),
            muted ? CueOutcome.quietChat : CueOutcome.requested,
          );
          route.isCurrent = false;
          ChatSounds.resetForTesting();
          ChatSounds.debugPlayer = (cue) async => heard.add(cue);
          heard.clear();
          socket.receive(event, row(8));
          expect(heard, isEmpty);
        },
        archivedMute: muted,
      );
    }

    groupTests(
      'only a live confirmation, peer delivery and new peer reaction play',
      (tester) async {
        await chat.sendTextMessage('mine');
        await settle(tester);
        expect(heard, isEmpty);
        final local = container
            .read(premiumChatProvider(params))
            .messages
            .firstWhere((m) => m.isMe)
            .localId;
        for (var i = 0; i < 2; i++) {
          socket.receive('message_ack', {'localId': local, 'id': 'saved'});
        }
        expect(heard, [ChatCue.sent]);
        socket.receive(event, row(6, from: me));
        expect(heard, [ChatCue.sent]);
        socket.receive(event, row(7));
        socket.receive(event, row(7));
        expect(heard, [ChatCue.sent, ChatCue.incoming]);
        void snapshot(List<int> ids) => socket.receive('reaction_updated', {
          'context': kind.name,
          'messageId': 'saved',
          'reactions': {'❤️': ids},
        });
        snapshot([me]);
        snapshot([]);
        expect(heard, hasLength(2));
        snapshot([friend]);
        expect(heard.last, ChatCue.reaction);
        ChatSounds.resetForTesting();
        ChatSounds.debugPlayer = (cue) async => heard.add(cue);
        snapshot([friend]);
        snapshot([]);
        route.isCurrent = false;
        socket.receive(event, row(8));
        snapshot([friend]);
        expect(heard, hasLength(3));
      },
    );

    groupTests(
      'a confirmed reaction can arrive through the room before its callback',
      (tester) async {
        chat.reactToMessage('m5', '❤️');
        final ack = socket.acks['react_to_message']!;
        void room(List<int> ids) => socket.receive('reaction_updated', {
          'context': kind.name,
          'messageId': 'm5',
          'reactions': {'❤️': ids},
        });
        room([friend]);
        expect(heard, isEmpty);
        room([friend, me]);
        expect(heard, [ChatCue.reaction]);
        await settle(tester);
        ack({'ok': true});
        room([friend, me]);
        chat.reactToMessage('m5', '❤️');
        room([friend]);
        socket.acks['react_to_message']!({'ok': true});
        expect(heard, [ChatCue.reaction]);
      },
    );

    groupTests(
      'returning from a second copy restores the original chat sound',
      (tester) async {
        route.isCurrent = false;
        final newer = _ChatRoute();
        OpenConversations.entered(key, newer);
        OpenConversations.left(key, newer);
        expect(OpenConversations.isInFront(key), isFalse);
        route.isCurrent = true;
        socket.receive(event, row(8));
        expect(heard, [ChatCue.incoming]);
      },
    );

    groupTests(
      'the room copy alone can confirm a send once in the right chat',
      (tester) async {
        await chat.sendTextMessage('confirmed in the room');
        await settle(tester);
        final local = container
            .read(premiumChatProvider(params))
            .messages
            .firstWhere((m) => m.isMe)
            .localId;
        final copy = {...row(6, from: me), 'localId': local};
        final live = group ? 'new_group_message' : 'new_friend_message';
        socket.receive(live, {
          ...copy,
          'friendshipId': 'other',
          'groupId': 'other',
        });
        expect(heard, isEmpty);
        socket.receive(live, copy);
        expect(heard, [ChatCue.sent]);
        await settle(tester);
        socket.receive('message_ack', {'localId': local, 'id': 'm6'});
        socket.receive(event, copy);
        final rows = container.read(premiumChatProvider(params)).messages;
        expect(rows.where((m) => m.id == 'm6'), hasLength(1));
        expect(heard, [ChatCue.sent]);
      },
    );

    groupTests('a failed send leaves no sound waiting for a late echo', (
      tester,
    ) async {
      await chat.sendTextMessage('mine');
      await settle(tester);
      final local = container
          .read(premiumChatProvider(params))
          .messages
          .firstWhere((m) => m.isMe)
          .localId;
      expect(ChatSounds.lastOutcome(ChatCue.sent), CueOutcome.waiting);
      socket.receive('message_error', {'localId': local});
      expect(ChatSounds.lastOutcome(ChatCue.sent), CueOutcome.unconfirmed);
      socket.receive('message_ack', {'localId': local, 'id': 'later'});
      expect(heard, isEmpty);
    });

    groupTests('reaction taps need approval and removing a reaction is quiet', (
      tester,
    ) async {
      void tap() => chat.reactToMessage('m5', '❤️');
      tap();
      socket.acks['react_to_message']!({'ok': false});
      expect(ChatSounds.lastOutcome(ChatCue.reaction), CueOutcome.unconfirmed);
      expect(heard, isEmpty);
      tap();
      expect(heard, isEmpty);
      socket.acks['react_to_message']!({'ok': true});
      expect(heard, [ChatCue.reaction]);
      ChatSounds.resetForTesting();
      ChatSounds.debugPlayer = (cue) async => heard.add(cue);
      socket.receive('reaction_updated', {
        'context': kind.name,
        'messageId': 'm5',
        'reactions': {
          '❤️': [me],
        },
      });
      tap();
      socket.acks['react_to_message']!({'ok': true});
      expect(heard, [ChatCue.reaction]);
    });
  }
}
