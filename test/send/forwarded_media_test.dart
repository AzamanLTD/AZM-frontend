import 'package:azaman/models/chat_message.dart';
import 'package:azaman/providers/premium_chat_provider.dart';
import 'package:azaman/services/chat_media_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

void main() {
  test(
    'a refreshed upload has new streams and retains voice note metadata',
    () async {
      final request = ChatUploadRequest(
        'POST',
        Uri.parse('https://example.org/upload'),
        () async => http.MultipartFile.fromBytes('file', [
          1,
          2,
          3,
        ], filename: 'voice.m4a'),
      )..fields['duration'] = '7';
      for (final token in ['first', 'second']) {
        request.headers['Authorization'] = token;
        final attempt = await request.freshBody();
        expect(attempt.headers['Authorization'], token);
        expect(attempt.fields['duration'], '7');
        expect(await attempt.files.single.finalize().toBytes(), [1, 2, 3]);
      }
    },
  );
  test('group copies keep attribution and sticker path', () {
    final m = ChatMessage.fromJson({
      'id': 'x',
      'type': 'STICKER',
      'stickerAssetPath': 'assets/sticker.png',
      'metadata': {'forwardedFromUser': 'Ada'},
    }, myUserId: '1');
    expect(m.forwardedFromUser, 'Ada');
    expect(m.stickerAssetPath, 'assets/sticker.png');
  });
  for (final (context, event, key) in [
    (ChatContext.friend, 'friend_message', 'friendshipId'),
    (ChatContext.group, 'new_group_message', 'groupId'),
  ]) {
    test('only the open conversation accepts $event', () {
      final current = ChatContextParams(context: context, contextId: 'a');
      expect(current.acceptsEvent(event, {key: 'a'}), isTrue);
      expect(current.acceptsEvent(event, {key: 'b'}), isFalse);
      expect(current.acceptsEvent(event, {}), isFalse);
    });
  }
}
