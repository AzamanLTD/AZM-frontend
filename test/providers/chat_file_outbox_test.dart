// A photo, video, voice note or document is in the chat at once and is kept
// on the phone until the server has it: a bad connection never loses one.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

import 'package:azaman/models/chat_message.dart';
import 'package:azaman/providers/auth_provider.dart';
import 'package:azaman/providers/chat_outbox_sender.dart';
import 'package:azaman/providers/premium_chat_provider.dart';
import 'package:azaman/services/api_client.dart';
import 'package:azaman/services/chat_files.dart';
import 'package:azaman/services/chat_media_service.dart';
import 'package:azaman/services/chat_outbox.dart';
import 'package:azaman/services/connectivity_service.dart';
import 'package:azaman/services/socket_service.dart';

import '../support/chat_server_fake.dart';

/// Stands in for the upload routes.
class _Uploads {
  final asked = <String>[];
  final stopped = <String>[];

  /// What the next uploads end with. Nothing left: they arrive.
  final faults = <Object>[];

  /// Set to hold an upload until it completes.
  Completer<void>? gate;

  Future<ChatMediaUploadResult> send(
    ChatMessage message,
    File file, {
    required void Function(double) onProgress,
    required Future<void> stop,
  }) async {
    asked.add('${message.kind.name} ${file.readAsStringSync()}');
    onProgress(0.5);
    final gate = this.gate;
    if (gate != null) {
      await Future.any([
        gate.future,
        stop.then((_) {
          stopped.add(message.localId);
          throw http.RequestAbortedException();
        }),
      ]);
    }
    if (faults.isNotEmpty) throw faults.removeAt(0);
    return ChatMediaUploadResult(
      url: 'https://media.example.com/${asked.length}',
      size: 99,
    );
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late FakeChatServer server;
  late FakeChatSocket socket;
  late Map<String, String> kept;
  late _Uploads uploads;
  late Directory temp;
  late Directory folder;
  Completer<Directory?>? delayedFolder;
  late ProviderContainer container;
  ProviderSubscription<PremiumChatState>? open;

  const params = ChatContextParams(
    context: ChatContext.friend,
    contextId: 'f1',
  );

  setUpAll(() => FakeChatServer.install(() => server));
  setUp(() {
    server = FakeChatServer()..add(1, 3);
    socket = prepareChat();
    useSecureStorage(kept = {});
    delayedFolder = null;
    uploads = _Uploads();
    temp = Directory.systemTemp.createTempSync('azaman_chat_files');
    folder = Directory('${temp.path}/chat_outbox');
  });
  tearDown(() {
    SocketService.instance.rawSocketForTesting = null;
    temp.deleteSync(recursive: true);
  });

  Future<void> settle(WidgetTester tester) async {
    // Each staged copy, rename and upload check crosses the real I/O queue.
    // Drain those callbacks without advancing the fake retry clock further.
    for (var i = 0; i < 20; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 4)),
      );
      await tester.pump(const Duration(milliseconds: 4));
    }
  }

  PremiumChatNotifier chat() =>
      container.read(premiumChatProvider(params).notifier);
  List<ChatMessage> mine() => [
    for (final m in container.read(premiumChatProvider(params)).messages)
      if (m.isMe) m,
  ].reversed.toList();
  List<Map> emitted() => [
    for (final (event, data) in socket.sent)
      if (event.startsWith('send_')) data as Map,
  ];
  List<String> files() => folder.existsSync()
      ? [for (final f in folder.listSync()) ChatFiles.nameOf(f.path)]
      : [];

  Future<void> openApp(WidgetTester tester) async {
    container = ProviderContainer(
      overrides: [
        authProvider.overrideWith((ref) => SignedInMember()),
        connectivityProvider.overrideWith((ref) => const Stream.empty()),
        chatFilesProvider.overrideWithValue(
          ChatFiles(
            folder: () async {
              final gate = delayedFolder;
              if (gate != null) return gate.future;
              return folder;
            },
            send: uploads.send,
          ),
        ),
      ],
    );
    open = container.listen(premiumChatProvider(params), (_, __) {});
    await settle(tester);
  }

  Future<void> closeApp(WidgetTester tester) async {
    open?.close();
    container.dispose();
    await settle(tester);
    await tester.pump(const Duration(minutes: 3));
  }

  void fileTest(String name, Future<void> Function(WidgetTester) body) {
    testWidgets(name, (tester) async {
      await openApp(tester);
      await body(tester);
      await closeApp(tester);
    });
  }

  /// A file in a place the phone may empty.
  Future<void> send(
    WidgetTester tester,
    String words, {
    MessageKind kind = MessageKind.image,
  }) async {
    final from = File('${temp.path}/$words.jpg')..writeAsStringSync(words);
    unawaited(
      chat().sendFile(
        ChatFileToSend(
          path: from.path,
          kind: kind,
          mimeType: 'image/jpeg',
          // The recorder supplies a duration but no byte count.
          size: kind == MessageKind.audio ? null : from.lengthSync(),
          width: 800,
          height: 600,
        ),
      ),
    );
    await settle(tester);
    from.deleteSync();
  }

  fileTest('it is shown at once, goes up, and is then sent as a message', (
    tester,
  ) async {
    uploads.gate = Completer();
    await send(tester, 'cat');
    final shown = mine().single;
    expect(shown.status, MessageStatus.sending);
    expect(shown.needsUpload, isTrue);
    expect(File(shown.localFile!).existsSync(), isTrue);
    expect(shown.mediaDimensions, (width: 800, height: 600));
    expect(emitted(), isEmpty);
    final files_ = container.read(chatFilesProvider);
    expect(files_.progressOf(shown.localId).value, 0.5);

    uploads.gate!.complete();
    await settle(tester);
    final out = emitted().single;
    expect(out['messageType'], 'IMAGE');
    expect(out['mediaType'], 'image');
    expect(out['mediaUrl'], 'https://media.example.com/1');
    expect(out['mediaSize'], 99);
    expect(out['mediaWidth'], 800);
    expect(out['localId'], shown.localId);

    socket.receive('message_ack', {
      'localId': shown.localId,
      'id': 'm9',
      'createdAt': DateTime.now().toUtc().toIso8601String(),
    });
    await settle(tester);
    // The picture does not blink: its own copy stays while the chat is open.
    expect(mine().single.status, MessageStatus.sent);
    expect(File(mine().single.localFile!).existsSync(), isTrue);
    expect(kept[ChatOutbox.storageKey], isNull);
  });

  fileTest('the copy is deleted once the chat is left', (tester) async {
    await send(tester, 'cat');
    socket.receive('message_ack', {
      'localId': mine().single.localId,
      'id': 'm9',
      'createdAt': DateTime.now().toUtc().toIso8601String(),
    });
    await settle(tester);
    expect(files(), hasLength(1));
    open!.close();
    await settle(tester);
    expect(files(), isEmpty);
    open = container.listen(premiumChatProvider(params), (_, __) {});
    expect(mine().where((m) => m.localFile != null), isEmpty);
  });

  fileTest('a broken connection keeps it, and words go on ahead', (
    tester,
  ) async {
    uploads.faults.addAll([http.ClientException('gone'), 'gone again']);
    await send(tester, 'cat');
    expect(mine().single.status, MessageStatus.waiting);
    await chat().sendTextMessage('look at this');
    await settle(tester);
    expect(emitted().single['content'], 'look at this');
    // It is tried again by itself.
    await tester.pump(const Duration(seconds: 6));
    await settle(tester);
    expect(uploads.asked, hasLength(2));
    await tester.pump(const Duration(seconds: 12));
    await settle(tester);
    expect(uploads.asked, hasLength(3));
    expect(emitted(), hasLength(2));
    expect(emitted().last['mediaUrl'], 'https://media.example.com/3');
  });

  fileTest('news of the connection sends it at once', (tester) async {
    uploads.faults.add(http.ClientException('gone'));
    await send(tester, 'cat');
    await chat().resumeSending();
    await settle(tester);
    expect(emitted(), hasLength(1));
  });

  fileTest('closing the app loses nothing', (tester) async {
    uploads.faults.add(http.ClientException('gone'));
    await send(tester, 'cat', kind: MessageKind.audio);
    final id = mine().single.localId;
    await closeApp(tester);
    expect(files(), ['$id.jpg']);
    File('${folder.path}/left-behind.jpg').writeAsStringSync('x');
    File('${folder.path}/$id.jpg.incomplete').writeAsStringSync('partial');

    await openApp(tester);
    expect(uploads.asked, ['audio cat', 'audio cat']);
    expect(emitted().single['localId'], id);
    expect(emitted().single['messageType'], 'AUDIO');
    // What no message belongs to is tidied away.
    expect(files(), ['$id.jpg']);
  });

  for (final kind in [MessageKind.audio, MessageKind.document]) {
    fileTest(
      'a truncated ${kind.name} is blocked after restart and can be recovered',
      (tester) async {
        uploads.faults.add(http.ClientException('offline'));
        await send(tester, 'recording', kind: kind);
        final id = mine().single.localId;
        final copy = File(mine().single.localFile!);
        await closeApp(tester);
        final data = jsonDecode(kept[ChatOutbox.storageKey]!) as Map;
        expect((data['messages'] as List).single['message']['mediaSize'], 9);
        copy.writeAsStringSync('record');
        await openApp(tester);
        expect(mine().single.status, MessageStatus.failed);
        expect(uploads.asked, ['${kind.name} recording']);
        expect(emitted(), isEmpty);
        await tester.pump(const Duration(minutes: 2));
        await settle(tester);
        expect(uploads.asked, hasLength(1));
        copy.writeAsStringSync('recording');
        chat().retryMessage(id);
        await settle(tester);
        expect(uploads.asked, List.filled(2, '${kind.name} recording'));
        expect(emitted().single['localId'], id);
      },
    );
  }

  fileTest('a damaged pending file never blocks a later intact attachment', (
    tester,
  ) async {
    uploads.faults.add(http.ClientException('offline'));
    await send(tester, 'cat');
    final first = mine().single;
    File(first.localFile!).writeAsBytesSync([]);
    await chat().resumeSending();
    await settle(tester);
    expect(mine().single.status, MessageStatus.failed);
    await send(tester, 'dog');
    expect(uploads.asked, ['image cat', 'image dog']);
    expect(emitted().single['localId'], isNot(first.localId));
    expect(files().where((file) => file.endsWith('.incomplete')), isEmpty);
  });

  fileTest('a mismatched attachment cannot be sent on restart or retry', (
    tester,
  ) async {
    uploads.faults.add(http.ClientException('gone'));
    await send(tester, 'cat');
    final id = mine().single.localId;
    await closeApp(tester);
    File('${folder.path}/other.jpg').writeAsStringSync('other');
    final record = jsonDecode(kept[ChatOutbox.storageKey]!) as Map;
    (record['messages'] as List).single['message']['file'] = 'other.jpg';
    kept[ChatOutbox.storageKey] = jsonEncode(record);
    await openApp(tester);
    expect(mine().single.status, MessageStatus.failed);
    expect(chat().failureReason(id), 'The file is not on this phone any more.');
    chat().retryMessage(id);
    await settle(tester);
    expect(mine().single.status, MessageStatus.failed);
    expect(emitted(), isEmpty);
    expect(uploads.asked, ['image cat']);
  });

  fileTest('it goes on when the chat is closed', (tester) async {
    final sender = container.listen(chatOutboxSenderProvider, (_, __) {});
    uploads.gate = Completer();
    await send(tester, 'cat');
    open!.close();
    await settle(tester);
    uploads.gate!.complete();
    await settle(tester);
    expect(emitted().single['mediaUrl'], 'https://media.example.com/1');
    open = container.listen(premiumChatProvider(params), (_, __) {});
    sender.close();
  });

  fileTest('several go up one at a time, in the order chosen', (tester) async {
    final first = uploads.gate = Completer();
    await send(tester, 'one');
    await send(tester, 'two');
    expect(uploads.asked, ['image one']);
    uploads.gate = null;
    first.complete();
    await settle(tester);
    expect(uploads.asked, ['image one', 'image two']);
    expect(
      [for (final m in emitted()) m['mediaUrl']],
      ['https://media.example.com/1', 'https://media.example.com/2'],
    );
  });

  fileTest('a refused file says why and waits for the member', (tester) async {
    uploads.faults.add(
      ApiException(message: 'Payload too large', statusCode: 413),
    );
    await send(tester, 'cat');
    final id = mine().single.localId;
    expect(mine().single.status, MessageStatus.failed);
    expect(chat().failureReason(id), 'The file is too big.');
    await tester.pump(const Duration(minutes: 2));
    await settle(tester);
    expect(uploads.asked, hasLength(1));
    chat().retryMessage(id);
    await settle(tester);
    expect(emitted(), hasLength(1));
  });

  fileTest('a file that is gone cannot be sent, and is said to be', (
    tester,
  ) async {
    uploads.faults.add(http.ClientException('gone'));
    await send(tester, 'cat');
    File(mine().single.localFile!).deleteSync();
    await chat().resumeSending();
    await settle(tester);
    expect(mine().single.status, MessageStatus.failed);
    expect(
      chat().failureReason(mine().single.localId),
      'The file is not on this phone any more.',
    );
  });

  fileTest('Cancel stops the upload and forgets it', (tester) async {
    uploads.gate = Completer();
    await send(tester, 'cat');
    final id = mine().single.localId;
    chat().discardMessage(id);
    await settle(tester);
    expect(uploads.stopped, [id]);
    expect(mine(), isEmpty);
    expect(files(), isEmpty);
    expect(kept[ChatOutbox.storageKey], isNull);
    // The next one is not held up by it.
    uploads.gate = null;
    await send(tester, 'dog');
    expect(emitted(), hasLength(1));
  });

  fileTest(
    'a picker finishing across sign out never resends the original file',
    (tester) async {
      final from = File('${temp.path}/private.jpg')..writeAsStringSync('old');
      final gate = delayedFolder = Completer<Directory?>();
      unawaited(
        chat().sendFile(
          ChatFileToSend(path: from.path, kind: MessageKind.image),
        ),
      );
      await tester.pump();
      final outbox = container.read(chatOutboxProvider);
      delayedFolder = null;
      unawaited(outbox.clear());
      unawaited(outbox.open('$me'));
      gate.complete(folder);
      await settle(tester);
      expect(uploads.asked, isEmpty);
      expect(emitted(), isEmpty);
      expect(files(), isEmpty);
      expect(outbox.items, isEmpty);
      expect(from.existsSync(), isTrue);
    },
  );

  fileTest(
    'switching members aborts an active upload and its queued successor',
    (tester) async {
      final gate = uploads.gate = Completer<void>();
      await send(tester, 'first');
      await send(tester, 'second');
      final first = mine().first.localId;
      final outbox = container.read(chatOutboxProvider);
      unawaited(outbox.open('other-member'));
      await settle(tester);
      gate.complete();
      await tester.pump(const Duration(minutes: 1));
      await settle(tester);
      expect(uploads.stopped, [first]);
      expect(uploads.asked, ['image first']);
      expect(files(), isEmpty);
      expect(outbox.items, isEmpty);
      expect(emitted(), isEmpty);
    },
  );

  fileTest('discard during a file existence check never starts sending it', (
    tester,
  ) async {
    uploads.faults.add(http.ClientException('offline'));
    await send(tester, 'kept');
    final message = mine().single;
    final fs = container.read(chatFilesProvider);
    Object? error;
    unawaited(
      fs
          .send(message)
          .then<void>(
            (_) {},
            onError: (Object e) {
              error = e;
            },
          ),
    );
    fs.stop(message.localId);
    await settle(tester);
    expect(error, isA<ChatFileGone>());
    expect(uploads.asked, ['image kept']);
    expect(fs.progressOf(message.localId).value, isNull);
  });

  fileTest('signing out leaves no file on the phone', (tester) async {
    uploads.faults.add(http.ClientException('gone'));
    await send(tester, 'cat');
    expect(files(), hasLength(1));
    unawaited(container.read(chatOutboxProvider).clear());
    await settle(tester);
    expect(folder.existsSync(), isFalse);
    expect(jsonEncode(kept), isNot(contains('.jpg')));
  });
}
