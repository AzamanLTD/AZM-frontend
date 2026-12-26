// Stories on their way: shown at once, never called posted before the server
// says so, never sent twice by themselves, and kept for one account only.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:azaman/models/pending_story.dart';
import 'package:azaman/models/story_model.dart';
import 'package:azaman/screens/story_publish.dart';
import 'package:azaman/services/story_outbox.dart';
import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http_parser/http_parser.dart';

import '../support/chat_server_fake.dart' show useSecureStorage;

const _refused = StoryPublishFailure('Your story was not posted.');
const _lost = StoryPublishFailure('No answer.', mayBePosted: true);

StoryUpload _photo([List<int> bytes = const [1, 2, 3]]) => StoryUpload(
  bytes: Uint8List.fromList(bytes),
  name: 'story.png',
  type: MediaType('image', 'png'),
);

void main() {
  late Map<String, String> kept;
  late Directory folder;
  late List<(StoryUpload, String?)> sent;
  late Completer<String> answer;
  late int reloads;

  setUp(() {
    useSecureStorage(kept = {});
    final base = Directory.systemTemp.createTempSync('story_outbox');
    addTearDown(() => base.deleteSync(recursive: true));
    folder = Directory('${base.path}/pending_stories');
    sent = [];
    answer = Completer();
    reloads = 0;
  });

  Future<StoryOutbox> start({String account = '7'}) async {
    final outbox = StoryOutbox(
      account: () => account,
      send: (upload, caption) {
        sent.add((upload, caption));
        return answer.future;
      },
      onPosted: () => reloads++,
      folder: () async => folder,
      now: () => DateTime.utc(2026, 12, 24, 9),
    );
    addTearDown(() => outbox.written);
    await outbox.openForSession();
    return outbox;
  }

  Future<PendingStory> fail(StoryOutbox outbox, StoryPublishFailure why) async {
    final post = outbox.post(_photo(), video: false, caption: ' Lunch ');
    answer.completeError(why);
    expect(await post.outcome, why);
    await outbox.written;
    answer = Completer();
    return outbox.items.single;
  }

  test('a story shows at once and is posted only when confirmed', () async {
    final outbox = await start();
    final post = outbox.post(_photo(), video: false, caption: ' Lunch ');
    expect(outbox.items.single.status, 'Sending');
    expect(outbox.items.single.picture, isA<MemoryImage>());
    expect(outbox.items.single.caption, 'Lunch');
    expect(reloads, 0);

    answer.complete('9');
    expect(await post.outcome, isNull);
    expect(outbox.items.single.stage, PendingStoryStage.posted);
    expect(outbox.items.single.status, isNull);
    expect(reloads, 1);

    // Confirmed, so nothing is kept; it is shown until the feed has it.
    await outbox.written;
    expect(kept, isEmpty);
    expect(folder.existsSync(), isFalse);
    outbox.settle(['8']);
    expect(outbox.items, hasLength(1));
    outbox.settle(['9']);
    expect(outbox.items, isEmpty);
  });

  test('a refused story waits, and trying again sends the same one', () async {
    final outbox = await start();
    final story = await fail(outbox, _refused);
    expect(story.status, 'Not posted');
    expect(story.reason, _refused.message);
    expect(sent, hasLength(1), reason: 'it is never sent again by itself');

    final again = outbox.retry(story.id);
    expect(outbox.items.single.status, 'Sending');
    unawaited(outbox.retry(story.id)); // a second press while it is sending
    answer.complete('9');
    expect(await again, isNull);
    expect(sent, hasLength(2));
    expect(sent.last.$1.bytes, [1, 2, 3]);
    expect(sent.last.$2, 'Lunch');
    expect(outbox.items.single.stage, PendingStoryStage.posted);
  });

  test('one for close friends stays so after a restart', () async {
    final outbox = await start();
    final post = outbox.post(_photo().meant(closeFriends: true), video: false);
    answer.completeError(_refused);
    await post.outcome;
    await outbox.written;
    answer = Completer();

    final later = await start();
    expect(later.items.single.closeFriends, isTrue);
    expect(StoryItem.fromPending(later.items.single).forCloseFriends, isTrue);
    unawaited(later.retry(later.items.single.id));
    await pumpEventQueue();
    expect(sent.last.$1.closeFriends, isTrue);
    answer.complete('9');
    await later.written;
  });

  test('a later refusal does not settle an unconfirmed attempt', () async {
    final outbox = await start();
    final story = await fail(outbox, _lost);
    expect(story.status, 'Not confirmed');
    final again = outbox.retry(story.id);
    answer.completeError(_refused);
    await again;
    expect(outbox.items.single.mayBePosted, isTrue);
  });

  test('a new version stands in for the one it replaces', () async {
    final outbox = await start();
    final story = await fail(outbox, _lost);
    outbox.post(_photo([4]), video: false, replacing: story.id);
    expect(outbox.items, hasLength(1));
    expect(outbox.items.single.id, isNot(story.id));
    expect(outbox.items.single.mayBePosted, isTrue);
  });

  test('closing the app keeps the story and says what is not known', () async {
    final first = await start();
    first.post(_photo(), video: false, caption: 'Lunch');
    await first.written;
    first.dispose();

    final second = await start();
    final story = second.items.single;
    expect(story.status, 'Not confirmed');
    expect(story.caption, 'Lunch');
    expect(story.picture, isA<FileImage>());
    expect(sent, hasLength(1), reason: 'only the first run sent it');

    final again = second.retry(story.id);
    answer = Completer()..complete('9');
    await again;
    expect(sent.last.$1.bytes, [1, 2, 3]);
    expect(sent.last.$1.type.toString(), 'image/png');
  });

  test('a refusal is still a refusal after a restart', () async {
    final first = await start();
    await fail(first, _refused);
    first.dispose();
    final second = await start();
    expect(second.items.single.status, 'Not posted');
    expect(second.items.single.reason, _refused.message);
  });

  test('a story whose copy is gone says so and sends nothing', () async {
    final first = await start();
    final story = await fail(first, _refused);
    first.dispose();
    final second = await start();
    File(second.items.single.path!).deleteSync();
    final failure = await second.retry(story.id);
    expect(failure!.message, contains('could not be read'));
    expect(second.items.single.status, 'Not posted');
    expect(sent, hasLength(1));
  });

  test('a deleted story leaves the phone', () async {
    final outbox = await start();
    final story = await fail(outbox, _refused);
    expect(jsonDecode(kept[StoryOutbox.storageKey]!)['stories'], hasLength(1));
    outbox.discard(story.id);
    await outbox.written;
    expect(outbox.items, isEmpty);
    expect(kept, isEmpty);
    expect(folder.existsSync(), isFalse);
  });

  test('another account finds nothing and leaves nothing', () async {
    final first = await start();
    await fail(first, _refused);
    first.dispose();
    final other = await start(account: '8');
    expect(other.items, isEmpty);
    expect(kept, isEmpty);
    expect(folder.existsSync(), isFalse);
  });

  test(
    'signing out erases stories, and a late answer changes nothing',
    () async {
      final outbox = await start();
      final post = outbox.post(_photo(), video: false);
      await outbox.written;
      expect(kept, isNotEmpty);
      await outbox.clear();
      expect(outbox.items, isEmpty);
      expect(kept, isEmpty);
      expect(folder.existsSync(), isFalse);
      answer.complete('9');
      await post.outcome;
      expect(outbox.items, isEmpty);
      expect(reloads, 0);
    },
  );

  group('in the feed', () {
    StoryItem real(String id) => StoryItem.fromJson({
      'id': id,
      'mediaUrl': 'https://cdn.example.com/$id.jpg',
      'seen': true,
    });
    StoryGroup group(int id, List<StoryItem> stories) => StoryGroup(
      authorId: id,
      authorUsername: 'author$id',
      hasUnseen: false,
      isBoosted: false,
      stories: stories,
    );
    PendingStory pending(String id, PendingStoryStage stage, {String? story}) =>
        PendingStory(
          id: id,
          name: 'story.png',
          mimeType: 'image/png',
          video: false,
          createdAt: DateTime.utc(2026),
          stage: stage,
          storyId: story,
        );
    List<StoryGroup> merge(List<StoryGroup> feed, List<PendingStory> mine) =>
        storyGroupsWithPending(feed, mine, myId: 7, myUsername: 'me');

    test('a first story gives the member a ring of their own', () {
      final merged = merge(
        [
          group(8, [real('1')]),
        ],
        [pending('a', PendingStoryStage.sending)],
      );
      expect([for (final g in merged) g.authorId], [7, 8]);
      expect(merged.first.authorUsername, 'me');
      expect(merged.first.hasUnseen, isFalse);
      expect(merged.first.unposted!.id, 'a');
    });

    test('it joins the stories already there, newest first', () {
      final merged = merge(
        [
          group(7, [real('1')]),
          group(8, [real('2')]),
        ],
        [
          pending('b', PendingStoryStage.sending),
          pending('a', PendingStoryStage.notPosted),
        ],
      );
      expect(merged, hasLength(2));
      expect([for (final s in merged.first.stories) s.id], ['b', 'a', '1']);
      expect(merged.first.unposted!.id, 'a', reason: 'it needs a decision');
    });

    test('the real story takes the place of the local copy', () {
      final posted = pending('a', PendingStoryStage.posted, story: '9');
      expect(merge(const [], [posted]).single.unposted, isNull);
      final feed = [
        group(7, [real('9')]),
      ];
      expect(merge(feed, [posted]), same(feed));
    });
  });
}
