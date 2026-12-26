// What a failed story upload means: safe to retry, or possibly posted.
import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:azaman/models/story_sale.dart';
import 'package:azaman/screens/story_publish.dart';
import 'package:azaman/services/api_client.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http_parser/http_parser.dart';
import 'package:image_picker/image_picker.dart';

class _Api extends ApiClient {
  _Api(this.answers);

  /// Each entry is a response to return or an error to throw, in order.
  final List<Object> answers;
  final requests = <http.MultipartRequest>[];

  @override
  Future<http.Response> multipart(
    String endpoint,
    http.MultipartRequest request, {
    Duration timeout = const Duration(seconds: 60),
  }) async {
    expect(endpoint, '/stories');
    requests.add(request);
    final answer = answers[requests.length - 1];
    if (answer is http.Response) return answer;
    throw answer;
  }
}

StoryUpload _photo() => StoryUpload(
  bytes: Uint8List.fromList([1, 2, 3]),
  name: 'story.png',
  type: MediaType('image', 'png'),
);

http.Response _created() =>
    http.Response('{"success":true,"story":{"id":9}}', 201);

Matcher _failure({required bool mayBePosted}) => isA<StoryPublishFailure>()
    .having((f) => f.mayBePosted, 'mayBePosted', mayBePosted);

void main() {
  test('a confirmed story sends the file and the trimmed caption', () async {
    final api = _Api([_created()]);
    await publishStory(api, _photo(), caption: '  Lunch  ');
    final request = api.requests.single;
    expect(request.fields, {'caption': 'Lunch'});
    expect(request.files.single.field, 'file');
    expect(request.files.single.contentType.toString(), 'image/png');
  });

  test(
    'a story for close friends says so; one that sells never does',
    () async {
      final api = _Api([_created(), _created(), _created()]);
      await publishStory(api, _photo());
      await publishStory(api, _photo().meant(closeFriends: true));
      await publishStory(
        api,
        _photo().meant(
          sale: const StorySale(businessId: 'b', offers: []),
          closeFriends: true,
        ),
      );
      expect(
        [for (final r in api.requests) r.fields['audience']],
        [null, 'CLOSE_FRIENDS', null],
      );
    },
  );

  test('nobody to show it to is said in the words of the server', () async {
    final api = _Api([
      ApiException(
        message: 'Add somebody to your close friends first.',
        statusCode: 409,
        code: 'NO_CLOSE_FRIENDS',
      ),
    ]);
    await expectLater(
      publishStory(api, _photo().meant(closeFriends: true)),
      throwsA(
        isA<StoryPublishFailure>().having(
          (f) => f.message,
          'message',
          contains('Add somebody to your close friends first.'),
        ),
      ),
    );
  });

  test('a clear refusal is safe to try again', () async {
    for (final answer in <Object>[
      http.Response('{"success":false}', 400),
      ApiException(message: 'too large', statusCode: 413),
      ApiException(message: 'slow down', statusCode: 429),
      const SocketException('Failed host lookup: \'api.example\''),
    ]) {
      await expectLater(
        publishStory(_Api([answer]), _photo()),
        throwsA(_failure(mayBePosted: false)),
        reason: '$answer',
      );
    }
  });

  test('a lost or unclear answer may already be posted', () async {
    for (final answer in <Object>[
      TimeoutException('slow'),
      http.ClientException('Connection closed before full header'),
      ApiException(message: 'timeout', statusCode: 408),
      ApiException(message: 'server error', statusCode: 500),
      http.Response('{"success":true}', 201),
      http.Response('not json', 201),
    ]) {
      await expectLater(
        publishStory(_Api([answer]), _photo()),
        throwsA(_failure(mayBePosted: true)),
        reason: '$answer',
      );
    }
  });

  test('a request spent on an expired sign-in is rebuilt once', () async {
    final api = _Api([
      StateError("Can't finalize a finalized Request."),
      _created(),
    ]);
    await publishStory(api, _photo());
    expect(api.requests, hasLength(2));
    expect(identical(api.requests[0], api.requests[1]), isFalse);
  });

  test(
    'a video keeps its type, so the server does not store a photo',
    () async {
      final upload = await readStoryMedia(
        XFile.fromData(
          Uint8List.fromList([1]),
          name: 'clip.mp4',
          mimeType: 'video/mp4',
        ),
        video: true,
      );
      expect(upload.type.toString(), 'video/mp4');
    },
  );

  test('a file of the wrong kind is refused before anything is sent', () {
    expect(
      readStoryMedia(
        XFile.fromData(
          Uint8List.fromList([1]),
          name: 'photo.png',
          mimeType: 'image/png',
        ),
        video: true,
      ),
      throwsA(_failure(mayBePosted: false)),
    );
  });
}
