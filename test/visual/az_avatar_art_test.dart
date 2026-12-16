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
