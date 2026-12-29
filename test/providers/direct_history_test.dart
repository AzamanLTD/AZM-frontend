import 'dart:convert';

import 'package:azaman/models/chat_message.dart';
import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/providers/friend_provider.dart';
import 'package:azaman/providers/premium_chat_provider.dart';
import 'package:azaman/services/chat_files.dart';
import 'package:azaman/services/connectivity_service.dart';
import 'package:azaman/services/direct_history.dart';
import 'package:azaman/services/socket_service.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/chat_server_fake.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late FakeChatServer server;
  late FakeChatSocket socket;
  late Map<String, String> kept;
  setUpAll(() => FakeChatServer.install(() => server));
  setUp(() {
    server = FakeChatServer()
      ..add(1, 3)
      ..person = {'id': friend};
    socket = prepareChat();
    useSecureStorage(kept = {});
  });
  tearDown(() => SocketService.instance.rawSocketForTesting = null);

  ChatMessage message(int i, [Map<String, dynamic> extra = const {}]) =>
      ChatMessage.fromJson(
        {...row(i), ...extra},
        myUserId: '$me',
        initialStatus: MessageStatus.sent,
      );

  test(
    'only confirmed plain text for the two members is recoverable',
    () async {
      final history = DirectHistory();
      await history.save('$me', 'f1', '$friend', [
        message(1),
        message(2, {'senderId': 99}),
        message(3, {'deletedAt': 'removed'}),
        message(4, {
          'expiresAt': DateTime.now()
              .add(const Duration(days: 1))
              .toIso8601String(),
        }),
        message(5, {
          'metadata': {'secret': 'secret'},
        }),
        message(6, {'mediaUrl': 'https://example.org'}),
        message(7, {'replyToId': 'm1'}),
        message(8, {'disappearAfterSeconds': 12}),
      ]);
      final again = DirectHistory();
      expect((await again.restore('$me', 'f1', '$friend')).map((m) => m.text), [
        'Message 1',
      ]);
      expect(kept[DirectHistory.key], isNot(contains('secret')));
      expect(await again.restore('$me', 'f1', '3'), isEmpty);
      expect(await again.restore('$me', 'f2', '$friend'), isEmpty);
      expect(await again.restore('9', 'f1', '$friend'), isEmpty);
      expect(kept, isNot(contains(DirectHistory.key)));
    },
  );

  test(
    'storage is bounded, timed out entries are ignored and logout wins queued saves',
    () async {
      final history = DirectHistory();
      for (var i = 0; i <= DirectHistory.limit; i++) {
        await history.save(
          '$me',
          'f$i',
          '$friend',
          List.generate(25, (n) => message(n)),
        );
      }
      expect(await history.restore('$me', 'f0', '$friend'), isEmpty);
      expect(await history.restore('$me', 'f1', '$friend'), hasLength(20));
      final saved = jsonDecode(kept[DirectHistory.key]!) as Map;
      saved['chats']['f1']['at'] = 0;
      kept[DirectHistory.key] = jsonEncode(saved);
      expect(await history.restore('$me', 'f1', '$friend'), isEmpty);
      await Future.wait([
        history.save('$me', 'f1', '$friend', [message(1)]),
        history.clear(),
      ]);
      expect(kept, isNot(contains(DirectHistory.key)));
    },
  );

  test(
    'an edit or block evicts only the affected direct conversations',
    () async {
      final history = DirectHistory();
      await history.save('$me', 'f1', '$friend', [message(1)]);
      await history.save('$me', 'f2', '12', [
        message(2, {'senderId': 12}),
      ]);
      await history.forgetMessage('$me', 'm1');
      expect(await history.restore('$me', 'f1', '$friend'), isEmpty);
      expect(await history.restore('$me', 'f2', '12'), hasLength(1));
      await history.forgetPeer('$me', '12');
      expect(kept, isNot(contains(DirectHistory.key)));
    },
  );

  const params = ChatContextParams(
    context: ChatContext.friend,
    contextId: 'f1',
  );
  ProviderContainer session({bool blocked = false}) {
    final app = ProviderContainer(
      overrides: [
        chatFilesProvider.overrideWithValue(
          ChatFiles(folder: () async => null),
        ),
        authProvider.overrideWith((ref) => SignedInMember()),
        connectivityProvider.overrideWith((ref) => const Stream.empty()),
      ],
    );
    app.read(friendProvider).friends = [
      {
        'friendshipId': 'f1',
        'friend': {'id': friend},
        'blockedByMe': blocked,
      },
    ];
    app.listen(premiumChatProvider(params), (_, __) {});
    return app;
  }

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 10));
    }
  }

  List<dynamic> receipts() => [
    for (final (event, body) in socket.sent)
      if (event == 'friend_messages_stored') body,
  ];

  testWidgets('only saved peer text is acknowledged on load and live', (
    tester,
  ) async {
    server.messages[1]['senderId'] = me;
    server.messages[2]['replyToId'] = 'm1';
    final app = session();
    await settle(tester);
    expect(receipts(), [
      {
        'friendshipId': 'f1',
        'messageIds': ['m1'],
      },
    ]);
    socket.receive('friend_message', row(4));
    socket.receive('friend_message', row(4));
    socket.receive('friend_message', {...row(5), 'disappearAfterSeconds': 10});
    socket.receive('friend_message', {...row(6), 'friendshipId': 'f2'});
    expect(receipts(), hasLength(1));
    await settle(tester);
    expect(receipts(), hasLength(2));
    expect(receipts().last, {
      'friendshipId': 'f1',
      'messageIds': ['m4'],
    });
    final stored = await DirectHistory().restore('$me', 'f1', '$friend');
    expect(stored.map((m) => m.id), ['m4', 'm2', 'm1']);
    app.dispose();
  });

  testWidgets('lost connection retries the saved page only on reconnect', (
    tester,
  ) async {
    socket.connected = false;
    final app = session();
    await settle(tester);
    expect(receipts(), isEmpty);
    socket.connected = true;
    socket.receive('connect');
    await settle(tester);
    expect(receipts().single['messageIds'], ['m3', 'm2', 'm1']);
    socket.receive('friend_message', row(4));
    await app.read(directHistoryProvider).clear();
    await settle(tester);
    expect(receipts(), hasLength(1));
    expect(kept, isNot(contains(DirectHistory.key)));
    app.dispose();
  });

  testWidgets('failed secure writes cannot confirm delivery', (tester) async {
    TestWidgetsFlutterBinding.ensureInitialized().defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.it_nomads.com/flutter_secure_storage'),
          (call) async {
            if (call.method == 'write') throw PlatformException(code: 'full');
            return null;
          },
        );
    final app = session();
    await settle(tester);
    expect(receipts(), isEmpty);
    expect(app.read(premiumChatProvider(params)).messages, hasLength(3));
    app.dispose();
  });

  testWidgets(
    'network loss after reopening restores a known chat and a fresh page removes absent rows',
    (tester) async {
      final first = session();
      await settle(tester);
      expect(kept, contains(DirectHistory.key));
      first.dispose();
      server.offline = true;
      final app = session();
      await settle(tester);
      expect(
        app.read(premiumChatProvider(params)).messages.map((m) => m.text),
        ['Message 3', 'Message 2', 'Message 1'],
      );
      server.offline = false;
      server.messages.removeLast();
      await app.read(premiumChatProvider(params).notifier).loadMessages();
      await settle(tester);
      expect(
        app.read(premiumChatProvider(params)).messages.map((m) => m.text),
        ['Message 2', 'Message 1'],
      );
      expect(kept[DirectHistory.key], isNot(contains('Message 3')));
      app.dispose();
      server.offline = true;
      final blocked = session(blocked: true);
      await settle(tester);
      expect(blocked.read(premiumChatProvider(params)).messages, isEmpty);
      expect(kept, isNot(contains(DirectHistory.key)));
      blocked.dispose();
      final unblocked = session();
      await settle(tester);
      expect(unblocked.read(premiumChatProvider(params)).messages, isEmpty);
      unblocked.dispose();
      await tester.pump(const Duration(minutes: 3));
    },
  );
}
