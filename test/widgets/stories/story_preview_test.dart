import 'package:azaman/models/pending_story.dart';
import 'package:azaman/widgets/marketplace/marketplace_status_rail.dart';
import 'package:azaman/models/story_model.dart';
import 'package:azaman/widgets/stories/story_rail_strip.dart';
import 'package:flutter_test/flutter_test.dart';

const cdn = 'https://res.cloudinary.com/example';
const photo = '$cdn/image/upload/v42/story/latest.jpg';
const video = '$cdn/video/upload/v42/story/clip.mp4';

StoryItem item(
  int day,
  String url, {
  bool seen = false,
  String? thumbnail,
  String? type,
}) => StoryItem.fromJson({
  'id': '$day',
  'mediaUrl': url,
  'thumbnailUrl': thumbnail,
  'mediaType': type,
  'seen': seen,
  'createdAt': DateTime.utc(2026, 12, day).toIso8601String(),
});

StoryGroup group(List<StoryItem> stories) => StoryGroup(
  authorId: 1,
  authorUsername: 'Ama',
  authorAvatarUrl: '$cdn/image/upload/avatar.jpg',
  hasUnseen: stories.any((s) => !s.seen),
  isBoosted: false,
  stories: stories,
);

void main() {
  test(
    'a business preview uses its current story and authoritative unread state',
    () {
      final now = DateTime.utc(2026, 12, 28);
      final state = <String, dynamic>{
        'hasActiveStory': true,
        'hasUnseenStory': true,
        'latestMediaUrl': photo,
        'latestExpiresAt': now
            .add(const Duration(minutes: 1))
            .toIso8601String(),
      };
      final biz = {'storyState': state};
      expect(businessHasUnseenStory(biz), isTrue);
      expect(businessStoryPreview(biz, now: now), contains('w_240'));
      expect(
        businessStoryPreview(biz, now: now.add(const Duration(minutes: 1))),
        isNull,
      );
      state['latestMediaUrl'] = video;
      expect(businessStoryPreview(biz, now: now), endsWith('.jpg'));
      state['hasActiveStory'] = false;
      expect(businessHasUnseenStory(biz), isFalse);
      expect(businessStoryPreview(biz, now: now), isNull);
    },
  );

  test('latest photo wins regardless of feed order and seen state', () {
    final old = item(1, video, thumbnail: 'old.jpg');
    final latest = item(2, photo, seen: true);
    for (final items in [
      [old, latest],
      [latest, old],
    ]) {
      expect(
        storyPreviewUrl(group(items)),
        '$cdn/image/upload/c_limit,f_auto,q_auto,w_240/v42/story/latest.jpg',
      );
      expect(storyPreviewUrl(group(items), less: true), contains('w_160/'));
    }
  });

  test('uses an explicit poster or a still, never a movie download', () {
    expect(
      storyPreviewUrl(group([item(1, video, thumbnail: ' poster.jpg ')])),
      'poster.jpg',
    );
    for (final type in ['VIDEO', null]) {
      expect(
        storyPreviewUrl(group([item(1, video, type: type)])),
        '$cdn/video/upload/so_0,c_limit,q_auto:eco,w_320/v42/story/clip.jpg',
      );
    }
  });

  test(
    'missing or unsupported media falls back without showing older work',
    () {
      expect(storyPreviewUrl(group([])), isNull);
      for (final url in ['', 'https://example.com/clip.mp4', 'file:///x.jpg']) {
        expect(storyPreviewUrl(group([item(1, photo), item(2, url)])), isNull);
      }
    },
  );

  test('unconfirmed uploads never become remote previews', () {
    final pending = StoryItem.fromPending(
      PendingStory(
        id: 'sending',
        name: 'story.jpg',
        mimeType: 'image/jpeg',
        video: false,
        createdAt: DateTime.utc(2026, 12, 3),
      ),
    );
    expect(storyPreviewUrl(group([pending])), isNull);
    final posted = item(2, photo);
    expect(
      storyPreviewUrl(group([pending, posted])),
      storyPreviewUrl(group([posted])),
    );
  });
}
