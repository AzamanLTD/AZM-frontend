import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:azaman/data/demo_seed_data.dart';
import 'package:azaman/visual/az_avatar_art.dart';
import 'package:azaman/visual/az_vertical_art.dart';

void main() {
  test('every style resolves from its art address', () {
    for (final s in AvatarArtStyle.values) {
      expect(azArtFromUrl(avatarArtUrl(s, 3)), isA<AzAvatarArt>());
    }
    expect(azArtFromUrl('art:person:nope:1'), isNull);
  });

  test('the demo contacts each have their own distinct picture', () {
    final friends = DemoSeedData.friends()
        .map((f) => (f['friend'] as Map)['profilePictureUrl'] as String)
        .toList();
    expect(friends.every(isArtUrl), isTrue);
    expect(friends.toSet().length, friends.length);
    final me = DemoSeedData.authMe()['user'] as Map;
    expect(me['profilePictureUrl'], startsWith('art:person:man:'));
    expect(friends.contains(me['profilePictureUrl']), isFalse);
  });

  test('every demo person has a drawn picture, stable per name', () {
    for (final n in [
      'Pyrax',
      'Bella',
      'Lamar',
      'Ibrah',
      'Alfred',
      'adwoa_boateng',
      'crypto_gh',
      'someone_new',
    ]) {
      final url = DemoSeedData.avatarFor(n);
      expect(isArtUrl(url), isTrue, reason: n);
      expect(azArtFromUrl(url), isA<AzAvatarArt>(), reason: n);
      expect(DemoSeedData.avatarFor(n), url);
    }
    expect(DemoSeedData.avatarFor('Pyrax'), DemoSeedData.demoAvatar);
    final named = [
      'Bella',
      'Lamar',
      'Ibrah',
      'Alfred',
      'adwoa_boateng',
    ].map(DemoSeedData.avatarFor).toSet();
    expect(named.length, 5, reason: 'distinct pictures');
  });

  testWidgets('every style paints without error in a squircle', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Wrap(
          children: [
            for (final s in AvatarArtStyle.values)
              SizedBox(
                width: 60,
                height: 60,
                child: ClipPath(
                  clipper: ShapeBorderClipper(
                    shape: ContinuousRectangleBorder(
                      borderRadius: BorderRadius.circular(30),
                    ),
                  ),
                  child: AzAvatarArt(style: s, seed: s.index),
                ),
              ),
          ],
        ),
      ),
    );
    expect(tester.takeException(), isNull);
    expect(
      find.byType(AzAvatarArt),
      findsNWidgets(AvatarArtStyle.values.length),
    );
  });
}
