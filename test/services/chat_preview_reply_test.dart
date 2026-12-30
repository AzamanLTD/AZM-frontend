import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/providers/chat_outbox_sender.dart';
import 'package:azaman/providers/premium_chat_provider.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/services/chat_files.dart';
import 'package:azaman/services/chat_outbox.dart';
import 'package:azaman/services/chat_preview_reply.dart';
import 'package:azaman/services/chat_sounds.dart';
import 'package:azaman/services/connectivity_service.dart';
import 'package:azaman/services/socket_service.dart';

import '../support/chat_server_fake.dart';

class _Session extends SignedInMember {
  @override
  bool get isAuthenticated => signedIn;
  bool signedIn = true;

  void end() {
    signedIn = false;
    notifyListeners();
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late _Session session;
  late ProviderContainer container;
  late FakeChatSocket socket;
  late Map<String, String> kept;
  late List<http.Request> requests;
  late Map<String, dynamic> history;
  late int status;
  Completer<void>? hold;

  setUpAll(() {
    http.runWithClient(
      () => apiClient,
      () => MockClient((request) async {
        requests.add(request);
        if (hold != null) await hold!.future;
        return http.Response(
          jsonEncode(history),
          status,
          headers: const {'content-type': 'application/json; charset=utf-8'},
        );
      }),
    );
  });
  void start() {
    hold = null;
    status = 200;
    history = {
      'messages': [row(1)],
      'disappearAfterSeconds': null,
    };
    requests = [];
    socket = prepareChat();
    useSecureStorage(kept = {});
    session = _Session();
    container = ProviderContainer(
      overrides: [
        authProvider.overrideWith((ref) => session),
        chatFilesProvider.overrideWithValue(
          ChatFiles(folder: () async => null),
        ),
        connectivityProvider.overrideWith((ref) => const Stream.empty()),
      ],
    );
    container.listen(chatOutboxSenderProvider, (_, __) {});
  }

  tearDown(() => SocketService.instance.rawSocketForTesting = null);

  Future<bool> reply({
    String thread = 'friend:f1',
    String owner = '7',
    String text = '  On my way  ',
  }) => sendPreviewReply(
    container,
    ownerId: owner,
    threadKey: thread,
    text: text,
  );

  List<(String, dynamic)> sent() =>
      socket.sent.where((event) => event.$1.startsWith('send_')).toList();

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 10));
    }
  }

  Future<bool> outcome(WidgetTester tester, Future<bool> attempt) async {
    bool? value;
    unawaited(
      attempt.then<void>((accepted) {
        value = accepted;
      }),
    );
    await tester.pump();
    if (value == null) await tester.pump(const Duration(seconds: 11));
    expect(value, isNotNull, reason: 'The preview must resolve its submission');
    return value!;
  }

  Future<void> close(WidgetTester tester) async {
    container.dispose();
    await tester.pump(const Duration(minutes: 3));
  }

  for (final group in [false, true]) {
    final key = group ? 'group:g1' : 'friend:f1';
    for (final signOut in [false, true]) {
      testWidgets(
        '$key preview sounds only on live confirmation, sign out $signOut',
        (tester) async {
          start();
          final heard = <ChatCue>[];
          ChatSounds.debugPlayer = (cue) async => heard.add(cue);
          addTearDown(ChatSounds.resetForTesting);
          final result = reply(thread: key);
          await settle(tester);
          expect(await outcome(tester, result), isTrue);
          expect(heard, isEmpty);
          final local = sent().single.$2['localId'];
          if (signOut) session.end();
          for (var i = 0; i < 2; i++) {
            socket.receive('message_ack', {'localId': local, 'id': 'saved'});
          }
          expect(heard, signOut ? isEmpty : equals([ChatCue.sent]));
          expect(socket.sent.where((e) => e.$1.contains('read')), isEmpty);
          await close(tester);
        },
      );
    }

    testWidgets('$key queues once without opening or marking read', (
      tester,
    ) async {
      start();
      final first = reply(thread: key);
      final duplicate = reply(thread: key);
      await settle(tester);
      expect(await outcome(tester, first), isTrue);
      expect(await outcome(tester, duplicate), isFalse);
      expect(requests.single.method, 'GET');
      expect(
        requests.single.url.path,
        endsWith(group ? '/g1/messages' : '/f1/messages'),
      );
      expect(socket.sent.where((e) => e.$1.contains('read')), isEmpty);
      final event = sent().single;
      expect(event.$1, group ? 'send_group_message' : 'send_friend_message_v2');
      final data = event.$2 as Map;
      expect(data[group ? 'groupId' : 'friendshipId'], group ? 'g1' : 'f1');
      expect(data['content'], 'On my way');
      expect(data['senderId'], '7');
      expect(data.containsKey('replyToId'), isFalse);
      final saved = jsonDecode(kept[ChatOutbox.storageKey]!) as Map;
      expect(saved['user'], '7');
      final entry = (saved['messages'] as List).single as Map;
      expect(entry['chat'], key);
      expect(entry['message']['localId'], data['localId']);
      await close(tester);
    });
  }

  testWidgets('an open conversation is reused and carries its timer', (
    tester,
  ) async {
    start();
    history['disappearAfterSeconds'] = 60;
    final open = container.listen(
      premiumChatProvider(
        const ChatContextParams(context: ChatContext.friend, contextId: 'f1'),
      ),
      (_, __) {},
    );
    await settle(tester);
    final result = reply();
    await settle(tester);
    expect(await outcome(tester, result), isTrue);
    expect(requests, hasLength(1));
    expect(sent().single.$2['disappearAfterSeconds'], 60);
    expect(open.read().messages.where((m) => m.isMe).single.text, 'On my way');
    open.close();
    await close(tester);
  });

  testWidgets(
    'a timed reply waits for the socket instead of falling back to HTTP',
    (tester) async {
      start();
      history['disappearAfterSeconds'] = 60;
      socket.connected = false;
      final result = reply();
      await settle(tester);
      expect(await outcome(tester, result), isTrue);
      expect(requests.single.method, 'GET');
      expect(sent(), isEmpty);
      final pending = container.read(chatOutboxProvider).items.single;
      expect(pending.message.disappearAfterSeconds, 60);
      expect(pending.tried, isFalse);
      await close(tester);
    },
  );

  testWidgets(
    'rejects a stale owner, signed-out session, unsupported chat and blank text',
    (tester) async {
      start();
      expect(await reply(owner: '8'), isFalse);
      expect(await reply(thread: 'work:f1'), isFalse);
      expect(await reply(thread: 'friend:../1'), isFalse);
      expect(await reply(text: '  '), isFalse);
      session.end();
      expect(await reply(), isFalse);
      expect(requests, isEmpty);
      expect(sent(), isEmpty);
      await close(tester);
    },
  );

  for (final denied in [false, true]) {
    testWidgets(
      denied ? 'refused chat cannot queue' : 'unknown timer cannot queue',
      (tester) async {
        start();
        if (denied) {
          status = 404;
          history = {'message': 'Not available'};
        } else {
          history.remove('disappearAfterSeconds');
        }
        final result = reply();
        await settle(tester);
        expect(await outcome(tester, result), isFalse);
        expect(sent(), isEmpty);
        expect(container.read(chatOutboxProvider).items, isEmpty);
        await close(tester);
      },
    );
  }

  testWidgets('signing out during a cold read never queues a reply', (
    tester,
  ) async {
    start();
    hold = Completer<void>();
    final result = reply();
    await settle(tester);
    expect(requests, hasLength(1));
    session.end();
    hold!.complete();
    await settle(tester);
    expect(await outcome(tester, result), isFalse);
    expect(sent(), isEmpty);
    expect(container.read(chatOutboxProvider).items, isEmpty);
    await close(tester);
  });

  testWidgets('late history after timeout never delivers a reply', (
    tester,
  ) async {
    start();
    hold = Completer<void>();
    final result = reply();
    await settle(tester);
    expect(requests, hasLength(1));
    expect(await outcome(tester, result), isFalse);
    hold!.complete();
    await settle(tester);
    expect(sent(), isEmpty);
    expect(container.read(chatOutboxProvider).items, isEmpty);
    await close(tester);
  });

  testWidgets('a session change while storage is writing cancels publication', (
    tester,
  ) async {
    start();
    final writing = Completer<void>();
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.it_nomads.com/flutter_secure_storage'),
      (call) async {
        final args = call.arguments as Map;
        if (args['key'] != ChatOutbox.storageKey) return null;
        if (call.method == 'write') {
          await writing.future;
          kept[ChatOutbox.storageKey] = args['value'] as String;
        }
        if (call.method == 'delete') kept.remove(ChatOutbox.storageKey);
        return null;
      },
    );
    final result = reply();
    await settle(tester);
    expect(requests, hasLength(1));
    expect(sent(), isEmpty);
    expect(container.read(chatOutboxProvider).items, isEmpty);
    session.end();
    writing.complete();
    await settle(tester);
    expect(await outcome(tester, result), isFalse);
    expect(sent(), isEmpty);
    expect(kept.containsKey(ChatOutbox.storageKey), isFalse);
    await close(tester);
  });

  testWidgets('locked storage cannot create a ghost send on retry', (
    tester,
  ) async {
    start();
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.it_nomads.com/flutter_secure_storage'),
      (call) async {
        if (call.method == 'write') throw PlatformException(code: 'locked');
        return null;
      },
    );
    final result = reply();
    await settle(tester);
    expect(await outcome(tester, result), isFalse);
    expect(sent(), isEmpty);
    expect(container.read(chatOutboxProvider).items, isEmpty);
    useSecureStorage(kept);
    final retry = reply();
    await settle(tester);
    expect(await outcome(tester, retry), isTrue);
    expect(sent(), hasLength(1));
    expect(container.read(chatOutboxProvider).items, hasLength(1));
    await close(tester);
  });
}
