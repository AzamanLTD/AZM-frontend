// The upload counts what has left the phone, and can be stopped on the way.
import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

import 'package:azaman/services/chat_media_service.dart';

void main() {
  late HttpServer server;
  setUp(() async => server = await HttpServer.bind('127.0.0.1', 0));
  tearDown(() => server.close(force: true));

  ChatUploadRequest request({
    void Function(double)? onProgress,
    Future<void>? stop,
  }) => ChatUploadRequest(
    'POST',
    Uri.parse('http://127.0.0.1:${server.port}/up'),
    () async => http.MultipartFile.fromBytes(
      'file',
      List.filled(300000, 7),
      filename: 'cat.jpg',
    ),
    onProgress: onProgress,
    stop: stop,
  )..fields['duration'] = '4';

  test('progress ends at the whole of it', () async {
    server.listen((r) async {
      final got = await r.fold<int>(0, (n, bytes) => n + bytes.length);
      expect(got, r.contentLength);
      r.response.write('ok');
      await r.response.close();
    });
    final parts = <double>[];
    final answer = await request(onProgress: parts.add).send();
    expect(answer.statusCode, 200);
    expect(parts, isNotEmpty);
    expect(parts.last, 1);
    for (var i = 1; i < parts.length; i++) {
      expect(parts[i], greaterThanOrEqualTo(parts[i - 1]));
    }
  });

  test('stopping it ends the request', () async {
    server.listen((_) {}); // Never answers.
    final stop = Completer<void>();
    final sent = request(stop: stop.future).send();
    Timer(const Duration(milliseconds: 50), stop.complete);
    await expectLater(sent, throwsA(isA<http.RequestAbortedException>()));
  });
}
