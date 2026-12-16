import 'package:flutter_test/flutter_test.dart';

import 'package:azaman/data/demo_seed_data.dart';
import 'package:azaman/visual/az_vertical_art.dart';

void main() {
  test('every demo thread names its friend with a drawn picture', () {
    for (final f in DemoSeedData.friends()) {
      final id = '${f['friendshipId']}';
      final thread = DemoSeedData.friendMessages(id);
      final friend = thread['friend'] as Map<String, dynamic>?;
      expect(friend, isNotNull, reason: 'thread $id');
      expect(friend!['username'], (f['friend'] as Map)['username']);
      expect(isArtUrl(friend['profilePictureUrl'] as String), isTrue);
      expect(thread['messages'], isA<List>());
    }
  });

  test('an unknown thread stays honest: no invented friend', () {
    expect(DemoSeedData.friendMessages('999').containsKey('friend'), isFalse);
  });

  test('demo photos are drawn locally, never fetched from the internet', () {
    final blobs = [
      for (final f in DemoSeedData.friends()) f,
      for (final f in DemoSeedData.friends())
        DemoSeedData.friendMessages('${f['friendshipId']}'),
      DemoSeedData.storefrontDiscover(),
    ].map((e) => e.toString());
    for (final b in blobs) {
      expect(
        RegExp(
          r'(mediaUrl|logoUrl|profilePictureUrl): https?://(?!example\.invalid)',
        ).hasMatch(b),
        isFalse,
      );
    }
  });
}
