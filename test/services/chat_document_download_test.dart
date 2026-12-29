import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

import 'package:azaman/config.dart';
import 'package:azaman/services/chat_document_download.dart';

class _DownloadClient extends http.BaseClient {
  _DownloadClient(this.sendResponse);

  final Future<http.StreamedResponse> Function() sendResponse;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) {
    expect(request.followRedirects, isFalse);
    expect(request.headers.containsKey('authorization'), isFalse);
    return sendResponse();
  }
}

void main() {
  const url = 'https://res.cloudinary.com/test/raw/upload/example';
  late Directory root;
  late ChatDocumentDownloads downloads;
  late int requests;
  late Future<http.StreamedResponse> Function() respond;

  ChatDocumentDownloads session(String? user) => ChatDocumentDownloads(
    userId: user,
    temporaryDirectory: () async => root,
    maxBytes: 8,
    client: () => _DownloadClient(() {
      requests++;
      return respond();
    }),
  );

  ChatDocumentTransfer document({
    String address = url,
    String name = 'File.pdf',
  }) => downloads.forDocument(url: address, filename: name, messageId: 'm1');

  Future<http.StreamedResponse> small() async =>
      http.StreamedResponse(Stream.value([1, 2, 3]), 200, contentLength: 3);

  setUp(() async {
    root = await Directory.systemTemp.createTemp('chat-document-test-');
    requests = 0;
    respond = small;
    downloads = session('7');
  });

  tearDown(() async {
    await downloads.close();
    await root.delete(recursive: true);
  });

  test(
    'restart removes abandoned documents and partials but leaves unrelated files alone',
    () async {
      final path = (await document().download())!;
      final parent = File(path).parent;
      final partial = await File(
        '${parent.path}/document.part',
      ).writeAsString('pending');
      final other = await File(
        '${parent.path}/other.pdf',
      ).writeAsString('keep');
      final outside = await File(
        '${root.path}/document.pdf',
      ).writeAsString('keep');
      await ChatDocumentDownloads.removeAbandoned(() async => root);
      expect(await File(path).exists(), isFalse);
      expect(await partial.exists(), isFalse);
      expect(await other.exists(), isTrue);
      expect(await outside.exists(), isTrue);
      await ChatDocumentDownloads.removeAbandoned(() async => root);
      expect(await document().download(), isNotNull);
      expect(requests, 2);
    },
  );

  test('a missing cache is harmless on cold start', () async {
    await ChatDocumentDownloads.removeAbandoned(
      () async => throw const FileSystemException('gone'),
    );
    expect(await document().download(), isNotNull);
  });

  test(
    'one request, exact byte progress, private path and reusable file',
    () async {
      respond = () async => http.StreamedResponse(
        Stream.fromIterable([
          [1, 2],
          [3, 4],
        ]),
        200,
        contentLength: 4,
      );
      final item = document(name: '../../hostile.PDF');
      expect(document(), same(item));
      final updates = <ChatDownloadState>[];
      item.addListener(() => updates.add(item.value));
      final first = item.download();
      expect(item.download(), same(first));
      final path = (await first)!;
      expect(path, startsWith(root.path));
      expect(path, endsWith('.pdf'));
      expect(path, isNot(contains('hostile')));
      expect(await File(path).readAsBytes(), [1, 2, 3, 4]);
      expect(updates.map((state) => state.progress), contains(.5));
      expect(
        updates.where((s) => s.path != null).single.phase,
        ChatDownloadPhase.ready,
      );
      expect(item.value.progress, 1);
      expect(await item.download(), path);
      expect(requests, 1);
      await File(path).delete();
      expect(await item.download(), isNotNull);
      expect(requests, 2);
      await downloads.close();
      expect(await root.list().isEmpty, isTrue);
      expect(await item.download(), isNull);
    },
  );

  test(
    'unknown length stays indeterminate until the stream finishes',
    () async {
      respond = () async => http.StreamedResponse(Stream.value([7, 8]), 200);
      final item = document(
        address: '${AppConfig.baseUrl}/uploads/chat/1/file.csv',
        name: 'report.csv',
      );
      final updates = <ChatDownloadState>[];
      item.addListener(() => updates.add(item.value));
      expect(await item.download(), isNotNull);
      final live = updates.where(
        (s) => s.phase == ChatDownloadPhase.downloading,
      );
      expect(live.last.received, 2);
      expect(live.every((s) => s.progress == null), isTrue);
      expect(item.value.total, 2);
      expect(item.value.progress, 1);
    },
  );

  test(
    'local copies must be regular, non-empty files of the right size',
    () async {
      final file = File('${root.path}/report.pdf');
      expect(await usableChatDocument(root.path, expectedBytes: null), isFalse);
      expect(await usableChatDocument(file.path, expectedBytes: 3), isFalse);
      await file.create();
      expect(await usableChatDocument(file.path, expectedBytes: null), isFalse);
      await file.writeAsBytes([1, 2]);
      expect(await usableChatDocument(file.path, expectedBytes: 3), isFalse);
      expect(await usableChatDocument(file.path, expectedBytes: 2), isTrue);
      expect(
        await usableChatDocument(file.path, expectedBytes: null, maxBytes: 1),
        isFalse,
      );
    },
  );

  test(
    'a short interrupted read restarts once without joining partial bytes',
    () async {
      Stream<List<int>> broken() async* {
        yield [9, 9];
        throw const SocketException('connection interrupted');
      }

      respond = () async {
        if (requests == 1) {
          return http.StreamedResponse(broken(), 200, contentLength: 3);
        }
        expect(root.listSync(recursive: true).whereType<File>(), isEmpty);
        return small();
      };
      final item = document();
      final phases = <ChatDownloadPhase>[];
      item.addListener(() => phases.add(item.value.phase));
      final task = item.download();
      expect(item.download(), same(task));
      final path = (await task)!;
      expect(requests, 2);
      expect(phases, isNot(contains(ChatDownloadPhase.failed)));
      expect(await File(path).readAsBytes(), [1, 2, 3]);
      expect(root.listSync(recursive: true).whereType<File>(), hasLength(1));
    },
  );

  test('a repeated short body stops and leaves a manual retry', () async {
    respond = () async =>
        http.StreamedResponse(Stream.value([1]), 200, contentLength: 3);
    final item = document();
    expect(await item.download(), isNull);
    expect(requests, 2);
    expect(item.value.phase, ChatDownloadPhase.failed);
    expect(root.listSync(recursive: true).whereType<File>(), isEmpty);
    respond = small;
    expect(await item.download(), isNotNull);
    expect(requests, 3);
  });

  test('a large interrupted body waits for a manual retry', () async {
    await downloads.close();
    const limit = 1024 * 1024;
    downloads = ChatDocumentDownloads(
      userId: '7',
      temporaryDirectory: () async => root,
      client: () => _DownloadClient(() async {
        requests++;
        return http.StreamedResponse(
          Stream.value(List<int>.filled(limit + 1, 0)),
          200,
          contentLength: limit + 2,
        );
      }),
    );
    final item = document();
    expect(await item.download(), isNull);
    expect(requests, 1);
    expect(item.value.phase, ChatDownloadPhase.failed);
    expect(root.listSync(recursive: true).whereType<File>(), isEmpty);
  });

  test('a cancelled retry never publishes or keeps a file', () async {
    final second = Completer<void>();
    final delayed = Completer<http.StreamedResponse>();
    respond = () async {
      if (requests == 1) {
        return http.StreamedResponse(Stream.value([1]), 200, contentLength: 3);
      }
      second.complete();
      return delayed.future;
    };
    final item = document();
    final task = item.download();
    await second.future;
    item.cancel();
    expect(await task, isNull);
    delayed.complete(await small());
    expect(requests, 2);
    expect(item.value.phase, ChatDownloadPhase.idle);
    expect(root.listSync(recursive: true).whereType<File>(), isEmpty);
  });

  test('a cancelled read removes partial bytes and allows retry', () async {
    final bytes = StreamController<List<int>>();
    respond = () async => http.StreamedResponse(bytes.stream, 200);
    final item = document();
    final seen = Completer<void>();
    item.addListener(() {
      if (item.value.received == 2 && !seen.isCompleted) seen.complete();
    });
    final result = item.download();
    bytes.add([3, 4]);
    await seen.future;
    item.cancel();
    expect(await result, isNull);
    expect(item.value.phase, ChatDownloadPhase.idle);
    expect(bytes.hasListener, isFalse);
    expect(root.listSync(recursive: true).whereType<File>(), isEmpty);
    await bytes.close();
    respond = small;
    expect(await item.download(), isNotNull);
    expect(requests, 2);
  });

  test(
    'closing a session cancels delayed headers and removes its completed files',
    () async {
      final first = document();
      final path = (await first.download())!;
      final started = Completer<void>();
      final delayed = Completer<http.StreamedResponse>();
      respond = () {
        started.complete();
        return delayed.future;
      };
      final second = document(address: '$url-new');
      final result = second.download();
      await started.future;
      await downloads.close();
      expect(await result, isNull);
      delayed.complete(await small());
      expect(await File(path).exists(), isFalse);
      expect(await second.download(), isNull);
      respond = small;
      downloads = session('8');
      final other = (await document().download())!;
      expect(other, isNot(path));
      expect(requests, 3);
    },
  );

  test('a cancellation on the same turn never sends the request', () async {
    final item = document();
    final result = item.download();
    item.cancel();
    expect(await result, isNull);
    expect(requests, 0);
  });

  test(
    'rejects unsigned sessions, other hosts, redirects and executable extensions',
    () async {
      for (final address in [
        'file:///tmp/test.pdf',
        'https://res.cloudinary.com.invalid/file.pdf',
        'http://res.cloudinary.com/private',
      ]) {
        expect(await document(address: address).download(), isNull);
      }
      expect(await document(name: 'wrong.pdf.exe').download(), isNull);
      expect(requests, 0);
      respond = () async => http.StreamedResponse(const Stream.empty(), 302);
      expect(await document(address: '$url-redirect').download(), isNull);
      expect(requests, 1);
      await downloads.close();
      downloads = session(null);
      expect(await document().download(), isNull);
      expect(requests, 1);
    },
  );

  test(
    'size limits, short streams and transport errors never publish a file',
    () async {
      final item = document();
      for (final reply in <http.StreamedResponse Function()>[
        () =>
            http.StreamedResponse(const Stream.empty(), 200, contentLength: 10),
        () => http.StreamedResponse(Stream.value(List.filled(9, 0)), 200),
        () => http.StreamedResponse(Stream.value([1]), 200, contentLength: 2),
        () =>
            http.StreamedResponse(Stream.value([1, 2]), 200, contentLength: 1),
        () => http.StreamedResponse(const Stream.empty(), 200),
        () => http.StreamedResponse(
          Stream.error(const SocketException('offline')),
          200,
        ),
      ]) {
        respond = () async => reply();
        expect(await item.download(), isNull);
        expect(item.value.phase, ChatDownloadPhase.failed);
        expect(item.value.path, isNull);
        expect(root.listSync(recursive: true).whereType<File>(), isEmpty);
      }
      respond = small;
      expect(await item.download(), isNotNull);
    },
  );

  test(
    'the declared size checks chunked bodies and changed metadata cannot reuse a file',
    () async {
      ChatDocumentTransfer sized(int size, [String name = 'report.pdf']) =>
          downloads.forDocument(
            url: url,
            filename: name,
            expectedBytes: size,
            messageId: 'm1',
          );
      final item = sized(3);
      expect(sized(3, 'Estimate.PDF'), same(item));
      expect(sized(3, 'report.exe'), isNot(same(item)));
      expect(sized(2), isNot(same(item)));
      expect(await sized(9).download(), isNull);
      expect(requests, 0);
      for (final length in [2, 4]) {
        respond = () async =>
            http.StreamedResponse(Stream.value(List.filled(length, 0)), 200);
        expect(await item.download(), isNull);
        expect(item.value.phase, ChatDownloadPhase.failed);
        expect(root.listSync(recursive: true).whereType<File>(), isEmpty);
      }
      respond = small;
      expect(await sized(2).download(), isNull);
      final updates = <double?>[];
      item.addListener(() => updates.add(item.value.progress));
      respond = () async => http.StreamedResponse(
        Stream.fromIterable([
          [1],
          [2, 3],
        ]),
        200,
      );
      expect(await item.download(), isNotNull);
      expect(updates, contains(1 / 3));
      expect(await sized(3, 'report.exe').download(), isNull);
    },
  );

  test('sign-out inside a progress callback drains every transfer', () async {
    final cached = (await document().download())!;
    final item = document(address: '$url-next');
    Future<void>? closing;
    item.addListener(() {
      if (item.value.phase == ChatDownloadPhase.downloading) {
        closing = downloads.close();
      }
    });
    expect(await item.download(), isNull);
    expect(closing, isNotNull);
    await closing;
    expect(requests, 1);
    expect(await File(cached).exists(), isFalse);
    expect(await root.list().isEmpty, isTrue);
    expect(await item.download(), isNull);
  });

  test('cancelling at publication removes the renamed file', () async {
    final item = document();
    item.addListener(() {
      if (item.value.phase == ChatDownloadPhase.ready) item.cancel();
    });
    expect(await item.download(), isNull);
    expect(item.value.phase, ChatDownloadPhase.idle);
    expect(root.listSync(recursive: true).whereType<File>(), isEmpty);
  });

  test('all sign-out callers wait for the same file cleanup', () async {
    final path = (await document().download())!;
    final first = downloads.close();
    final second = downloads.close();
    expect(second, same(first));
    await second;
    expect(await File(path).exists(), isFalse);
  });
}
