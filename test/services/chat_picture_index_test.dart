import 'package:azaman/models/chat_message.dart';
import 'package:azaman/services/chat_picture_index.dart';
import 'package:azaman/services/chat_picture_removal.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:azaman/services/chat_profile_service.dart';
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
    MessageKind kind = MessageKind.image,
    DateTime? expiry,
    MessageStatus status = MessageStatus.sent,
  }) => ChatMessage(
    id: id,
    localId: id,
    senderId: '2',
    isMe: false,
    kind: kind,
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
    'remove only measured copies still exclusive to the selected chat',
    () async {
      await ChatPictureIndex.record(owner, 'friend', chat, [
        photo('1', image),
        photo('2', other),
      ]);
      final rows = [
        (url: image, file: 'original.jpg'),
        (url: sizedPictureUrl(image, 640), file: 'small.jpg'),
        (url: other, file: 'other.jpg'),
        (url: image, file: '../outside.jpg'),
      ];
      final selection = (await ChatPictureIndex.rank(
        owner,
        rows,
        (_) => 20,
      )).single;
      expect(selection.pictureBytes, 60);
      final removed = <String>[];
      final key = ChatPictureIndex.pictureKey(owner, image)!;
      var active = true;
      Future<int> clear() => removeChatPictures(
        owner,
        selection,
        () => active,
        selected: {key},
        readCache: () async => [
          for (final row in rows)
            CacheObject(
              row.url,
              id: rows.indexOf(row) + 1,
              relativePath: row.file,
              validTill: DateTime(2030),
            ),
        ],
        evict: (row, bytes, current) async {
          expect(bytes, 20);
          removed.add(row.relativePath);
          return true;
        },
      );
      rows.add((url: image, file: 'after.jpg'));
      expect(await clear(), 40);
      expect(removed, ['original.jpg', 'small.jpg']);
      removed.clear();
      rows.add((url: other, file: 'small.jpg'));
      expect(await clear(), 20);
      expect(removed, ['original.jpg']);
      active = false;
      expect(await clear(), 0);
      active = true;
      await ChatPictureIndex.record(owner, 'group', 'elsewhere', [
        photo('3', image),
      ]);
      expect(await clear(), 0);
      expect(removed, ['original.jpg']);
    },
  );

  test(
    'conflicting files cannot preview another chat in either order',
    () async {
      await ChatPictureIndex.record(owner, 'friend', chat, [
        photo('id-111', image),
      ]);
      await ChatPictureIndex.record(owner, 'group', chat, [
        photo('id-222', other),
      ]);
      for (final url in [other, 'https://example.org/untracked']) {
        final entries = [
          (url: image, file: 'shared.jpg'),
          (url: url, file: 'shared.jpg'),
          (url: image, file: 'shared.jpg'),
          (url: image, file: 'safe.jpg'),
        ];
        for (final rows in [entries, entries.reversed, entries.skip(1)]) {
          final usage = await ChatPictureIndex.rank(owner, rows, (_) => 12);
          expect(usage.single.bytes, 12);
          expect(usage.single.previewFiles.values.single, 'safe.jpg');
        }
      }
    },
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

  test(
    'profile files require a permanent, scoped and public chat upload',
    () async {
      Map<String, dynamic> row() => {
        'id': 'profile-photo',
        'source': 'DIRECT',
        'friendshipId': chat,
        'senderId': 8,
        'type': 'IMAGE',
        'createdAt': '2026-01-01T00:00:00Z',
        'expiresAt': null,
        'mediaUrl': image,
      };
      final rejected = [
        row()..remove('expiresAt'),
        row()..['expiresAt'] = '2099-01-01T00:00:00Z',
        row()
          ..['source'] = 'TICKET'
          ..['ticketId'] = 'event',
        row()..['friendshipId'] = 'foreign',
        row()..['groupId'] = chat,
        row()..['mediaUrl'] = 'https://private.example/chat/secret.jpg',
        row()
          ..['mediaUrl'] =
              'https://name@res.cloudinary.com/test/image/upload/chat/private.jpg',
        row()..['mediaUrl'] = '$image?token=private',
        row()..['mediaUrl'] = 'file:///chat/secret.jpg',
      ];
      for (final bad in rejected) {
        await ChatPictureIndex.recordShared(owner, 'friend', chat, [
          VaultItem.fromJson(bad),
        ], stillCurrent: () => true);
        expect((await SharedPreferences.getInstance()).getKeys(), isEmpty);
      }
      final one = VaultItem.fromJson(row());
      var current = true;
      final write = ChatPictureIndex.recordShared(owner, 'friend', chat, [
        one,
      ], stillCurrent: () => current);
      current = false;
      await write;
      expect(await read(), isEmpty);
      await ChatPictureIndex.recordShared(owner, 'friend', chat, [
        one,
        one,
      ], stillCurrent: () => true);
      await ChatPictureIndex.record(owner, 'friend', chat, [
        photo(one.id, image),
      ]);
      expect((await read()).single.bytes, 1700);
      await ChatPictureIndex.forgetMessage(owner, 'friend', chat, one.id);
      expect(await read(), isEmpty);
    },
  );

  test(
    'only actual frame files and completed, matching documents count',
    () async {
      const video =
          'https://res.cloudinary.com/test/video/upload/v12/chat/example.mp4';
      const voice =
          'https://res.cloudinary.com/test/video/upload/v12/chat/note.m4a';
      const doc = 'https://res.cloudinary.com/test/raw/upload/v12/chat/doc.pdf';
      final movie = photo('movie', video, kind: MessageKind.video);
      final document = photo('doc', doc, kind: MessageKind.document);
      await ChatPictureIndex.record(owner, 'group', chat, [
        movie,
        document,
        photo('voice', voice, kind: MessageKind.audio),
        photo('one', image),
      ]);
      final frame = ChatPictureIndex.mediaKey(owner, movie)!;
      final downloaded = ChatPictureIndex.documentKey(owner, 'doc', doc);
      expect(await ChatPictureIndex.rank(owner, [], (_) => 0), isEmpty);
      final result = await ChatPictureIndex.rank(
        owner,
        [
          (url: videoStillUrl(video)!, file: 'normal.jpg'),
          (url: videoStillUrl(video, less: true)!, file: 'small.jpg'),
          (url: videoStillUrl(video, less: true)!, file: 'small.jpg'),
          (url: image, file: 'photo.jpg'),
          (url: video, file: 'stream.mp4'),
          (url: voice, file: 'audio.m4a'),
          (url: doc, file: 'not-a-picture.pdf'),
        ],
        (name) => name == 'small.jpg' ? 10 : 20,
        documents: {
          downloaded: 500,
          ChatPictureIndex.documentKey(owner, 'wrong', doc): 800,
          ChatPictureIndex.documentKey('other', 'doc', doc): 800,
        },
      );
      final entry = result.single;
      expect(entry.bytes, 550);
      expect(entry.sizes.length, 3);
      expect(entry.documentBytes, 500);
      expect(entry.documents, {downloaded});
      expect(entry.videoPreviews, {frame});
      expect(entry.previewFiles[frame], 'small.jpg');
      expect(entry.previewFiles.values, contains('photo.jpg'));
      expect(entry.previewFiles.containsKey(downloaded), isFalse);
      await ChatPictureIndex.record(owner, 'group', chat, [
        photo('doc', '', deleted: true),
      ]);
      expect(
        await ChatPictureIndex.rank(
          owner,
          [],
          (_) => 0,
          documents: {downloaded: 500},
        ),
        isEmpty,
      );
    },
  );
}
