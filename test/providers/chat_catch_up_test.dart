// Coming back to a chat after a break: what was missed appears once, history
// and paging stay, and the ticks say only what the server or its events said.
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:azaman/models/chat_message.dart';
import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/providers/premium_chat_provider.dart';
import 'package:azaman/services/socket_service.dart';

import '../support/chat_server_fake.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late FakeChatServer server;
  late FakeChatSocket socket;
  late ProviderContainer container;
  late ProviderSubscription<PremiumChatState> chat;
  late PremiumChatNotifier notifier;

  setUpAll(() => FakeChatServer.install(() => server));
  setUp(() {
    server = FakeChatServer();
    socket = prepareChat();
  });
  tearDown(() => SocketService.instance.rawSocketForTesting = null);

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 12; i++) {
      await tester.pump(const Duration(milliseconds: 10));
    }
  }

  void chatTest(
    String name,
    Future<void> Function(WidgetTester) body, {
    ChatContext kind = ChatContext.friend,
  }) {
    testWidgets(name, (tester) async {
      container = ProviderContainer(
        overrides: [authProvider.overrideWith((ref) => SignedInMember())],
      );
      final params = ChatContextParams(
        context: kind,
        contextId: kind == ChatContext.group ? 'g1' : 'f1',
      );
      if (server.messages.isEmpty) server.add(1, 60);
      chat = container.listen(premiumChatProvider(params), (_, __) {});
      notifier = container.read(premiumChatProvider(params).notifier);
      await settle(tester);
      await body(tester);
      chat.close();
      container.dispose();
      await tester.pump(const Duration(seconds: 30));
    });
  }

  List<String> ids() => [for (final m in chat.read().messages) m.id];
  List<String> range(int newest, int oldest) => [
    for (var n = newest; n >= oldest; n--) 'm$n',
  ];
  ChatMessage message(String id) =>
      chat.read().messages.firstWhere((m) => m.id == id);

  for (final kind in [ChatContext.friend, ChatContext.group]) {
    chatTest('${kind.name}: a reconnect brings what was missed, once', (
      tester,
    ) async {
      notifier.loadMessages(loadMore: true);
      await settle(tester);
      expect(ids(), range(60, 1));

      socket.receive('disconnect');
      server.add(61, 63);
      final loading = <bool>[];
      container.listen(
        premiumChatProvider(
          ChatContextParams(
            context: kind,
            contextId: kind == ChatContext.group ? 'g1' : 'f1',
          ),
        ),
        (_, next) => loading.add(next.isLoading),
      );
      socket.receive('connect');
      await settle(tester);
      expect(ids(), range(63, 1));
      expect(loading, isNot(contains(true)));
      expect(chat.read().hasMore, isFalse);
    }, kind: kind);

    chatTest('${kind.name}: a gap of several pages is closed', (tester) async {
      socket.receive('disconnect');
      server.add(61, 200);
      // This one arrives by event before the first answer. It must not make
      // the gap look closed.
      server.duringRead = () {
        server.add(201, 201);
        socket.receive(
          kind == ChatContext.group ? 'new_group_message' : 'friend_message',
          row(201),
        );
      };
      socket.receive('connect');
      await settle(tester);
      expect(ids(), range(201, 11));

      // Paging goes on from where the history ends.
      while (chat.read().hasMore) {
        notifier.loadMessages(loadMore: true);
        await settle(tester);
      }
      expect(ids(), range(201, 1));
    }, kind: kind);

    chatTest('${kind.name}: a very long absence starts from the newest', (
      tester,
    ) async {
      socket.receive('disconnect');
      server.add(61, 700);
      socket.receive('connect');
      await settle(tester);
      expect(ids(), range(700, 401));
      expect(chat.read().hasMore, isTrue);
      notifier.loadMessages(loadMore: true);
      await settle(tester);
      expect(ids(), range(700, 351));
    }, kind: kind);
  }

  chatTest('a message that arrives before the gap is read does not hide it', (
    tester,
  ) async {
    socket.receive('disconnect');
    server.add(61, 130);
    server.offline = true;
    socket.receive('connect');
    server.add(131, 131);
    socket.receive('friend_message', row(131));
    await settle(tester);
    expect(ids().take(2), ['m131', 'm60']);

    // The first read failed; it is tried again.
    server.offline = false;
    await tester.pump(const Duration(seconds: 4));
    await settle(tester);
    expect(ids(), range(131, 11));
  });

  chatTest('a failed read of older history is not the end of it', (
    tester,
  ) async {
    server.offline = true;
    notifier.loadMessages(loadMore: true);
    await settle(tester);
    expect(chat.read().hasMore, isFalse);

    server.offline = false;
    await notifier.catchUp();
    expect(chat.read().hasMore, isTrue);
  });

  chatTest('a chat that never loaded loads when the connection returns', (
    tester,
  ) async {
    // The first load failed.
    chat.close();
    container.dispose();
    server.offline = true;
    container = ProviderContainer(
      overrides: [authProvider.overrideWith((ref) => SignedInMember())],
    );
    const params = ChatContextParams(
      context: ChatContext.friend,
      contextId: 'f1',
    );
    chat = container.listen(premiumChatProvider(params), (_, __) {});
    await settle(tester);
    expect(ids(), isEmpty);
    server.offline = false;
    socket.receive('connect');
    await settle(tester);
    expect(ids(), range(60, 11));
  });

  chatTest('edits, deletions and reads made meanwhile show', (tester) async {
    final mine = row(61, from: me);
    server.messages.add(mine);
    await notifier.catchUp();
    expect(message('m61').status, MessageStatus.sent);

    server.messages[58]['content'] = 'Changed';
    server.messages[58]['editedAt'] = timeOf(90).toIso8601String();
    server.messages[57]['deletedAt'] = timeOf(90).toIso8601String();
    mine['isRead'] = true;
    await notifier.catchUp();
    expect(message('m59').text, 'Changed');
    expect(message('m59').isEdited, isTrue);
    expect(message('m58').isDeleted, isTrue);
    expect(message('m61').status, MessageStatus.read);
  });

  chatTest('a message whose confirmation was lost becomes sent, not two', (
    tester,
  ) async {
    notifier.sendTextMessage('On my way');
    await settle(tester);
    final pending = chat.read().messages.first;
    expect(pending.status, MessageStatus.sending);

    // The server stored it, and the answer went down with the connection.
    server.messages.add({
      ...row(61, from: me),
      'localId': pending.localId,
      'content': 'On my way',
    });
    socket.receive('disconnect');
    socket.receive('connect');
    await settle(tester);
    expect(ids().where((id) => id == 'm61'), hasLength(1));
    expect(message('m61').localId, pending.localId);
    expect(message('m61').status, MessageStatus.sent);
    expect(chat.read().messages, hasLength(51));

    // Its timer was stopped: it never turns into a failure.
    await tester.pump(const Duration(seconds: 30));
    expect(message('m61').status, MessageStatus.sent);
  });

  chatTest('a message still being sent survives a catch-up', (tester) async {
    notifier.sendTextMessage('Not there yet');
    await notifier.catchUp();
    expect(chat.read().messages.first.text, 'Not there yet');
    expect(chat.read().messages.first.status, MessageStatus.sending);
  });

  group('ticks', () {
    setUp(() {
      server.add(1, 5);
      server.messages.addAll([
        row(6, from: me, isRead: true),
        row(7, from: me),
        // An older server row that says nothing about its state.
        row(8, from: me)
          ..remove('status')
          ..remove('isRead'),
      ]);
    });

    chatTest('history shows the state the server keeps', (tester) async {
      expect(message('m6').status, MessageStatus.read);
      expect(message('m7').status, MessageStatus.sent);
      expect(message('m8').status, MessageStatus.sent);
    });

    chatTest('friend_messages_read turns this chat\'s own ticks', (
      tester,
    ) async {
      socket.receive('friend_messages_read', {
        'friendshipId': 'other',
        'readBy': friend,
      });
      // This member reading the friend's messages says nothing about theirs.
      socket.receive('friend_messages_read', {
        'friendshipId': 'f1',
        'readBy': me,
      });
      expect(message('m7').status, MessageStatus.sent);

      notifier.sendTextMessage('Not stored yet');
      socket.receive('friend_messages_read', {
        'friendshipId': 'f1',
        'readBy': friend,
        'count': 2,
      });
      expect(message('m7').status, MessageStatus.read);
      expect(message('m8').status, MessageStatus.read);
      expect(chat.read().messages.first.status, MessageStatus.sending);
    });

    chatTest('delivered is not lost to a row that only says sent', (
      tester,
    ) async {
      socket.receive('message_delivered', {'id': 'm7'});
      expect(message('m7').status, MessageStatus.delivered);
      await notifier.catchUp();
      expect(message('m7').status, MessageStatus.delivered);
    });

    chatTest('a message that arrives is not reported read by the list', (
      tester,
    ) async {
      socket.receive('friend_message', row(9));
      await settle(tester);
      expect(ids().first, 'm9');
      expect(
        socket.sent.where((e) => e.$1 == 'mark_messages_read'),
        isEmpty,
        reason: 'only the screen knows whether it was seen',
      );
    });
  });
}
