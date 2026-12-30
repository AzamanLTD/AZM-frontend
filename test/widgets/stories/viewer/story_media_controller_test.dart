// Media controller: one story's media load (Overhaul 05 §3.2).
// Review pass 2: the dispose-during-prepare race — a video initialize()
// completing after the viewer (and its page) is gone must not touch the
// disposed ChangeNotifier.
import 'package:flutter_test/flutter_test.dart';

import 'package:azaman/models/story_model.dart';
import 'package:azaman/widgets/stories/viewer/story_media_controller.dart';

StoryItem _videoItem() => StoryItem(
  id: 'v0',
  mediaUrl: 'https://cdn.example.com/v0.mp4',
  mediaType: 'IMAGE', // feed sends nothing; the sniffer decides
  durationSeconds: 5,
  boosted: false,
  seen: false,
  createdAt: DateTime(2026, 10, 1),
);

void main() {
  test('local event and product art never enter the network image cache', () {
    StoryMediaController controller(String url, {String kind = 'IMAGE'}) {
      final result = StoryMediaController(
        StoryItem(
          id: 'poster',
          mediaUrl: url,
          mediaType: kind,
          durationSeconds: 5,
          boosted: false,
          seen: false,
          createdAt: DateTime(2026, 10, 1),
        ),
      );
      addTearDown(result.dispose);
      return result;
    }

    expect(controller('art:stay:event:jazz', kind: 'VIDEO').isVideo, isFalse);
    for (final url in [
      'art:stay:event:jazz',
      'art:stay:event:sunset',
      'art:shop:1',
      '',
    ]) {
      expect(controller(url).imageProvider(390), isNull);
    }
    expect(
      controller('https://cdn.example.com/event.jpg').imageProvider(390),
      isNotNull,
    );
  });

  test(
    'dispose racing prepare() completes without touching the disposed notifier',
    () async {
      final controller = StoryMediaController(_videoItem());
      final prepare = controller.prepare();
      // Viewer dismissed while initialize() is still in flight.
      controller.dispose();
      await prepare; // must not throw "used after being disposed"
    },
  );

  test('image kind sniffing treats extension-less signed URLs as images', () {
    expect(
      StoryMediaKindSniffer.sniff('https://cdn.example.com/abc?sig=xyz'),
      StoryMediaKind.image,
    );
    expect(
      StoryMediaKindSniffer.sniff('https://cdn.example.com/clip.mp4?sig=1'),
      StoryMediaKind.video,
    );
  });
}
