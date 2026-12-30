import 'dart:io';
import 'dart:typed_data';

import 'package:azaman/services/chat_media_export.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

class _Client extends http.BaseClient {
  _Client(this.stream, {this.mime = 'image/png', this.length});
  final Stream<List<int>> stream;
  final String mime;
  final int? length;
  bool closed = false;
  @override
  void close() {
    closed = true;
  }

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    expect(request.followRedirects, isFalse);
    return http.StreamedResponse(
      stream,
      200,
      contentLength: length,
      headers: {'content-type': mime},
    );
  }
}

void main() {
  Future<ChatExport?> read(_Client client, {bool Function()? allowed}) =>
      readChatExport(
        url: 'https://example.invalid/file',
        video: false,
        allowed: allowed ?? () => true,
        openClient: () => client,
      );
  test('hands the actual bytes to the picker, ignoring URL suffixes', () async {
    final client = _Client(
      Stream.fromIterable([
        [1],
        [2, 3],
      ]),
      length: 3,
    );
    final saved = await read(client);
    expect(saved!.bytes, [1, 2, 3]);
    expect(saved.mime, 'image/png');
    expect(saved.name, endsWith('.png'));
    expect(client.closed, isTrue);
  });
  test('does not keep downloading after the viewer loses access', () async {
    bool allowed = true;
    Stream<List<int>> data() async* {
      yield [1];
      allowed = false;
      yield [2];
      fail('Read another chunk after access ended.');
    }

    final client = _Client(data());
    expect(await read(client, allowed: () => allowed), isNull);
    expect(client.closed, isTrue);
  });
  test(
    'rejects missing, truncated, mismatched and over-limit responses',
    () async {
      for (final client in [
        _Client(const Stream.empty()),
        _Client(Stream.value([1]), length: 2),
        _Client(Stream.value([1]), mime: 'text/html'),
        _Client(Stream.value([1]), mime: 'video/mp4'),
        _Client(Stream.value([1]), length: 11 * 1024 * 1024),
        _Client(
          Stream.fromIterable([
            Uint8List(10 * 1024 * 1024),
            [1],
          ]),
        ),
      ]) {
        await expectLater(read(client), throwsFormatException);
        expect(client.closed, isTrue);
      }
    },
  );
  test(
    'a local video never needs a network request and remains in place',
    () async {
      final temp = await Directory.systemTemp.createTemp('local-video');
      addTearDown(() => temp.delete(recursive: true));
      final file = await File('${temp.path}/movie.mov').writeAsBytes([1, 2]);
      final export = await readChatExport(
        url: '',
        video: true,
        allowed: () => true,
        localPath: file.path,
        openClient: () => throw StateError('unexpected network'),
      );
      expect(export!.mime, 'video/quicktime');
      expect(export.bytes, [1, 2]);
      expect(await temp.list().length, 1);
    },
  );
}
