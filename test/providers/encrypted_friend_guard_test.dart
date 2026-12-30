// A closed pilot must still protect a friendship locked on another phone.
// Exercise real notifier entry points with in-memory storage and transport.
import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart' show SecretKey;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:azaman/models/chat_message.dart';
import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/providers/premium_chat_provider.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/services/chat_files.dart';
import 'package:azaman/services/chat_media_service.dart';
import 'package:azaman/services/chat_outbox.dart';
import 'package:azaman/services/chat_preview_reply.dart';
import 'package:azaman/services/link_previews.dart';
import 'package:azaman/services/recent_chats.dart';
import 'package:azaman/services/socket_service.dart';

import '../support/chat_server_fake.dart';

class _Member extends SignedInMember {
  @override
  bool get isAuthenticated => true;
}

class _Files extends ChatFiles {
  _Files() : super(folder: () async => null);

  final copies = <String>[];
  final uploads = <String>[];

  @override
  Future<ChatMediaUploadResult> send(ChatMessage message) async {
    uploads.add(message.localId);
    throw const ChatFileGone();
  }

  @override
  Future<String?> keep(String localId, String from) async {
    copies.add(from);
    return null;
  }
}

class _Outbox extends ChatOutbox {
  _Outbox({required super.files});

  Completer<void>? pause;
  int saves = 0;

  @override
  Future<void> save(String userId, UnsentMessage unsent) async {
    saves++;
    final gate = pause;
    await super.save(userId, unsent);
    if (gate != null) await gate.future;
  }
}

Map<String, dynamic> _sealed(int n, {String thread = 'f1'}) => {
  ...row(n),
  'friendshipId': thread,
  'receiverId': me,
  'content': '',
  'metadata': {
    'e2ee': {'v': 1, 'ct': 'opaque'},
  },
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const params = ChatContextParams(
    context: ChatContext.friend,
    contextId: 'f1',
  );
  final provider = premiumChatProvider(params);
  late ProviderContainer container;
  late FakeChatSocket socket;
  late _Files files;
  late _Outbox outbox;
  Completer<void>? historyGate;
  String? refusal;
  late List<http.Request> requests;
  late Map<String, dynamic> history;
  late PremiumChatNotifier chat;

  setUpAll(() {
    http.runWithClient(
      () => apiClient,
      () => MockClient((request) async {
        requests.add(request);
        if (request.url.path.endsWith('/f1/messages')) {
          if (request.method == 'GET') {
            final gate = historyGate;
            if (gate != null) await gate.future;
          } else if (request.method == 'POST' && refusal != null) {
            return http.Response(
              jsonEncode({
                'success': false,
                'code': refusal,
                'message': 'Rejected',
              }),
              409,
              headers: const {
                'content-type': 'application/json; charset=utf-8',
              },
            );
          }
        }
        return http.Response(
          jsonEncode(history),
          200,
          headers: const {'content-type': 'application/json; charset=utf-8'},
        );
      }),
    );
  });

  void start() {
    socket = prepareChat();
    useSecureStorage({});
    LinkPreviews.instance.clearForTest();
    requests = [];
    files = _Files();
    outbox = _Outbox(files: files);
    historyGate = null;
    refusal = null;
    history = {
      'success': true,
      'messages': [row(1, from: me)],
      'disappearAfterSeconds': null,
      'friend': {'id': friend, 'username': 'ama'},
      'hasMore': false,
      'encryptionRequired': false,
    };
    container = ProviderContainer(
      overrides: [
        authProvider.overrideWith((ref) => _Member()),
        chatFilesProvider.overrideWithValue(files),
        chatOutboxProvider.overrideWith((ref) {
          ref.onDispose(outbox.dispose);
          return outbox;
        }),
      ],
    );
  }

  tearDown(() {
    SocketService.instance.rawSocketForTesting = null;
    LinkPreviews.instance.clearForTest();
  });

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 16; i++) {
      await tester.pump(const Duration(milliseconds: 10));
    }
  }

  Future<void> open(WidgetTester tester) async {
    container.listen(provider, (_, __) {});
    chat = container.read(provider.notifier);
    await settle(tester);
    expect(container.read(provider).isLoading, isFalse);
    expect(container.read(provider).errorMessage, isNull);
    expect(chat.canReviewEncryption, isFalse);
  }

  Future<void> close(WidgetTester tester) async {
    container.dispose();
    await tester.pump(const Duration(minutes: 3));
  }

  Future<void> restore(String id, {bool attachment = false}) async {
    await outbox.open('$me');
    await outbox.save(
      '$me',
      UnsentMessage(
        chat: 'friend:f1',
        since: timeOf(1),
        message: ChatMessage.optimistic(
          localId: id,
          senderId: '$me',
          text: 'Pending',
          kind: attachment ? MessageKind.document : MessageKind.text,
          localFile: attachment ? 'pending.pdf' : null,
        ),
      ),
    );
  }

  Future<bool> reply() => sendPreviewReply(
    container,
    ownerId: '$me',
    threadKey: 'friend:f1',
    text: 'From notification',
  );

  Iterable<(String, dynamic)> writes() => socket.sent.where(
    (event) =>
        event.$1.startsWith('send_') ||
        event.$1 == 'typing' ||
        event.$1 == 'edit_message',
  );

  void nothingSent() {
    expect(writes(), isEmpty);
    expect(container.read(chatOutboxProvider).items, isEmpty);
    expect(files.copies, isEmpty);
    expect(files.uploads, isEmpty);
    expect(
      requests.where(
        (r) =>
            r.method == 'POST' ||
            r.method == 'PATCH' ||
            r.url.path.contains('/link-preview') ||
            r.url.path.contains('/e2ee/'),
      ),
      isEmpty,
    );
  }

  testWidgets(
    'the first approval survives reopening while the peer is deciding',
    (tester) async {
      start();
      history['encryptionPending'] = true;
      await open(tester);
      expect(chat.encryptionRequired, isTrue);
      await chat.sendTextMessage('Do not publish');
      nothingSent();
      await close(tester);
    },
  );

  testWidgets('a locked page with no envelope prevents all ordinary writes', (
    tester,
  ) async {
    start();
    history['encryptionRequired'] = true;
    await open(tester);
    expect(chat.encryptionRequired, isTrue);
    final key = SecretKey(Uint8List(32));
    expect(() => chat.backupRecentPrivateText(key), throwsStateError);
    await expectLater(
      chat.restoreRecentPrivateText(key, Uint8List(32)),
      throwsStateError,
    );
    expect(await chat.sendPrivateText('Closed pilot'), isFalse);
    expect(await chat.retryPrivateText(), isFalse);
    await chat.sendTextMessage(
      'Read https://example.com/private',
      replyToId: 'm1',
      replyToText: 'Private quote',
    );
    chat.sendTyping(true);
    expect(chat.sendSticker('assets/stickers/packs/BoysClub-05.tgs'), isFalse);
    await chat.sendMediaMessage(
      mediaUrl: 'https://example.com/private.jpg',
      mediaType: 'image',
      messageType: 'IMAGE',
      caption: 'Private caption',
    );
    await chat.sendFile(
      const ChatFileToSend(path: 'private.pdf', kind: MessageKind.document),
    );
    expect(await chat.editMessage('m1', 'New words'), isFalse);
    expect(await chat.queuePreviewReply('$me', 'Preview'), isFalse);
    socket.connected = false;
    await chat.sendTextMessage('No HTTP fallback');
    await settle(tester);
    expect(container.read(provider).messages.single.id, 'm1');
    nothingSent();
    await close(tester);
  });

  testWidgets('a cold notification reply checks the conversation first', (
    tester,
  ) async {
    start();
    history['encryptionRequired'] = true;
    history['messages'] = [];
    bool? sent;
    unawaited(
      reply().then((value) {
        sent = value;
      }),
    );
    await settle(tester);
    if (sent == null) await tester.pump(const Duration(seconds: 11));
    expect(sent, isFalse);
    expect(
      requests.where(
        (r) => r.method == 'GET' && r.url.path.endsWith('/f1/messages'),
      ),
      hasLength(1),
    );
    expect(requests.any((r) => r.url.path.endsWith('/f1/messages')), isTrue);
    nothingSent();
    await close(tester);
  });

  testWidgets('a live envelope locks only its thread across a stale refresh', (
    tester,
  ) async {
    start();
    await open(tester);
    expect(chat.encryptionRequired, isFalse);
    socket.receive('friend_message', _sealed(2, thread: 'other'));
    expect(chat.encryptionRequired, isFalse);
    socket.receive('friend_message', _sealed(3));
    await settle(tester);
    expect(chat.encryptionRequired, isTrue);
    expect(container.read(provider).messages.first.isEncrypted, isTrue);
    await chat.loadMessages();
    socket.receive('disconnect');
    socket.receive('connect');
    await settle(tester);
    expect(chat.encryptionRequired, isTrue);
    await chat.sendTextMessage('Still private');
    expect(await chat.queuePreviewReply('$me', 'Still private'), isFalse);
    nothingSent();
    await close(tester);
  });

  testWidgets('an older history response cannot hide an envelope', (
    tester,
  ) async {
    start();
    history.remove('encryptionRequired');
    history['messages'] = [_sealed(2)];
    await open(tester);
    expect(chat.encryptionRequired, isTrue);
    await chat.sendTextMessage('No fallback');
    nothingSent();
    await close(tester);
  });

  testWidgets('a normal chat can still send and receive ordinary messages', (
    tester,
  ) async {
    start();
    await open(tester);
    socket.receive('friend_message', row(2));
    await settle(tester);
    expect(chat.encryptionRequired, isFalse);
    await chat.sendTextMessage('Hello');
    await settle(tester);
    expect(writes().single.$1, 'send_friend_message_v2');
    expect((writes().single.$2 as Map)['content'], 'Hello');
    await close(tester);
  });

  testWidgets('an edit waits for the current connection to confirm the mode', (
    tester,
  ) async {
    start();
    await open(tester);
    historyGate = Completer<void>();
    socket.connected = false;
    socket.receive('disconnect');
    socket.connected = true;
    socket.receive('connect');
    await settle(tester);
    expect(await chat.editMessage('m1', 'While checking'), isFalse);
    nothingSent();
    historyGate!.complete();
    await settle(tester);
    final editing = chat.editMessage('m1', 'After checking');
    expect(writes().single.$1, 'edit_message');
    socket.acks['edit_message']!({'ok': true});
    expect(await editing, isTrue);
    expect(container.read(provider).messages.single.text, 'After checking');
    await close(tester);
  });

  for (final eventOnly in [true, false]) {
    testWidgets(
      'a private edit refusal pauses ordinary delivery, event only $eventOnly',
      (tester) async {
        start();
        await open(tester);
        final editing = chat.editMessage('m1', 'Before the switch');
        expect(writes().single.$1, 'edit_message');
        socket.receive('edit_error', {
          'messageId': 'unrelated',
          'reason': 'E2EE_REQUIRED',
        });
        expect(chat.encryptionRequired, isFalse);
        if (eventOnly) {
          socket.receive('edit_error', {
            'messageId': 'm1',
            'reason': 'E2EE_REQUIRED',
          });
        } else {
          socket.acks['edit_message']!({
            'ok': false,
            'reason': 'E2EE_REQUIRED',
          });
        }
        expect(await editing, isFalse);
        expect(chat.encryptionRequired, isTrue);
        await chat.loadMessages();
        expect(await chat.editMessage('m1', 'Second edit'), isFalse);
        await chat.sendTextMessage('No plain retry');
        chat.sendTyping(true);
        expect(writes(), hasLength(1));
        expect(outbox.items, isEmpty);
        await close(tester);
      },
    );
  }

  testWidgets('an edit error without a reason never counts as success', (
    tester,
  ) async {
    start();
    await open(tester);
    final editing = chat.editMessage('m1', 'Not accepted');
    socket.receive('edit_error', {'messageId': 'm1'});
    expect(await editing, isFalse);
    expect(chat.encryptionRequired, isFalse);
    await close(tester);
  });

  testWidgets('the prior account cannot edit, type or request a preview', (
    tester,
  ) async {
    start();
    await open(tester);
    await outbox.open('99');
    expect(await chat.editMessage('m1', 'Stale edit'), isFalse);
    chat.sendTyping(true);
    await chat.sendTextMessage('See https://example.com/stale');
    await settle(tester);
    nothingSent();
    await close(tester);
  });

  testWidgets('restored text and files wait for the first mode check', (
    tester,
  ) async {
    start();
    await restore('document', attachment: true);
    await restore('text');
    historyGate = Completer<void>();
    history['encryptionRequired'] = true;
    container.listen(provider, (_, __) {});
    chat = container.read(provider.notifier);
    await settle(tester);
    expect(container.read(provider).isLoading, isTrue);
    expect(outbox.items, hasLength(2));
    expect(files.uploads, isEmpty);
    expect(writes(), isEmpty);
    historyGate!.complete();
    await settle(tester);
    expect(chat.encryptionRequired, isTrue);
    expect(outbox.items.where((item) => !item.failed), isEmpty);
    chat.retryMessage('text');
    chat.retryMessage('document');
    await chat.resumeSending();
    await tester.pump(const Duration(minutes: 2));
    expect(files.uploads, isEmpty);
    expect(writes(), isEmpty);
    expect(requests.where((r) => r.method == 'POST'), isEmpty);
    await close(tester);
  });

  testWidgets('an unlocked history releases an ordinary pending send once', (
    tester,
  ) async {
    start();
    await restore('ordinary');
    historyGate = Completer<void>();
    container.listen(provider, (_, __) {});
    await settle(tester);
    expect(writes(), isEmpty);
    historyGate!.complete();
    await settle(tester);
    expect(writes().single.$1, 'send_friend_message_v2');
    expect((writes().single.$2 as Map)['localId'], 'ordinary');
    await close(tester);
  });

  testWidgets('retained encrypted rows lock before the next page arrives', (
    tester,
  ) async {
    start();
    container
        .read(recentChatsProvider)
        .keep(
          params,
          KeptChat(
            messages: [ChatMessage.fromJson(_sealed(3), myUserId: '$me')],
            hasMore: false,
          ),
        );
    historyGate = Completer<void>();
    container.listen(provider, (_, __) {});
    chat = container.read(provider.notifier);
    await settle(tester);
    expect(chat.encryptionRequired, isTrue);
    await chat.sendTextMessage('https://example.com/secret');
    historyGate!.complete();
    await settle(tester);
    expect(chat.encryptionRequired, isTrue);
    nothingSent();
    await close(tester);
  });

  testWidgets('a live lock during outbox storage stops a delayed HTTP send', (
    tester,
  ) async {
    start();
    await open(tester);
    socket.connected = false;
    outbox.pause = Completer<void>();
    await chat.sendTextMessage('Already queued');
    await settle(tester);
    expect(outbox.saves, greaterThan(0));
    socket.receive('friend_message', _sealed(2));
    expect(chat.encryptionRequired, isTrue);
    outbox.pause!.complete();
    await settle(tester);
    expect(requests.where((r) => r.method == 'POST'), isEmpty);
    expect(writes(), isEmpty);
    await close(tester);
  });

  testWidgets('a late save cannot post under a replacement account', (
    tester,
  ) async {
    start();
    await open(tester);
    socket.connected = false;
    outbox.pause = Completer<void>();
    await chat.sendTextMessage('Original account');
    await settle(tester);
    expect(outbox.saves, greaterThan(0));
    await outbox.open('99');
    outbox.pause!.complete();
    await settle(tester);
    expect(outbox.items, isEmpty);
    expect(requests.where((r) => r.method == 'POST'), isEmpty);
    expect(writes(), isEmpty);
    await close(tester);
  });

  testWidgets('reconnect checks for a new lock before resuming delivery', (
    tester,
  ) async {
    start();
    await open(tester);
    historyGate = Completer<void>();
    history['encryptionRequired'] = true;
    socket.connected = false;
    socket.receive('disconnect');
    await chat.sendTextMessage('https://example.com/queued');
    socket.connected = true;
    socket.receive('connect');
    await settle(tester);
    expect(writes(), isEmpty);
    expect(
      requests.where((r) => r.url.path.contains('/link-preview')),
      isEmpty,
    );
    historyGate!.complete();
    await settle(tester);
    expect(chat.encryptionRequired, isTrue);
    expect(writes(), isEmpty);
    expect(requests.where((r) => r.method == 'POST'), isEmpty);
    await close(tester);
  });

  testWidgets('a socket refusal locks only the matching outgoing request', (
    tester,
  ) async {
    start();
    await open(tester);
    await chat.sendTextMessage('Check mode');
    final id = (writes().single.$2 as Map)['localId'];
    expect(id, isNotEmpty);
    socket.receive('message_error', {
      'reason': 'E2EE_REQUIRED',
      'localId': 'unrelated',
    });
    expect(chat.encryptionRequired, isFalse);
    socket.receive('message_error', {'reason': 'E2EE_REQUIRED', 'localId': id});
    await settle(tester);
    expect(chat.encryptionRequired, isTrue);
    await chat.sendTextMessage('No second attempt');
    expect(writes(), hasLength(1));
    await close(tester);
  });

  testWidgets('only an encryption conflict locks a chat after HTTP refusal', (
    tester,
  ) async {
    start();
    await open(tester);
    socket.connected = false;
    refusal = 'OTHER_CONFLICT';
    await chat.sendTextMessage('First conflict');
    await settle(tester);
    expect(chat.encryptionRequired, isFalse);
    refusal = 'E2EE_REQUIRED';
    await chat.sendTextMessage('Private now');
    await settle(tester);
    expect(chat.encryptionRequired, isTrue);
    await chat.sendTextMessage('No third attempt');
    await settle(tester);
    expect(requests.where((r) => r.method == 'POST'), hasLength(2));
    await close(tester);
  });
}
