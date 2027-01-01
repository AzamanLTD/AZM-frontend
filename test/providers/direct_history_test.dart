import 'dart:async';
import 'dart:convert';

import 'package:azaman/models/chat_message.dart';
import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/providers/friend_provider.dart';
import 'package:azaman/providers/premium_chat_provider.dart';
import 'package:azaman/services/chat_files.dart';
import 'package:azaman/services/connectivity_service.dart';
import 'package:azaman/services/direct_history.dart';
import 'package:azaman/services/recent_chats.dart';
import 'package:azaman/services/socket_service.dart';
import 'package:flutter/foundation.dart';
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
    'iOS keeps existing history and acknowledges only protected writes',
    () async {
      // Seed the exact key and format written before device-only storage.
      final history = DirectHistory();
      await history.save('$me', 'f1', '$friend', [message(1)]);
      final original = kept[DirectHistory.key]!;
      const phone = MethodChannel('azaman/phone');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      final calls = <String>[];
      var locked = true;
      var refuseWrite = true;
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      addTearDown(() {
        debugDefaultTargetPlatformOverride = null;
        messenger.setMockMethodCallHandler(phone, null);
      });
      messenger.setMockMethodCallHandler(phone, (call) async {
        calls.add(call.method);
        if (call.method == 'prepareChatKey') {
          expect(call.arguments, DirectHistory.key);
          if (locked) throw PlatformException(code: 'CHAT_LOCKED');
          return kept.containsKey(DirectHistory.key) ? 'present' : 'absent';
        }
        expect(call.method, 'saveChatKey');
        final args = call.arguments as Map;
        expect(args['key'], DirectHistory.key);
        if (refuseWrite) return false;
        kept[DirectHistory.key] = args['value'] as String;
        return true;
      });

      final upgraded = DirectHistory();
      final receipts = <String>[];
      Future<void> append() => upgraded.save(
        '$me',
        'f1',
        '$friend',
        [message(2)],
        prepend: true,
        onStored: receipts.addAll,
      );
      expect(await upgraded.restore('$me', 'f1', '$friend'), isEmpty);
      await append();
      expect(calls, ['prepareChatKey', 'prepareChatKey']);
      expect(receipts, isEmpty);
      expect(kept[DirectHistory.key], original);

      locked = false;
      expect(
        (await upgraded.restore('$me', 'f1', '$friend')).single.text,
        'Message 1',
      );
      await append();
      expect(calls.last, 'saveChatKey');
      expect(receipts, isEmpty);
      expect(kept[DirectHistory.key], original);
      refuseWrite = false;
      await append();
      expect(receipts, ['m2']);
      expect(
        (await upgraded.restore('$me', 'f1', '$friend')).map((m) => m.id),
        ['m2', 'm1'],
      );
      expect(await upgraded.restore('99', 'f1', '$friend'), isEmpty);
      expect(kept, isNot(contains(DirectHistory.key)));
    },
  );

  test(
    'encrypted messages never enter fallback history or receipt acknowledgements',
    () async {
      final history = DirectHistory();
      final encrypted = message(2, {
        'content': 'untrusted text',
        'metadata': {
          'e2ee': {'payload': 'ciphertext'},
        },
      }).copyWith(decryptedText: 'private words');
      final acknowledgements = <String>[];
      await history.save('$me', 'f1', '$friend', [
        message(1),
        encrypted,
      ], onStored: acknowledgements.addAll);
      await history.save(
        '$me',
        'f1',
        '$friend',
        [encrypted],
        prepend: true,
        onStored: acknowledgements.addAll,
      );
      expect(acknowledgements, isNot(contains(encrypted.id)));
      final raw = kept[DirectHistory.key]!;
      for (final sensitive in [
        'untrusted text',
        'private words',
        'ciphertext',
        'Encrypted message',
      ]) {
        expect(raw, isNot(contains(sensitive)));
      }
      expect(
        (await history.restore('$me', 'f1', '$friend')).map((m) => m.text),
        ['Message 1'],
      );
    },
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

  test(
    'a malformed history blob cannot block future writes or receipts',
    () async {
      final history = DirectHistory();
      kept['other'] = 'untouched';
      kept[DirectHistory.key] = '{"chats":';
      expect(await history.restore('$me', 'f1', '$friend'), isEmpty);
      expect(kept, {'other': 'untouched'});
      kept[DirectHistory.key] = '[';
      final saved = <String>[];
      await history.save('$me', 'f1', '$friend', [
        message(1),
      ], onStored: saved.addAll);
      expect(saved, ['m1']);
      expect((await history.restore('$me', 'f1', '$friend')).single.id, 'm1');
      expect(kept['other'], 'untouched');
    },
  );

  test(
    'prepending rejects damaged or unconfirmed rows and keeps other threads',
    () async {
      final history = DirectHistory();
      await history.save('$me', 'f1', '$friend', [
        message(1),
        message(2),
        message(3),
        message(4),
      ]);
      await history.save('$me', 'f2', '12', [
        message(5, {'senderId': 12}),
      ]);
      final saved = jsonDecode(kept[DirectHistory.key]!) as Map;
      final rows = saved['chats']['f1']['rows'] as List;
      rows[1]['status'] = 'unknown';
      rows[2]['content'] = null;
      rows[3]['createdAt'] = 'not a time';
      saved['chats']['bad'] = {'at': 42, 'rows': {}};
      kept[DirectHistory.key] = jsonEncode(saved);
      await history.save('$me', 'f1', '$friend', [message(6)], prepend: true);
      expect((await history.restore('$me', 'f1', '$friend')).map((m) => m.id), [
        'm6',
        'm1',
      ]);
      expect((await history.restore('$me', 'f2', '12')).single.id, 'm5');
      expect(kept[DirectHistory.key], isNot(contains('unknown')));
      final again = jsonDecode(kept[DirectHistory.key]!) as Map;
      again['chats']['f1']['rows'][0]['status'] = 'sending';
      kept[DirectHistory.key] = jsonEncode(again);
      expect((await history.restore('$me', 'f1', '$friend')).single.id, 'm1');
    },
  );

  test(
    'unrelated invalidations preserve queued restores and receipts',
    () async {
      final history = DirectHistory();
      final saved = <String>[];
      await history.save('$me', 'f2', '12', [
        message(2, {'senderId': 12}),
      ]);
      final write = history.save('$me', 'f1', '$friend', [
        message(1),
      ], onStored: saved.addAll);
      final read = history.restore('$me', 'f1', '$friend');
      final drops = Future.wait([
        history.forgetMessage('$me', 'm2'),
        history.forgetMessage('$me', 'not-found'),
        history.forgetPeer('$me', '12'),
        history.forget('$me', 'f2'),
      ]);
      await write;
      expect(saved, ['m1']);
      expect((await read).single.id, 'm1');
      await drops;
      expect(await history.restore('$me', 'f2', '12'), isEmpty);
    },
  );

  test(
    'an overlapping edit, block, forget or logout still cancels this page',
    () async {
      final history = DirectHistory();
      for (final drop in [
        () => history.forgetMessage('$me', 'm1'),
        () => history.forgetPeer('$me', '$friend'),
        () => history.forget('$me', 'f1'),
        history.clear,
      ]) {
        final saved = <String>[];
        final write = history.save('$me', 'f1', '$friend', [
          message(1),
        ], onStored: saved.addAll);
        final read = history.restore('$me', 'f1', '$friend');
        final removal = drop();
        await write;
        expect(saved, isEmpty);
        expect(await read, isEmpty);
        await removal;
        expect(kept, isNot(contains(DirectHistory.key)));
      }
    },
  );

  test(
    'temporary keychain read failure does not clear, write or acknowledge',
    () async {
      final history = DirectHistory();
      final calls = <String>[];
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
            const MethodChannel('plugins.it_nomads.com/flutter_secure_storage'),
            (call) async {
              calls.add(call.method);
              throw PlatformException(code: 'locked');
            },
          );
      final saved = <String>[];
      await history.save('$me', 'f1', '$friend', [
        message(1),
      ], onStored: saved.addAll);
      expect(calls, ['read']);
      expect(saved, isEmpty);
    },
  );

  const params = ChatContextParams(
    context: ChatContext.friend,
    contextId: 'f1',
  );
  ProviderContainer session({
    bool blocked = false,
    bool open = true,
    DirectHistory? history,
  }) {
    final app = ProviderContainer(
      overrides: [
        chatFilesProvider.overrideWithValue(
          ChatFiles(folder: () async => null),
        ),
        if (history != null) directHistoryProvider.overrideWithValue(history),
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
    if (open) app.listen(premiumChatProvider(params), (_, __) {});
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

  testWidgets(
    'a delivery during first load survives the older server snapshot',
    (t) async {
      final gate = Completer<void>();
      server.holdHistoryResponse = gate.future;
      final app = session();
      await settle(t);
      socket.receive('friend_message', row(4));
      await settle(t);
      expect(receipts(), isEmpty);
      gate.complete();
      await settle(t);
      final stored = await DirectHistory().restore('$me', 'f1', '$friend');
      expect(stored.map((m) => m.id), ['m4', 'm3', 'm2', 'm1']);
      expect(receipts().single['messageIds'], contains('m4'));
      app.dispose();
    },
  );

  testWidgets(
    'a valid response before contacts load cannot wipe history or acknowledge delivery',
    (t) async {
      final history = DirectHistory();
      await history.save('$me', 'f1', '$friend', [message(30)]);
      final app = session(open: false, history: history);
      app.read(friendProvider).friends = [];
      app.listen(premiumChatProvider(params), (_, __) {});
      await settle(t);
      expect(app.read(premiumChatProvider(params)).messages, hasLength(3));
      expect((await history.restore('$me', 'f1', '$friend')).single.id, 'm30');
      expect(receipts(), isEmpty);
      app.dispose();
    },
  );

  testWidgets('warm chats retain the offline cursor and refresh only once', (
    t,
  ) async {
    final gate = Completer<void>();
    server.holdHistoryResponse = gate.future;
    final history = _PagedHistory([for (var i = 75; i > 0; i--) message(i)]);
    final app = session(open: false, history: history);
    app
        .read(recentChatsProvider)
        .keep(params, KeptChat(messages: [message(75)], hasMore: true));
    final chat = premiumChatProvider(params);
    app.listen(chat, (_, __) {});
    expect(app.read(chat).messages.single.id, 'm75');
    await settle(t);
    expect(app.read(chat).messages, hasLength(50));
    await app.read(chat.notifier).loadMessages(loadMore: true);
    expect(app.read(chat).messages, hasLength(75));
    expect(history.seen, ['m26']);
    gate.complete();
    await settle(t);
    expect(app.read(chat).messages.map((m) => m.id), ['m3', 'm2', 'm1']);
    app.dispose();
  });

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
    'scrolls past 50 saved texts while offline without moving the server cursor',
    (t) async {
      final gate = Completer<void>();
      server.holdHistoryResponse = gate.future;
      server.messages.clear();
      final history = _PagedHistory([for (var i = 75; i > 0; i--) message(i)]);
      final app = session(history: history);
      await settle(t);
      final chat = premiumChatProvider(params);
      expect(app.read(chat).messages, hasLength(50));
      expect(app.read(chat).hasMore, isFalse);
      await app.read(chat.notifier).loadMessages(loadMore: true);
      expect(history.seen, ['m26']);
      expect(app.read(chat).messages, hasLength(75));
      expect(receipts(), isEmpty);
      gate.complete();
      await settle(t);
      expect(app.read(chat).messages, isEmpty);
      app.dispose();
    },
  );

  testWidgets(
    'a cold chat shows stored rows while the network is pending, then reconciles an empty page',
    (tester) async {
      final warm = session();
      await settle(tester);
      warm.dispose();
      final gate = Completer<void>();
      server.holdHistoryResponse = gate.future;
      server.messages.clear();
      final app = session();
      await settle(tester);
      final pending = app.read(premiumChatProvider(params));
      expect(pending.isLoading, isTrue);
      expect(pending.messages.map((m) => m.id), ['m3', 'm2', 'm1']);
      gate.complete();
      await settle(tester);
      expect(app.read(premiumChatProvider(params)).messages, isEmpty);
      app.dispose();
    },
  );

  testWidgets('a stale initial page cannot undo a live edit or deletion', (
    tester,
  ) async {
    final gate = Completer<void>();
    server.holdHistoryResponse = gate.future;
    final app = session();
    await settle(tester);
    socket.receive('message_edited', {
      'context': 'friend',
      'contextId': 'f1',
      'messageId': 'm1',
      'newContent': 'Corrected',
    });
    socket.receive('message_deleted', {
      'context': 'friend',
      'contextId': 'f1',
      'messageId': 'm2',
    });
    gate.complete();
    await settle(tester);
    final rows = app.read(premiumChatProvider(params)).messages;
    expect(rows.singleWhere((m) => m.id == 'm1').text, 'Corrected');
    expect(rows.singleWhere((m) => m.id == 'm2').isDeleted, isTrue);
    app.dispose();
  });

  testWidgets(
    'acknowledgements retire stale bodies even without the room echo',
    (tester) async {
      server.messages[0]['senderId'] = me;
      server.messages[1]['senderId'] = me;
      final app = session();
      await settle(tester);
      final provider = premiumChatProvider(params);
      final chat = app.read(provider.notifier);
      final gate = Completer<void>();
      server.holdHistoryResponse = gate.future;
      final refresh = chat.catchUp();
      await settle(tester);
      final edited = chat.editMessage('m1', 'Corrected');
      socket.acks['edit_message']!({'ok': true});
      expect(await edited, isTrue);
      chat.deleteMessage('m2');
      socket.acks['delete_message']!({'ok': true});
      gate.complete();
      await settle(tester);
      await refresh;
      final rows = app.read(provider).messages;
      expect(rows.singleWhere((m) => m.id == 'm1').text, 'Corrected');
      expect(rows.singleWhere((m) => m.id == 'm2').isDeleted, isTrue);
      expect(kept[DirectHistory.key], isNot(contains('Message 1')));
      expect(kept[DirectHistory.key], isNot(contains('Message 2')));
      expect(kept[DirectHistory.key], contains('Message 3'));
      app.dispose();
    },
  );

  testWidgets(
    'only a server acknowledgement adds the outgoing text to phone history',
    (tester) async {
      final app = session();
      await settle(tester);
      await app
          .read(premiumChatProvider(params).notifier)
          .sendTextMessage('For tomorrow');
      await settle(tester);
      final sent = app
          .read(premiumChatProvider(params))
          .messages
          .firstWhere((m) => m.text == 'For tomorrow');
      expect(
        (await DirectHistory().restore(
          '$me',
          'f1',
          '$friend',
        )).map((m) => m.text),
        isNot(contains('For tomorrow')),
      );
      socket.receive('message_ack', {'localId': sent.localId, 'id': 'ack-one'});
      await settle(tester);
      final stored = await DirectHistory().restore('$me', 'f1', '$friend');
      expect(stored.first.text, 'For tomorrow');
      expect(stored.first.id, 'ack-one');
      expect(receipts(), hasLength(1));
      app.dispose();
    },
  );

  testWidgets(
    'closed threads retain a reply reference without copying the source',
    (t) async {
      final inbox = session(open: false);
      final recent = inbox.read(recentChatsProvider);
      recent.keep(params, KeptChat(messages: [message(1)], hasMore: false));
      socket.receive('friend_message', {
        ...row(2),
        'receiverId': me,
        'replyToId': 'm1',
        'replyToText': 'source text',
        'replyToSenderName': 'source author',
      });
      socket.receive('friend_message', {
        ...row(3),
        'receiverId': me,
        'forwardedFromId': 'm1',
      });
      await settle(t);
      final saved = recent.of(params)!.messages;
      expect(saved.map((m) => m.id), ['m2', 'm1']);
      expect(saved.first.replyToId, 'm1');
      expect(saved.first.replyToText, isNull);
      expect(saved.first.replyToSenderName, isNull);
      expect(receipts(), isEmpty);
      inbox.dispose();
    },
  );

  testWidgets(
    'only matching live text extends a previously opened chat in the inbox',
    (tester) async {
      final warm = session();
      await settle(tester);
      warm.dispose();
      final inbox = session(open: false);
      final incoming = {...row(4), 'receiverId': me};
      socket.receive('friend_message', incoming);
      socket.receive('friend_message', incoming);
      socket.receive('friend_message', {
        ...row(5),
        'receiverId': me,
        'disappearAfterSeconds': 30,
      });
      socket.receive('friend_message', {
        ...row(6),
        'receiverId': me,
        'metadata': {'e2ee': {}},
      });
      socket.receive('friend_message', {...row(7), 'receiverId': 9999});
      socket.receive('friend_message', {
        ...row(8, from: 8888),
        'receiverId': me,
      });
      await settle(tester);
      final saved = await inbox
          .read(directHistoryProvider)
          .restore('$me', 'f1', '$friend');
      expect(saved.map((m) => m.id), ['m4', 'm3', 'm2', 'm1']);
      await inbox.read(directHistoryProvider).forget('$me', 'f1');
      socket.receive('friend_message', {...row(9), 'receiverId': me});
      await settle(tester);
      expect(
        await inbox.read(directHistoryProvider).restore('$me', 'f1', '$friend'),
        isEmpty,
      );
      inbox.dispose();
    },
  );

  testWidgets(
    'a closed chat keeps unaffected texts offline after edits and deletions',
    (tester) async {
      final warm = session();
      await settle(tester);
      warm.dispose();
      final inbox = session(open: false);
      final before = jsonDecode(kept[DirectHistory.key]!)['chats']['f1']['at'];
      for (final event in ['message_deleted', 'message_edited']) {
        socket.receive(event, {
          'context': 'friend',
          'contextId': 'f1',
          'messageId': event == 'message_deleted' ? 'm2' : 'm3',
          if (event == 'message_edited') 'newContent': 'unverified edit',
        });
      }
      await settle(tester);
      inbox.dispose();
      final record = kept[DirectHistory.key]!;
      expect(jsonDecode(record)['chats']['f1']['at'], before);
      expect(record, isNot(contains('Message 2')));
      expect(record, isNot(contains('Message 3')));
      expect(record, isNot(contains('unverified edit')));
      server.offline = true;
      final reopened = session();
      await settle(tester);
      expect(
        reopened.read(premiumChatProvider(params)).messages.map((m) => m.id),
        ['m1'],
      );
      reopened.dispose();
    },
  );

  testWidgets(
    'a slow disk read cannot restore rows after the server returns an empty page',
    (tester) async {
      final delayed = _DelayedHistory();
      server.messages.clear();
      final app = session(history: delayed);
      await settle(tester);
      expect(app.read(premiumChatProvider(params)).isLoading, isFalse);
      expect(delayed.started, isTrue);
      delayed.page.complete([message(4)]);
      await settle(tester);
      expect(app.read(premiumChatProvider(params)).messages, isEmpty);
      app.dispose();
    },
  );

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

class _DelayedHistory extends DirectHistory {
  final page = Completer<List<ChatMessage>>();
  bool started = false;
  @override
  Future<List<ChatMessage>> restore(String user, String thread, String peer) {
    started = true;
    return page.future;
  }
}

class _PagedHistory extends DirectHistory {
  _PagedHistory(this.rows);
  final List<ChatMessage> rows;
  final seen = <String>[];
  @override
  Future<List<ChatMessage>> restore(
    String user,
    String thread,
    String peer,
  ) async => rows.take(50).toList();
  @override
  Future<List<ChatMessage>> older(
    String user,
    String thread,
    String peer,
    String beforeId,
  ) async {
    seen.add(beforeId);
    return rows.skip(50).toList();
  }
}
