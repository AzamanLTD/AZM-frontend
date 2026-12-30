import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:azaman/services/chat_document_download.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const phone = MethodChannel('azaman/phone');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  const url = 'https://res.cloudinary.com/test/raw/upload/file';
  final pixels = Uint8List(126 * 162 * 4);
  late Directory root;
  late ChatDocumentDownloads session;
  late ChatDocumentTransfer transfer;
  late List<int> body;
  late int requests;
  late List<MethodCall> calls;
  late Future<Uint8List?> Function() render;

  setUp(() async {
    root = await Directory.systemTemp.createTemp('doc-preview-');
    body = ascii.encode('%PDF-1.4\n%%EOF');
    requests = 0;
    calls = [];
    session = ChatDocumentDownloads(
      userId: 'member',
      temporaryDirectory: () async => root,
      client: () => MockClient((_) async {
        requests++;
        return http.Response.bytes(body, 200);
      }),
    );
    transfer = session.forDocument(
      url: url,
      filename: 'Menu.PDF',
      messageId: 'm1',
    );
    render = () async => pixels;
    messenger.setMockMethodCallHandler(phone, (call) async {
      calls.add(call);
      return render();
    });
  });

  tearDown(() async {
    messenger.setMockMethodCallHandler(phone, null);
    await session.close();
    await root.delete(recursive: true);
  });

  Future<Uint8List?> preview({
    ChatDocumentDownloads? owner,
    ChatDocumentTransfer? item,
    String id = 'm1',
    bool Function()? allowed,
  }) => ChatDocumentPreview.firstPage(
    session: owner ?? session,
    transfer: item ?? transfer,
    state: (item ?? transfer).value,
    messageId: id,
    allowed: allowed ?? () => true,
  );

  test(
    'only an explicit completed download reaches the local renderer',
    () async {
      expect(await preview(), isNull);
      expect(requests, 0);
      expect(calls, isEmpty);
      final path = await transfer.download();
      expect(path, isNotNull);
      expect((await preview())?.length, pixels.length);
      expect(requests, 1);
      final call = calls.single;
      expect(call.method, 'chatPdfPreview');
      expect(call.arguments, {
        'session': startsWith('azaman-documents-'),
        'folder': startsWith('file-'),
        'length': body.length,
      });
      final files = await root
          .list(recursive: true)
          .where((e) => e is File)
          .toList();
      expect(files, hasLength(1));
      expect(await (files.single as File).readAsBytes(), body);
    },
  );

  test(
    'ownership requires this session, exact message and current access',
    () async {
      await transfer.download();
      final replacement = ChatDocumentDownloads(userId: 'member');
      addTearDown(replacement.close);
      expect(await preview(owner: replacement), isNull);
      expect(await preview(id: 'm2'), isNull);
      expect(await preview(allowed: () => false), isNull);
      final original = transfer.value;
      transfer.value = ChatDownloadState(
        ChatDownloadPhase.ready,
        path: original.path,
        received: original.received,
        total: original.total,
      );
      expect(await preview(), isNull);
      expect(calls, isEmpty);
    },
  );

  test(
    'rejects other file types, misleading extensions and reclaimed bytes',
    () async {
      final other = session.forDocument(
        url: url,
        filename: 'Menu.txt',
        messageId: 'm1',
      );
      await other.download();
      expect(await preview(item: other), isNull);
      final path = (await transfer.download())!;
      await File(path).writeAsBytes(Uint8List(body.length));
      expect(await preview(), isNull);
      await File(path).writeAsBytes(body.sublist(0, 8));
      expect(await preview(), isNull);
      await File(path).delete();
      expect(await preview(), isNull);
      expect(calls, isEmpty);
      expect(requests, 2);
    },
  );

  test(
    'a valid download larger than the preview budget keeps its ordinary badge',
    () async {
      body = Uint8List(ChatDocumentPreview.maxBytes + 1)..setAll(0, body);
      expect(await transfer.download(), isNotNull);
      expect(await preview(), isNull);
      expect(transfer.value.phase, ChatDownloadPhase.ready);
      expect(calls, isEmpty);
      expect(requests, 1);
    },
  );

  test('unsupported, malformed and revoked results are discarded', () async {
    await transfer.download();
    render = () async => null;
    expect(await preview(), isNull);
    render = () async => Uint8List(4);
    expect(await preview(), isNull);
    render = () async => throw PlatformException(code: 'unavailable');
    expect(await preview(), isNull);
    var allowed = true;
    render = () async {
      allowed = false;
      return pixels;
    };
    expect(await preview(allowed: () => allowed), isNull);
    expect(calls, hasLength(4));
    expect(transfer.value.phase, ChatDownloadPhase.ready);
  });

  test(
    'only one render runs, the queue is bounded and sign-out revokes every row',
    () async {
      await transfer.download();
      final started = Completer<void>();
      final result = Completer<Uint8List?>();
      render = () {
        if (!started.isCompleted) started.complete();
        return result.future;
      };
      final active = preview();
      await started.future;
      final waiting = List.generate(5, (_) => preview());
      try {
        expect(await preview().timeout(const Duration(seconds: 2)), isNull);
        expect(calls, hasLength(1));
        await session.close();
        expect(transfer.value.path, isNull);
      } finally {
        result.complete(pixels);
      }
      expect(await active, isNull);
      expect(await Future.wait(waiting), everyElement(isNull));
      expect(calls, hasLength(1));
      expect(requests, 1);
    },
  );
}
