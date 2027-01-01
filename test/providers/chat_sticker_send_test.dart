// Stickers in personal chats: what leaves the phone, and when a sticker may
// show as sent. The server cannot recognise a repeated message, so a sticker
// must never go out by two routes, and a retry must look before it sends.
import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:socket_io_client/socket_io_client.dart' as io;

import 'package:azaman/models/chat_message.dart';
import 'package:azaman/models/user_model.dart';
import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/providers/friend_provider.dart';
import 'package:azaman/providers/premium_chat_provider.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/services/socket_service.dart';

const _wave = 'assets/stickers/packs/BoysClub-05.tgs';
const _heart = 'assets/stickers/packs/ResistanceDog-02.tgs';
const _friend = ChatContextParams(
  context: ChatContext.friend,
  contextId: 'fs-1',
);
const _group = ChatContextParams(context: ChatContext.group, contextId: 'g-1');

/// An in-memory socket: it records what the app sends and lets the test play
/// the server's events.
class _FakeSocket extends Fake implements io.Socket {
  @override
  bool connected = true;

  final sent = <(String, dynamic)>[];
  final _handlers = <String, List<Function>>{};

  @override
  void emit(String event, [dynamic data]) => sent.add((event, data));

  @override
  Function() on(String event, dynamic Function(dynamic) handler) {
    final handlers = _handlers.putIfAbsent(event, () => [])..add(handler);
    return () => handlers.remove(handler);
  }

  void receive(String event, Map<String, dynamic> data) {
    for (final handler in [...?_handlers[event]]) {
      handler(data);
    }
  }

  List<Map> of(String event) => [
    for (final (name, data) in sent)
      if (name == event) data as Map,
  ];
}

class _FixedAuth extends AuthProvider {
  @override
  User? get user => User(
    id: '7',
    username: 'me',
    email: 'me@example.com',
    token: 'tok',
    role: 'USER',
    availableBalance: 0,
  );
  @override
  Future<void> fetchUserDetails() async {}
}

final _start = DateTime.utc(2025, 12, 20, 9);

/// A message as the server's history returns it.
Map<String, dynamic> _row(
  String id, {
  String? localId,
  int senderId = 7,
  int minute = 30,
  String type = 'STICKER',
  String? sticker = _wave,
}) => {
  'id': id,
  'localId': localId,
  'senderId': senderId,
  'messageType': type,
  'content': '',
  'stickerAssetPath': sticker,
  'stickerIsAnimated':
      sticker?.endsWith('.tgs') == true || sticker?.endsWith('.json') == true
      ? true
      : null,
  'createdAt': _start.add(Duration(minutes: minute)).toIso8601String(),
};

http.Response _json(Object body, [int status = 200]) => http.Response(
  jsonEncode(body),
  status,
  headers: {'content-type': 'application/json'},
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late _FakeSocket socket;
  late List<Map<String, dynamic>> history; // newest first
  late List<http.Request> posts;
  late int reads;
  late Future<http.Response> Function(http.Request) onPost;
  late bool historyDown;

  setUpAll(() {
    // The app's one API client is made on first use, so it is made here with
    // a client that never touches a network.
    http.runWithClient(
      () => apiClient,
      () => MockClient((request) async {
        if (request.method == 'POST') {
          posts.add(request);
          return onPost(request);
        }
        reads++;
        if (historyDown) throw http.ClientException('offline');
        return _json({
          'success': true,
          'messages': history,
          'hasMore': false,
          'nextCursor': null,
        });
      }),
    );
  });

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    TestWidgetsFlutterBinding.ensureInitialized().defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.it_nomads.com/flutter_secure_storage'),
          (call) async => null,
        );
    socket = _FakeSocket();
    SocketService.instance.rawSocketForTesting = socket;
    history = [
      _row('old', senderId: 2, minute: 0, type: 'TEXT', sticker: null),
    ];
    posts = [];
    reads = 0;
    historyDown = false;
    onPost = (_) async => _json({'message': _row('srv-1')}, 201);
  });

  tearDown(() => SocketService.instance.rawSocketForTesting = null);

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 10));
    }
  }

  /// Opens [params], runs [body], then closes the chat and lets every timer
  /// run out.
  void chatTest(
    String name,
    Future<void> Function(
      WidgetTester tester,
      PremiumChatNotifier chat,
      List<ChatMessage> Function() messages,
    )
    body, {
    ChatContextParams params = _friend,
  }) {
    testWidgets(name, (tester) async {
      final container = ProviderContainer(
        overrides: [authProvider.overrideWith((ref) => _FixedAuth())],
      );
      final sub = container.listen(premiumChatProvider(params), (_, __) {});
      await settle(tester);
      await body(
        tester,
        container.read(premiumChatProvider(params).notifier),
        () => sub.read().messages,
      );
      sub.close();
      container.dispose();
      await tester.pump(const Duration(seconds: 8));
    });
  }

  chatTest('receipts cannot confirm unsent sends or downgrade read', (
    tester,
    chat,
    messages,
  ) async {
    chat.sendSticker(_wave);
    final first = messages().first.localId;
    socket.receive('message_ack', {'localId': first, 'id': 'stored'});
    chat.sendSticker(_heart);
    socket.receive('message_error', {'localId': messages().first.localId});
    chat.sendSticker(_wave);
    socket.receive('messages_read', {'contextId': 'fs-1'});
    socket.receive('message_delivered', {'id': 'stored'});
    socket.receive('message_ack', {'localId': first, 'id': 'stored'});
    expect(messages().take(3).map((m) => m.status), [
      MessageStatus.sending,
      MessageStatus.failed,
      MessageStatus.read,
    ]);
    await tester.pump(const Duration(seconds: 8));
    await settle(tester);
    expect(messages().first.status, MessageStatus.failed);
  });

  chatTest(
    'a replacement socket receives exactly one listener and confirms sends',
    (tester, chat, messages) async {
      final next = _FakeSocket();
      SocketService.instance.rawSocketForTesting = null;
      SocketService.instance.rawSocketForTesting = next;
      SocketService.instance.rawSocketForTesting = next;
      expect(socket._handlers.values.every((list) => list.isEmpty), isTrue);
      expect(next._handlers['message_ack'], hasLength(1));
      chat.sendSticker(_heart);
      next.receive('message_ack', {
        'localId': messages().first.localId,
        'id': 's',
      });
      expect(messages().first.status, MessageStatus.sent);
    },
  );

  chatTest('offline text only goes through HTTP', (
    tester,
    chat,
    messages,
  ) async {
    socket.connected = false;
    await chat.sendTextMessage('once');
    await settle(tester);
    expect(socket.of('send_friend_message_v2'), isEmpty);
    expect(posts, hasLength(1));
    expect(messages().first.status, MessageStatus.sent);
  });

  chatTest('lost text acknowledgement checks history without posting again', (
    tester,
    chat,
    messages,
  ) async {
    await chat.sendTextMessage('once');
    history.insert(
      0,
      _row(
        'saved',
        localId: messages().first.localId,
        type: 'TEXT',
        sticker: null,
      ),
    );
    await tester.pump(const Duration(seconds: 8));
    await settle(tester);
    expect(posts, isEmpty);
    expect(messages().first.id, 'saved');
  });

  chatTest('closing a chat cancels the pending text timeout', (
    tester,
    chat,
    messages,
  ) async {
    await chat.sendTextMessage('once');
    addTearDown(() => expect(posts, isEmpty));
  });

  chatTest('identical concurrent offline stickers do not share a row', (
    tester,
    chat,
    messages,
  ) async {
    socket.connected = false;
    final first = Completer<http.Response>();
    final second = Completer<http.Response>();
    onPost = (_) => posts.length == 1 ? first.future : second.future;
    chat.sendSticker(_wave);
    await settle(tester);
    chat.sendSticker(_wave);
    await settle(tester);
    history.insert(0, _row('second'));
    first.complete(_json({}, 503));
    await settle(tester);
    second.complete(_json({'message': history.first}, 201));
    await settle(tester);
    expect(messages().where((m) => m.isMe).map((m) => m.status), [
      MessageStatus.sent,
      MessageStatus.failed,
    ]);
  });

  test('friend listeners follow socket replacement and detach on dispose', () {
    final container = ProviderContainer(
      overrides: [authProvider.overrideWith((ref) => _FixedAuth())],
    );
    container.read(friendProvider);
    final next = _FakeSocket();
    SocketService.instance.rawSocketForTesting = next;
    expect(socket._handlers['friend_message'], isEmpty);
    expect(next._handlers['friend_message'], hasLength(1));
    container.dispose();
    expect(next._handlers['friend_message'], isEmpty);
  });

  test('failed disappearing messages survive until confirmed', () {
    final failed = ChatMessage.optimistic(
      localId: 'one',
      senderId: '7',
      text: '',
      kind: MessageKind.sticker,
      disappearAfterSeconds: 30,
    ).copyWith(status: MessageStatus.failed, expiresAt: _start);
    expect(failed.isExpired, isFalse);
    final sent = failed.upgradeWithAck('stored', _start);
    expect(sent.expiresAt, _start.add(const Duration(seconds: 30)));
    expect(sent.isExpired, isTrue);
  });

  for (final params in [_friend, _group]) {
    final where = params.context.name;
    final isGroup = params.context == ChatContext.group;
    final sendEvent = isGroup ? 'send_group_message' : 'send_friend_message_v2';

    for (final kind in ['text', 'sticker', 'photo']) {
      chatTest(
        'a $where $kind reply keeps the timed target without its words',
        (tester, chat, messages) async {
          socket.receive(isGroup ? 'new_group_message' : 'friend_message', {
            ..._row('temporary', senderId: 2, type: 'TEXT', sticker: null),
            (isGroup ? 'groupId' : 'friendshipId'): params.contextId,
            'content': 'Temporary gate code',
            'expiresAt': DateTime.now()
                .toUtc()
                .add(const Duration(hours: 1))
                .toIso8601String(),
          });
          final original = messages().first;
          expect(original.id, 'temporary');
          expect(original.replySnippet, isNull);
          // Even an older caller passing raw text must not put it in a reply.
          switch (kind) {
            case 'text':
              await chat.sendTextMessage(
                'Got it',
                replyToId: original.id,
                replyToText: original.text,
              );
            case 'sticker':
              expect(
                chat.sendSticker(
                  _wave,
                  replyToId: original.id,
                  replyToText: original.text,
                ),
                isTrue,
              );
            case 'photo':
              await chat.sendMediaMessage(
                mediaUrl: 'https://example.org/photo.jpg',
                mediaType: 'image',
                messageType: 'IMAGE',
                replyToId: original.id,
                replyToText: original.text,
              );
          }
          await settle(tester);
          final out = socket.of(sendEvent).single;
          expect(out['replyToId'], original.id);
          expect(out.containsKey('replyToText'), isFalse);
          expect(messages().first.replyToId, original.id);
          expect(messages().first.replyToText, isNull);
        },
        params: params,
      );
    }

    for (final path in [
      'assets/stickers/packs/BoysClub-30.tgs',
      'assets/stickers/packs/ResistanceDog-25.tgs',
    ]) {
      chatTest('$where sends $path once and waits for confirmation', (
        tester,
        chat,
        messages,
      ) async {
        expect(chat.sendSticker(path), isTrue);
        final out = socket.of(sendEvent).single;
        expect(out['stickerAssetPath'], path);
        expect(out['stickerIsAnimated'], isTrue);
        expect(messages().first.status, MessageStatus.sending);
        socket.receive('message_ack', {
          'localId': out['localId'],
          'id': 'pack-id',
          'createdAt': _start.toIso8601String(),
        });
        expect(messages().first.status, MessageStatus.sent);
        expect(messages().first.stickerAssetPath, path);
      }, params: params);
    }

    chatTest('a $where sticker goes out once with its picture and shows as '
        'sent only after the server confirms', (tester, chat, messages) async {
      expect(chat.sendSticker(_heart), isTrue);

      final out = socket.of(sendEvent).single;
      expect(out['messageType'], 'STICKER');
      expect(out['stickerAssetPath'], _heart);
      expect(out['stickerIsAnimated'], isTrue);
      expect(out['content'], '');
      expect(out[isGroup ? 'groupId' : 'friendshipId'], params.contextId);
      expect(messages().first.kind, MessageKind.sticker);
      expect(messages().first.stickerAssetPath, _heart);
      expect(messages().first.isAnimatedSticker, isTrue);
      expect(messages().first.status, MessageStatus.sending);

      socket.receive('message_ack', {
        'localId': out['localId'],
        'id': 'srv-9',
        'createdAt': _start.toIso8601String(),
      });
      expect(messages().first.id, 'srv-9');
      expect(messages().first.status, MessageStatus.sent);
      expect(messages().first.stickerAssetPath, _heart);

      await tester.pump(const Duration(seconds: 8));
      expect(posts, isEmpty);
      expect(socket.of(sendEvent), hasLength(1));
    }, params: params);

    chatTest('a $where sticker from someone else is read', (
      tester,
      chat,
      messages,
    ) async {
      socket.receive(isGroup ? 'new_group_message' : 'friend_message', {
        ..._row('in-1', localId: 'theirs', senderId: 2, sticker: _heart),
        (isGroup ? 'groupId' : 'friendshipId'): params.contextId,
      });
      expect(messages().first.isMe, isFalse);
      expect(messages().first.kind, MessageKind.sticker);
      expect(messages().first.stickerAssetPath, _heart);
      expect(messages().first.isAnimatedSticker, isTrue);
    }, params: params);

    chatTest('a $where sticker uses the REST route while the socket is '
        'disconnected', (tester, chat, messages) async {
      socket.connected = false;
      chat.sendSticker(_wave);
      await settle(tester);

      expect(socket.of(sendEvent), isEmpty);
      final post = posts.single;
      expect(
        post.url.path,
        endsWith(
          isGroup ? '/group-chats/g-1/messages' : '/friends/chat/fs-1/messages',
        ),
      );
      final body = jsonDecode(post.body) as Map;
      expect(body[isGroup ? 'type' : 'messageType'], 'STICKER');
      expect(body['stickerAssetPath'], _wave);
      expect(body['stickerIsAnimated'], isTrue);
      expect(messages().first.id, 'srv-1');
      expect(messages().first.status, MessageStatus.sent);
    }, params: params);
  }

  for (final context in [ChatContext.trade, ChatContext.ticket]) {
    final params = ChatContextParams(context: context, contextId: 'x-1');
    chatTest('a ${context.name} chat sends no sticker', (
      tester,
      chat,
      messages,
    ) async {
      final before = messages().length;
      expect(params.allowsStickers, isFalse);
      expect(chat.sendSticker(_wave), isFalse);
      await settle(tester);
      expect(messages(), hasLength(before));
      expect(posts, isEmpty);
      expect(
        socket.sent.where(
          (e) => e.$2 is Map && (e.$2 as Map).containsKey('stickerAssetPath'),
        ),
        isEmpty,
      );
    }, params: params);
  }

  chatTest('only the app\'s own stickers can be sent', (
    tester,
    chat,
    messages,
  ) async {
    for (final path in [
      '',
      'assets/private.png',
      'https://example.com/a.png',
      'assets/stickers/static/wave.png',
      'assets/stickers/animated/heart.json',
      'assets/stickers/static/../../private.png',
    ]) {
      expect(chat.sendSticker(path), isFalse, reason: path);
    }
    expect(socket.of('send_friend_message_v2'), isEmpty);
    expect(posts, isEmpty);
    expect(messages(), hasLength(1));
  });

  chatTest('with no answer the chat is read back, and a stored sticker is '
      'confirmed without a second send', (tester, chat, messages) async {
    chat.sendSticker(_wave);
    final localId = messages().first.localId;
    history = [_row('srv-2', localId: localId), ...history];

    await tester.pump(const Duration(seconds: 7));
    await settle(tester);
    expect(messages().first.id, 'srv-2');
    expect(messages().first.status, MessageStatus.sent);
    expect(posts, isEmpty);
    expect(socket.of('send_friend_message_v2'), hasLength(1));
  });

  chatTest('a sticker the server does not have shows as failed, and a retry '
      'sends it again as the same sticker', (tester, chat, messages) async {
    chat.sendSticker(_heart);
    await tester.pump(const Duration(seconds: 7));
    await settle(tester);
    expect(messages().first.status, MessageStatus.failed);
    expect(posts, isEmpty);

    final localId = messages().first.localId;
    chat.retryMessage(localId);
    chat.retryMessage(localId); // a double tap
    await settle(tester);
    final sent = socket.of('send_friend_message_v2');
    expect(sent, hasLength(2));
    expect(sent.last['stickerAssetPath'], _heart);
    expect(sent.last['stickerIsAnimated'], isTrue);
    expect(sent.last['localId'], localId);
  });

  chatTest('a retry finds a sticker that arrived late and does not repeat it', (
    tester,
    chat,
    messages,
  ) async {
    chat.sendSticker(_wave);
    await tester.pump(const Duration(seconds: 7));
    await settle(tester);
    final localId = messages().first.localId;
    expect(messages().first.status, MessageStatus.failed);

    history = [_row('late', localId: localId), ...history];
    chat.retryMessage(localId);
    await settle(tester);
    expect(messages().first.id, 'late');
    expect(messages().first.status, MessageStatus.sent);
    expect(socket.of('send_friend_message_v2'), hasLength(1));
  });

  chatTest('a retry that cannot read the chat sends nothing', (
    tester,
    chat,
    messages,
  ) async {
    historyDown = true;
    chat.sendSticker(_wave);
    await tester.pump(const Duration(seconds: 7));
    await settle(tester);
    // Nobody knows yet: it waits for the connection, and is not sent.
    expect(messages().first.status, MessageStatus.waiting);

    chat.retryMessage(messages().first.localId);
    await settle(tester);
    expect(messages().first.status, MessageStatus.waiting);
    expect(socket.of('send_friend_message_v2'), hasLength(1));
    expect(posts, isEmpty);
  });

  chatTest('a lost REST answer is settled from the chat, not from an older '
      'copy of the same sticker', (tester, chat, messages) async {
    socket.connected = false;
    onPost = (_) async => throw http.ClientException('lost');
    history = [...history, _row('ancient', minute: -60)];

    chat.sendSticker(_wave);
    await settle(tester);
    expect(messages().first.status, MessageStatus.failed);

    history = [_row('stored', minute: 40), ...history];
    chat.retryMessage(messages().first.localId);
    await settle(tester);
    expect(messages().first.id, 'stored');
    expect(messages().first.status, MessageStatus.sent);
    expect(posts, hasLength(1));
  });

  chatTest('a refused sticker shows as failed at once', (
    tester,
    chat,
    messages,
  ) async {
    socket.connected = false;
    onPost = (_) async =>
        _json({'code': 'STICKERS_NOT_ALLOWED', 'message': 'No.'}, 400);
    final before = reads;
    chat.sendSticker(_wave);
    await settle(tester);
    expect(messages().first.status, MessageStatus.failed);
    expect(reads, before);
    expect(posts, hasLength(1));
  });

  chatTest('the room echo of a REST send does not become a second bubble', (
    tester,
    chat,
    messages,
  ) async {
    final answer = Completer<http.Response>();
    onPost = (_) => answer.future;
    socket.connected = false;
    chat.sendSticker(_wave);
    await settle(tester);

    // The socket came back, and the room hears the message before the sender
    // gets the answer. The echo carries no localId.
    socket.receive('friend_message', {
      ..._row('srv-1'),
      'friendshipId': 'fs-1',
    });
    answer.complete(_json({'message': _row('srv-1')}, 201));
    await settle(tester);
    expect(messages().map((m) => m.id), ['srv-1', 'old']);
    expect(messages().first.status, MessageStatus.sent);
  });

  chatTest('a disappearing sticker is never sent by the route that would keep '
      'it for good', (tester, chat, messages) async {
    chat.setDisappearTimer(60);
    chat.sendSticker(_wave);
    expect(
      socket.of('send_friend_message_v2').single['disappearAfterSeconds'],
      60,
    );

    socket.connected = false;
    chat.sendSticker(_wave);
    await settle(tester);
    // It waits for the socket, which keeps the timer.
    expect(messages().first.status, MessageStatus.waiting);
    expect(posts, isEmpty);
  });

  chatTest('a fault after the confirmation does not mark a sent sticker '
      'failed; a fault before it does', (tester, chat, messages) async {
    chat.sendSticker(_wave);
    final first = messages().first.localId;
    socket.receive('message_ack', {'localId': first, 'id': 'srv-3'});
    socket.receive('message_error', {
      'localId': first,
      'reason': 'server_error',
    });
    expect(messages().first.status, MessageStatus.sent);

    chat.sendSticker(_wave);
    final second = messages().firstWhere((m) => m.id.isEmpty).localId;
    socket.receive('message_error', {
      'localId': second,
      'reason': 'STICKERS_NOT_ALLOWED',
    });
    expect(
      messages().firstWhere((m) => m.localId == second).status,
      MessageStatus.failed,
    );
  });

  chatTest('a sticker keeps the message it answers', (
    tester,
    chat,
    messages,
  ) async {
    chat.sendSticker(
      _wave,
      replyToId: 'old',
      replyToText: 'Hi',
      replyToSenderName: 'ama',
    );
    chat.sendSticker(_wave, replyToId: '', replyToText: 'Not sent yet');
    final sent = socket.of('send_friend_message_v2');
    expect(sent.first['replyToId'], 'old');
    expect(sent.first['replyToText'], 'Hi');
    expect(sent.first['replyToSenderName'], 'ama');
    expect(sent.last.containsKey('replyToId'), isFalse);
    expect(sent.last.containsKey('replyToText'), isFalse);
  });

  testWidgets('a sticker sent before the history arrives stays in the chat', (
    tester,
  ) async {
    final container = ProviderContainer(
      overrides: [authProvider.overrideWith((ref) => _FixedAuth())],
    );
    final sub = container.listen(premiumChatProvider(_friend), (_, __) {});
    container.read(premiumChatProvider(_friend).notifier).sendSticker(_wave);
    await settle(tester);
    expect(sub.read().messages.map((m) => m.kind), [
      MessageKind.sticker,
      MessageKind.text,
    ]);
    sub.close();
    container.dispose();
    await tester.pump(const Duration(seconds: 8));
  });

  test('a stored sticker reads back from either history shape', () {
    for (final typeKey in ['messageType', 'type']) {
      final row = _row('s1', sticker: _heart)..remove('messageType');
      final m = ChatMessage.fromJson({
        ...row,
        typeKey: 'STICKER',
      }, myUserId: '7');
      expect(m.kind, MessageKind.sticker);
      expect(m.stickerAssetPath, _heart);
      expect(m.isAnimatedSticker, isTrue);
      expect(m.quoteText, 'Sticker');
    }
  });
}
