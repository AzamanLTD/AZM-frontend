// Messages on a bad connection: kept on the phone until the server confirms
// them, sent in order when it can be reached again, and never posted twice.
import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart' show MethodChannel, PlatformException;
import 'package:flutter/widgets.dart' show AppLifecycleState;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:azaman/models/chat_message.dart';
import 'package:azaman/models/user_model.dart';
import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/providers/chat_outbox_sender.dart';
import 'package:azaman/providers/premium_chat_provider.dart';
import 'package:azaman/services/chat_outbox.dart';
import 'package:azaman/services/chat_files.dart';
import 'package:azaman/services/connectivity_service.dart';
import 'package:azaman/services/socket_service.dart';

import '../support/chat_server_fake.dart';

class _OtherMember extends SignedInMember {
  @override
  User? get user => User(
    id: '8',
    username: 'other',
    email: 'other@example.com',
    token: 'tok',
    role: 'USER',
    availableBalance: 0,
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late FakeChatServer server;
  late FakeChatSocket socket;
  late Map<String, String> kept;
  late ProviderContainer container;
  late ProviderSubscription<PremiumChatState> open;

  setUpAll(() => FakeChatServer.install(() => server));
  setUp(() {
    server = FakeChatServer()..add(1, 5);
    socket = prepareChat();
    useSecureStorage(kept = {});
  });
  tearDown(() => SocketService.instance.rawSocketForTesting = null);

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 10));
    }
  }

  ProviderContainer start({AuthProvider Function()? as}) => ProviderContainer(
    overrides: [
      // Text outbox tests have no native file system. File recovery has a separate suite.
      chatFilesProvider.overrideWithValue(ChatFiles(folder: () async => null)),
      authProvider.overrideWith((ref) => as?.call() ?? SignedInMember()),
      connectivityProvider.overrideWith((ref) => const Stream.empty()),
    ],
  );

  late ChatContextParams params;
  PremiumChatNotifier chat() =>
      container.read(premiumChatProvider(params).notifier);
  List<ChatMessage> mine() =>
      open.read().messages.where((m) => m.isMe).toList().reversed.toList();
  List<MessageStatus> statuses() => [for (final m in mine()) m.status];

  Future<void> openApp(
    WidgetTester tester, {
    AuthProvider Function()? as,
  }) async {
    container = start(as: as);
    open = container.listen(premiumChatProvider(params), (_, __) {});
    await settle(tester);
  }

  Future<void> closeApp(WidgetTester tester) async {
    open.close();
    container.dispose();
    await tester.pump(const Duration(minutes: 3));
  }

  void chatTest(
    String name,
    Future<void> Function(WidgetTester) body, {
    ChatContext kind = ChatContext.friend,
  }) {
    testWidgets(name, (tester) async {
      params = ChatContextParams(
        context: kind,
        contextId: kind == ChatContext.group ? 'g1' : 'f1',
      );
      await openApp(tester);
      await body(tester);
      await closeApp(tester);
    });
  }

  void goOffline() {
    server.offline = true;
    socket.connected = false;
    socket.receive('disconnect');
  }

  /// The network is back. The socket may be slower than HTTP, or blocked.
  void goOnline({bool withSocket = true}) {
    server.offline = false;
    if (!withSocket) return;
    socket.connected = true;
    socket.receive('connect');
  }

  List<Map> emitted() => [
    for (final (event, data) in socket.sent)
      if (event.startsWith('send_')) data as Map,
  ];

  for (final kind in [ChatContext.friend, ChatContext.group]) {
    chatTest('$kind keeps the latest reaction during a history read', (
      tester,
    ) async {
      const heart = '\u2764\ufe0f';
      Map<String, List<int>> reactions() =>
          open.read().messages.firstWhere((m) => m.id == 'm5').reactions;
      void update(Map<String, dynamic> value, {String? context}) {
        socket.receive('reaction_updated', {
          'context': context ?? kind.name,
          'messageId': 'm5',
          'reactions': value,
        });
      }

      server.duringRead = () {
        update({
          heart: [me],
        });
        update({
          heart: [me, friend, me],
        });
      };
      await chat().catchUp();
      expect(reactions(), {
        heart: [me, friend],
      });
      update({heart: 'bad'});
      update({}, context: 'trade');
      expect(reactions(), {
        heart: [me, friend],
      });
      server.messages.last['reactions'] = {
        heart: [me, friend, me],
      };
      server.duringRead = () => update({});
      await chat().loadMessages();
      expect(reactions(), isEmpty);
      // A subsequent fresh read is authoritative, and also de-duplicates.
      await chat().catchUp();
      expect(reactions(), {
        heart: [me, friend],
      });
    }, kind: kind);

    chatTest('$kind late acknowledgement cannot unlock a newer reaction', (
      tester,
    ) async {
      const event = 'react_to_message';
      void react() => chat().reactToMessage('m5', '\u{1f44d}');
      react();
      final previous = socket.acks[event]!;
      await tester.pump(const Duration(seconds: 13));
      await settle(tester);
      react();
      previous({'ok': true});
      react();
      expect(socket.sent.where((e) => e.$1 == event), hasLength(2));
      socket.acks[event]!({'ok': true});
    }, kind: kind);
  }

  chatTest('the order written is kept when the phone\'s clock is set back', (
    tester,
  ) async {
    goOffline();
    await chat().sendTextMessage('one');
    await settle(tester);
    await closeApp(tester);
    final record = jsonDecode(kept[ChatOutbox.storageKey]!) as Map;
    final row = (record['messages'] as List).single['message'] as Map;
    row['createdAt'] = DateTime.now()
        .add(const Duration(hours: 1))
        .toUtc()
        .toIso8601String();
    kept[ChatOutbox.storageKey] = jsonEncode(record);

    await openApp(tester);
    await chat().sendTextMessage('two');
    await chat().sendTextMessage('three');
    await settle(tester);
    expect([for (final m in mine()) m.text], ['one', 'two', 'three']);
    await closeApp(tester);
    await openApp(tester);
    expect([for (final m in mine()) m.text], ['one', 'two', 'three']);
  });

  for (final kind in [ChatContext.friend, ChatContext.group]) {
    final event = kind == ChatContext.group
        ? 'new_group_message'
        : 'friend_message';
    chatTest(
      '${kind.name}: a peer using the same client key cannot replace a pending send',
      (tester) async {
        await chat().sendTextMessage('mine');
        await settle(tester);
        final id = mine().single.localId;
        final peer = row(6)..['localId'] = id;
        server.messages.add(peer);
        socket.receive(event, peer);
        socket.receive(event, peer);
        expect(open.read().messages.where((m) => m.id == 'm6'), hasLength(1));
        await chat().catchUp();
        await settle(tester);
        expect(mine().single.text, 'mine');
        expect(mine().single.id, isEmpty);
        expect(
          open.read().messages.map((m) => m.localId).toSet(),
          hasLength(open.read().messages.length),
        );
        socket.receive('message_ack', {'localId': id, 'id': 'stored'});
        expect(mine().single.id, 'stored');
        expect(open.read().messages.where((m) => m.id == 'm6'), hasLength(1));
      },
      kind: kind,
    );

    chatTest(
      '${kind.name}: an echo without a server ID cannot confirm delivery',
      (tester) async {
        await chat().sendTextMessage('mine');
        await settle(tester);
        final id = mine().single.localId;
        socket.receive(event, {...row(6, from: me), 'localId': id, 'id': ''});
        expect(statuses(), [MessageStatus.sending]);
        server.messages.add({...row(6, from: me), 'localId': id, 'id': ''});
        await chat().loadMessages();
        await settle(tester);
        expect(statuses(), [MessageStatus.sending]);
        expect(kept, contains(ChatOutbox.storageKey));
        socket.receive(event, {...row(6, from: me), 'localId': id});
        expect(mine().single.id, 'm6');
        expect(statuses(), [MessageStatus.sent]);
      },
      kind: kind,
    );

    chatTest(
      '${kind.name}: a late acknowledgement preserves read status on a keyless echo',
      (tester) async {
        await chat().sendTextMessage('already seen');
        await settle(tester);
        final id = mine().single.localId;
        socket.receive(event, {
          ...row(6, from: me, isRead: true),
          'localId': null,
          'content': 'already seen',
        });
        for (var i = 0; i < 2; i++) {
          socket.receive('message_ack', {'localId': id, 'id': 'm6'});
          expect(mine().single.localId, id);
          expect(statuses(), [MessageStatus.read]);
        }
      },
      kind: kind,
    );

    chatTest(
      '${kind.name}: late acknowledgements keep the edit and reactions',
      (tester) async {
        chat().setDisappearTimer(60);
        await chat().sendTextMessage('before');
        await settle(tester);
        final id = mine().single.localId;
        socket.receive(event, {
          ...row(6, from: me),
          'localId': null,
          'content': 'before',
        });
        socket.receive('message_edited', {
          'context': kind.name,
          'messageId': 'm6',
          'newContent': 'after',
        });
        socket.receive('reaction_updated', {
          'context': kind.name,
          'messageId': 'm6',
          'reactions': {
            '👍': [friend],
          },
        });
        socket.receive('message_ack', {'localId': id, 'id': 'm6'});
        final at = mine().single.timestamp;
        socket.receive('message_ack', {
          'localId': id,
          'id': 'm6',
          'createdAt': at.add(const Duration(minutes: 1)).toIso8601String(),
        });
        final message = mine().single;
        expect(message.localId, id);
        expect(message.isEdited, isTrue);
        expect(message.text, 'after');
        expect(message.reactions['👍'], [friend]);
        expect(message.timestamp, at);
        expect(message.expiresAt, at.add(const Duration(seconds: 60)));
      },
      kind: kind,
    );

    chatTest(
      '${kind.name}: a late acknowledgement cannot restore a deleted echo',
      (tester) async {
        await chat().sendTextMessage('withdrawn');
        await settle(tester);
        final id = mine().single.localId;
        socket.receive(event, {...row(6, from: me), 'localId': null});
        final foreign = {'messageId': 'm6', 'contextId': 'another'};
        socket.receive('message_edited', {...foreign, 'newContent': 'wrong'});
        socket.receive('message_deleted', foreign);
        final echo = mine().singleWhere((m) => m.id == 'm6');
        expect(echo.isEdited, isFalse);
        expect(echo.isDeleted, isFalse);
        socket.receive('message_deleted', {
          'messageId': 'm6',
          'context': kind.name,
        });
        socket.receive('message_ack', {'localId': id, 'id': 'm6'});
        await settle(tester);
        expect(mine().single.localId, id);
        expect(mine().single.isDeleted, isTrue);
        expect(kept, isNot(contains(ChatOutbox.storageKey)));
      },
      kind: kind,
    );

    chatTest(
      '${kind.name}: messages written offline survive a restart and go out in '
      'order, each once',
      (tester) async {
        goOffline();
        for (final text in ['one', 'two', 'three']) {
          await chat().sendTextMessage(text);
        }
        await settle(tester);
        expect(statuses(), List.filled(3, MessageStatus.waiting));
        final written = [for (final m in mine()) m.localId];

        // Only in the encrypted store.
        expect(kept[ChatOutbox.storageKey], contains('three'));
        final prefs = await SharedPreferences.getInstance();
        for (final key in prefs.getKeys()) {
          expect('${prefs.get(key)}', isNot(contains('three')));
        }

        await closeApp(tester);
        await openApp(tester);
        expect([for (final m in mine()) m.text], ['one', 'two', 'three']);
        expect(statuses(), List.filled(3, MessageStatus.waiting));

        goOnline();
        await settle(tester);
        // One at a time: the second leaves when the first is confirmed.
        for (var n = 0; n < 3; n++) {
          expect(emitted(), hasLength(n + 1));
          expect(emitted()[n]['localId'], written[n]);
          expect(statuses()[n], MessageStatus.sending);
          final stored = server.store(emitted()[n]);
          socket.receive('message_ack', {
            'localId': written[n],
            'id': stored['id'],
            'createdAt': stored['createdAt'],
          });
          expect(statuses()[n], MessageStatus.sent);
          await settle(tester);
        }
        expect(emitted(), hasLength(3));
        expect(server.posts, isEmpty);
        expect(kept, isNot(contains(ChatOutbox.storageKey)));

        await closeApp(tester);
        await openApp(tester);
        expect(statuses(), List.filled(3, MessageStatus.sent));
      },
      kind: kind,
    );

    chatTest(
      '${kind.name}: a message whose HTTP answer was lost is found, not posted '
      'again, even after a restart',
      (tester) async {
        socket.connected = false;
        server.loseAnswers = true;
        server.onStored = () => server.offline = true;
        await chat().sendTextMessage('  on my way ');
        await settle(tester);
        // Stored by the server, which kept no localId for it.
        expect(server.posts.single['localId'], mine().single.localId);
        expect(statuses(), [MessageStatus.waiting]);

        await closeApp(tester);
        server.offline = false;
        await openApp(tester);
        await settle(tester);
        expect(server.posts, hasLength(1));
        expect(emitted(), isEmpty);
        expect(statuses(), [MessageStatus.sent]);
        expect(mine().single.text, 'on my way');
      },
      kind: kind,
    );
  }

  chatTest('two messages that say the same are both sent, once each', (
    tester,
  ) async {
    goOffline();
    await chat().sendTextMessage('ok');
    await chat().sendTextMessage('ok');
    await settle(tester);
    await closeApp(tester);
    server.offline = false;
    server.loseAnswers = true;
    await openApp(tester);
    await tester.pump(const Duration(minutes: 2));
    await settle(tester);
    expect(statuses(), [MessageStatus.sent, MessageStatus.sent]);
    expect(server.posts, hasLength(2));
    expect(server.posts.map((p) => p['localId']).toSet(), hasLength(2));
  });

  chatTest('a send the socket lost goes out again under the same id', (
    tester,
  ) async {
    await chat().sendTextMessage('hello');
    expect(statuses(), [MessageStatus.sending]);
    goOffline();
    await tester.pump(const Duration(seconds: 8));
    await settle(tester);
    expect(statuses(), [MessageStatus.waiting]);

    goOnline();
    await settle(tester);
    expect(emitted(), hasLength(2));
    expect(emitted()[1]['localId'], emitted()[0]['localId']);
    expect(statuses(), [MessageStatus.sending]);
  });

  chatTest('a send the server kept is confirmed when the connection returns', (
    tester,
  ) async {
    await chat().sendTextMessage('hello');
    server.store(emitted().single);
    goOffline();
    await tester.pump(const Duration(seconds: 8));
    goOnline();
    await settle(tester);
    expect(emitted(), hasLength(1));
    expect(statuses(), [MessageStatus.sent]);
  });

  chatTest('nothing is repeated over a connection that may still carry it', (
    tester,
  ) async {
    // The phone lost the network and the socket has not noticed.
    server.offline = true;
    await chat().sendTextMessage('hello');
    await tester.pump(const Duration(seconds: 8));
    await settle(tester);
    expect(statuses(), [MessageStatus.waiting]);

    server.offline = false;
    await tester.pump(const Duration(seconds: 30));
    await settle(tester);
    expect(emitted(), hasLength(1));

    // Late, but it did arrive.
    server.store(emitted().single);
    await tester.pump(const Duration(seconds: 60));
    await settle(tester);
    expect(emitted(), hasLength(1));
    expect(statuses(), [MessageStatus.sent]);
  });

  chatTest('a late acknowledgement confirms a waiting message', (tester) async {
    server.offline = true;
    await chat().sendTextMessage('hello');
    await tester.pump(const Duration(seconds: 8));
    await settle(tester);
    socket.receive('message_ack', {
      'localId': emitted().single['localId'],
      'id': 'late',
    });
    expect(statuses(), [MessageStatus.sent]);
    await settle(tester);
    expect(kept, isNot(contains(ChatOutbox.storageKey)));
  });

  chatTest('a sent message is found behind many newer ones', (tester) async {
    await chat().sendTextMessage('hello');
    server.store(emitted().single);
    goOffline();
    await tester.pump(const Duration(seconds: 8));
    await settle(tester);
    server.add(2000, 2119);
    goOnline();
    await settle(tester);
    expect(emitted(), hasLength(1));
    expect(statuses(), [MessageStatus.sent]);
  });

  chatTest('a refusal is final: it says why, survives a restart, and is not '
      'sent by itself', (tester) async {
    socket.connected = false;
    server.refusal = {
      'code': 'CANNOT_CONTACT',
      'message': 'You cannot send this to them.',
    };
    await chat().sendTextMessage('hello');
    await settle(tester);
    expect(statuses(), [MessageStatus.failed]);
    final id = mine().single.localId;
    expect(chat().failureReason(id), 'You cannot send this to them.');

    await closeApp(tester);
    socket.connected = true;
    await openApp(tester);
    goOnline();
    await settle(tester);
    expect(statuses(), [MessageStatus.failed]);
    expect(chat().failureReason(id), 'You cannot send this to them.');
    expect(emitted(), isEmpty);

    // "Try again" sends it once, under the same id.
    chat().retryMessage(id);
    chat().retryMessage(id);
    await settle(tester);
    expect(emitted().single['localId'], id);
  });

  chatTest('the socket refusing contact fails the message, says why, and '
      'nothing sends it again by itself', (tester) async {
    await chat().sendTextMessage('hello');
    final id = mine().single.localId;
    // The refusal as the server words it for a socket.
    socket.receive('message_error', {
      'reason': 'CANNOT_CONTACT',
      'code': 'CANNOT_CONTACT',
      'message': 'You cannot send this to them.',
      'localId': id,
    });
    await settle(tester);
    expect(statuses(), [MessageStatus.failed]);
    expect(chat().failureReason(id), 'You cannot send this to them.');

    goOffline();
    await settle(tester);
    goOnline();
    await tester.pump(const Duration(minutes: 2));
    await settle(tester);
    expect(statuses(), [MessageStatus.failed]);
    expect(emitted(), hasLength(1));
    expect(server.posts, isEmpty);
  });

  chatTest('a failed message does not hold up the ones behind it', (
    tester,
  ) async {
    socket.connected = false;
    server.refusal = {'message': 'No.'};
    await chat().sendTextMessage('refused');
    await settle(tester);
    server.refusal = null;
    await chat().sendTextMessage('fine');
    await settle(tester);
    expect(statuses(), [MessageStatus.failed, MessageStatus.sent]);
  });

  chatTest('"Delete" forgets a waiting message for good', (tester) async {
    goOffline();
    await chat().sendTextMessage('never mind');
    await settle(tester);
    chat().discardMessage(mine().single.localId);
    await settle(tester);
    expect(mine(), isEmpty);
    expect(kept, isNot(contains(ChatOutbox.storageKey)));
    goOnline();
    await settle(tester);
    expect(emitted(), isEmpty);
    expect(server.posts, isEmpty);
  });

  chatTest('a photo keeps what it is made of across a restart', (tester) async {
    goOffline();
    await chat().sendMediaMessage(
      mediaUrl: 'https://media.example.com/a.jpg',
      mediaType: 'image',
      messageType: 'IMAGE',
      mimeType: 'image/jpeg',
      size: 1234,
      caption: 'Look',
      width: 800,
      height: 600,
      replyToId: 'm1',
      replyToText: 'Message 1',
      replyToSenderName: 'ama',
    );
    await settle(tester);
    await closeApp(tester);
    await openApp(tester);
    goOnline();
    await settle(tester);
    final out = emitted().single;
    expect(out['messageType'], 'IMAGE');
    expect(out['content'], 'Look');
    expect(out['mediaUrl'], 'https://media.example.com/a.jpg');
    expect(out['mediaMimeType'], 'image/jpeg');
    expect(out['mediaSize'], 1234);
    expect(out['mediaWidth'], 800);
    expect(out['mediaHeight'], 600);
    expect(out['replyToId'], 'm1');
    expect(out['replyToSenderName'], 'ama');
  });

  chatTest('a disappearing text waits for the route that keeps its timer', (
    tester,
  ) async {
    socket.connected = false;
    chat().setDisappearTimer(60);
    await chat().sendTextMessage('secret');
    await settle(tester);
    expect(server.posts, isEmpty);
    expect(statuses(), [MessageStatus.waiting]);
    goOnline();
    await settle(tester);
    expect(emitted().single['disappearAfterSeconds'], 60);
  });

  chatTest('a damaged or foreign row cannot block or join a retry', (
    tester,
  ) async {
    goOffline();
    await chat().sendTextMessage('keep this');
    await settle(tester);
    final id = mine().single.localId;
    await closeApp(tester);

    final record = jsonDecode(kept[ChatOutbox.storageKey]!) as Map;
    final original = (record['messages'] as List).single as Map;
    record['messages'] = [
      {...original, 'reason': 42},
      {
        ...original,
        'message': {
          ...(original['message'] as Map),
          'senderId': '8',
          'content': 'another account',
        },
      },
      original,
    ];
    kept[ChatOutbox.storageKey] = jsonEncode(record);
    await openApp(tester);
    expect(mine().single.text, 'keep this');
    goOnline();
    await settle(tester);
    expect(emitted().single['localId'], id);
    expect(emitted().single['content'], 'keep this');
  });

  chatTest(
    'a fresh login cannot resume the previous session through an old chat',
    (tester) async {
      goOffline();
      await chat().sendTextMessage('only before sign out');
      await settle(tester);
      final outbox = container.read(chatOutboxProvider);
      unawaited(outbox.clear());
      bool reopened = false;
      unawaited(
        outbox.open('$me').then((_) {
          reopened = true;
        }),
      );
      await settle(tester);
      expect(reopened, isTrue);
      goOnline();
      unawaited(chat().resumeSending());
      await settle(tester);
      expect(emitted(), isEmpty);
      expect(outbox.items, isEmpty);
      expect(kept, isNot(contains(ChatOutbox.storageKey)));
    },
  );

  chatTest(
    'damaged targets, date and server ids cannot become pending retries',
    (tester) async {
      goOffline();
      await chat().sendTextMessage('temporary');
      await settle(tester);
      final original = container.read(chatOutboxProvider).items.single.toJson();
      final row = original['message'] as Map;
      for (final chat in [
        'friend:',
        'other:x',
        'group:f/other',
        'friend:f:1',
      ]) {
        expect(UnsentMessage.fromJson({...original, 'chat': chat}), isNull);
      }
      for (final change in [
        {'createdAt': 'unavailable'},
        {'localId': 42},
        {'localId': '', 'id': 'remote'},
        {'id': 'already-sent'},
      ]) {
        expect(
          UnsentMessage.fromJson({
            ...original,
            'message': {...row, ...change},
          }),
          isNull,
        );
      }
      expect(UnsentMessage.fromJson(original)?.chat, 'friend:f1');
    },
  );

  chatTest('another account finds nothing, and the record goes', (
    tester,
  ) async {
    goOffline();
    await chat().sendTextMessage('private');
    await settle(tester);
    await closeApp(tester);
    await openApp(tester, as: _OtherMember.new);
    expect(open.read().messages.where((m) => m.text == 'private'), isEmpty);
    expect(kept, isNot(contains(ChatOutbox.storageKey)));
  });

  chatTest('signing out deletes what was kept, also from a late write', (
    tester,
  ) async {
    goOffline();
    await chat().sendTextMessage('private');
    await settle(tester);
    final outbox = container.read(chatOutboxProvider);
    final unsent = outbox.items.single;
    unawaited(outbox.save('$me', unsent));
    unawaited(outbox.clear());
    unawaited(outbox.save('$me', unsent));
    await settle(tester);
    expect(outbox.items, isEmpty);
    expect(kept, isNot(contains(ChatOutbox.storageKey)));
  });

  testWidgets('waiting messages go out although their chat is closed', (
    tester,
  ) async {
    params = const ChatContextParams(
      context: ChatContext.friend,
      contextId: 'f1',
    );
    await openApp(tester);
    goOffline();
    await chat().sendTextMessage('hello');
    await settle(tester);
    await closeApp(tester);

    container = start();
    container.listen(chatOutboxSenderProvider, (_, __) {});
    await settle(tester);
    goOnline();
    await settle(tester);
    final id = emitted().single['localId'];
    socket.receive('message_ack', {'localId': id, 'id': 'stored'});
    await settle(tester);
    expect(kept, isNot(contains(ChatOutbox.storageKey)));
    expect(container.exists(premiumChatProvider(params)), isFalse);
    container.dispose();
    await tester.pump(const Duration(minutes: 3));
  });

  for (final kind in [ChatContext.friend, ChatContext.group]) {
    chatTest('$kind restores a locked outbox on resume without another send', (
      tester,
    ) async {
      goOffline();
      await chat().sendTextMessage('before unlock');
      await settle(tester);
      final saved = kept[ChatOutbox.storageKey]!;
      await closeApp(tester);
      kept[ChatOutbox.storageKey] = '{';
      await openApp(tester);
      container.listen(chatOutboxSenderProvider, (_, __) {});
      await settle(tester);
      final box = container.read(chatOutboxProvider);
      expect(box.waitingForStorage, isTrue);
      expect(mine(), isEmpty);
      kept[ChatOutbox.storageKey] = saved;
      await box.recoverStorage('different-account');
      expect(box.waitingForStorage, isTrue);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await settle(tester);
      expect(box.waitingForStorage, isFalse);
      expect(mine().single.text, 'before unlock');
      expect(mine().single.status, MessageStatus.waiting);
      await box.recoverStorage('$me');
      expect(box.items, hasLength(1));
      goOnline();
      await settle(tester);
      expect(emitted(), hasLength(1));
      expect(mine(), hasLength(1));
    }, kind: kind);
  }

  chatTest(
    'storage recovery retries the latest unsaved state only for the active account',
    (tester) async {
      goOffline();
      final box = container.read(chatOutboxProvider);
      const channel = MethodChannel(
        'plugins.it_nomads.com/flutter_secure_storage',
      );
      var writes = 0;
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (
        call,
      ) async {
        final args = call.arguments as Map;
        if (args['key'] != ChatOutbox.storageKey) return null;
        if (call.method == 'write') {
          if (++writes == 1) throw PlatformException(code: 'locked');
          kept[ChatOutbox.storageKey] = args['value'] as String;
        }
        return null;
      });
      try {
        await chat().sendTextMessage('retry the save');
        await settle(tester);
        expect(writes, 1);
        expect(kept, isNot(contains(ChatOutbox.storageKey)));
        await box.recoverStorage('different-account');
        expect(writes, 1);
        await Future.wait([
          box.recoverStorage('$me'),
          box.recoverStorage('$me'),
        ]);
        expect(writes, 2);
        expect(kept[ChatOutbox.storageKey], contains('retry the save'));
        expect(mine(), hasLength(1));
        expect(emitted(), isEmpty);
      } finally {
        useSecureStorage(kept);
      }
    },
  );

  chatTest('an unreadable queue survives new sends and merges after recovery', (
    tester,
  ) async {
    goOffline();
    await chat().sendTextMessage('first');
    await settle(tester);
    final stored = kept[ChatOutbox.storageKey]!;
    final box = ChatOutbox(files: ChatFiles(folder: () async => null));
    kept[ChatOutbox.storageKey] = '{';
    await box.open('$me');
    expect(box.items, isEmpty);
    final original = (jsonDecode(stored)['messages'] as List).single;
    original['message']['localId'] = 'later';
    final later = UnsentMessage.fromJson(original)!;
    await box.save('$me', later);
    expect(kept[ChatOutbox.storageKey], '{');
    kept[ChatOutbox.storageKey] = stored;
    await box.save('$me', later);
    expect(box.items, hasLength(2));
    expect(jsonDecode(kept[ChatOutbox.storageKey]!)['messages'], hasLength(2));
    await box.clear();
    expect(kept, isNot(contains(ChatOutbox.storageKey)));
  });

  test('a record that cannot be read is skipped', () {
    expect(UnsentMessage.fromJson(jsonDecode('{"chat":"friend:f1"}')), isNull);
    expect(UnsentMessage.fromJson('nonsense'), isNull);
  });
}
