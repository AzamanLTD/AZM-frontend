import 'package:azaman/models/chat_message.dart';
import 'package:azaman/services/chat_picture_index.dart';
import 'package:azaman/utils/picture_size.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  const image = 'https://res.cloudinary.com/test/image/upload/v12/chat/one.jpg';
  const other = 'https://res.cloudinary.com/test/image/upload/v12/chat/two.jpg';
  const owner = 'the-owner';
  const chat = 'our-conversation';

  ChatMessage photo(
    String id,
    String url, {
    bool deleted = false,
    DateTime? expiry,
    MessageStatus status = MessageStatus.sent,
  }) => ChatMessage(
    id: id,
    localId: id,
    senderId: '2',
    isMe: false,
    kind: MessageKind.image,
    text: 'private caption',
    mediaUrl: url,
    timestamp: DateTime.now(),
    isDeleted: deleted,
    expiresAt: expiry,
    status: status,
  );

  Future<List<ChatPictureUsage>> read([String user = owner]) =>
      ChatPictureIndex.rank(
        user,
        [
          (url: image, file: 'source'),
          (url: sizedPictureUrl(image, 640), file: 'scaled'),
          (url: sizedPictureUrl(image, 640), file: 'scaled'),
          (url: sizedPictureUrl(image, 640, less: true), file: 'small'),
          (url: image, file: 'evicted'),
          (url: other, file: 'second'),
        ],
        (file) =>
            const {
              'source': 1000,
              'scaled': 500,
              'small': 200,
              'second': 2200,
            }[file] ??
            0,
      );

  test(
    'rank real copies once, aggregate sizes and isolate account and group keys',
    () async {
      await Future.wait([
        ChatPictureIndex.record(owner, 'friend', chat, [
          photo('id-111', image),
        ]),
        ChatPictureIndex.record(owner, 'group', chat, [photo('id-222', other)]),
      ]);
      final ranked = await read();
      expect(ranked.map((u) => u.bytes), [2200, 1700]);
      expect(ranked.first.chat, ChatPictureIndex.chatKey(owner, 'group', chat));
      expect(ranked.last.sizes.length, 1);
      expect(ranked.last.previewFiles.values.single, 'small');
      expect(ranked.first.previewFiles.values.single, 'second');
      final unsafe = await ChatPictureIndex.rank(owner, [
        (url: image, file: '../outside.png'),
      ], (_) => 10);
      expect(unsafe.single.previewFiles, isEmpty);
      expect(await read('someone-else'), isEmpty);
      expect(await ChatPictureIndex.rank(owner, [], (_) => 0), isEmpty);
      final prefs = await SharedPreferences.getInstance();
      final stored = prefs.getKeys().map((k) => '$k=${prefs.get(k)}').join();
      for (final private in [
        image,
        other,
        'private caption',
        'id-111',
        owner,
        chat,
      ]) {
        expect(stored, isNot(contains(private)));
      }
    },
  );

  test(
    'shared pictures stay unattributed until the ambiguity is removed',
    () async {
      final one = photo('a', image);
      await ChatPictureIndex.record(owner, 'friend', chat, [one]);
      await ChatPictureIndex.record(owner, 'group', chat, [photo('b', image)]);
      expect(await read(), isEmpty);
      await ChatPictureIndex.forget(owner, 'group', chat);
      expect((await read()).single.bytes, 1700);
      await ChatPictureIndex.record(owner, 'friend', chat, [
        photo('a', '', deleted: true),
      ]);
      expect(await read(), isEmpty);
    },
  );

  test(
    'no pending, disappearing, unacknowledged or unsupported media enters the index',
    () async {
      await ChatPictureIndex.record(owner, 'ticket', chat, [
        photo('one', image),
      ]);
      await ChatPictureIndex.record(owner, 'friend', chat, [
        photo('', image),
        photo('a', image, status: MessageStatus.failed),
        photo('b', image, status: MessageStatus.sending),
        photo('c', image, expiry: DateTime.now().add(const Duration(days: 1))),
        photo('d', other, deleted: true),
      ]);
      expect(await read(), isEmpty);
      expect(
        ChatPictureIndex.pictureKey(
          owner,
          'https://example.com/profile?name=/chat/',
        ),
        isNull,
      );
    },
  );
}
