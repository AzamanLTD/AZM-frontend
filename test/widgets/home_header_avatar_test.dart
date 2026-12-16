// The Home header shows the user's own picture in a squircle, and the initial
// only when there is no picture. It follows the picture as it changes.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/visual/az_avatar_art.dart';
import 'package:azaman/widgets/home/home_persistent_header.dart';

Widget _host(String? url) {
  final colors = ThemeProvider.getColors(AzamanTheme.light);
  return ProviderScope(
    child: MaterialApp(
      home: Scaffold(
        body: Center(
          child: HomeHeaderAvatar(imageUrl: url, name: 'Pyrax', colors: colors),
        ),
      ),
    ),
  );
}

void main() {
  testWidgets('no picture: the initial shows', (tester) async {
    await tester.pumpWidget(_host(null));
    expect(find.text('P'), findsOneWidget);
    expect(find.byType(AzAvatarArt), findsNothing);
  });

  testWidgets('a picture replaces the initial, for any user', (tester) async {
    await tester.pumpWidget(_host(avatarArtUrl(AvatarArtStyle.man, 11)));
    await tester.pump();
    expect(find.byType(AzAvatarArt), findsOneWidget);
    expect(find.text('P'), findsNothing);
  });

  testWidgets('it follows a changed picture and is a squircle', (tester) async {
    await tester.pumpWidget(_host(avatarArtUrl(AvatarArtStyle.man, 11)));
    await tester.pump();
    await tester.pumpWidget(_host(avatarArtUrl(AvatarArtStyle.gele, 5)));
    await tester.pump();
    final art = tester.widget<AzAvatarArt>(find.byType(AzAvatarArt));
    expect(art.style, AvatarArtStyle.gele);
    expect(
      find.byWidgetPredicate(
        (w) =>
            w is Container &&
            w.decoration is ShapeDecoration &&
            (w.decoration! as ShapeDecoration).shape
                is ContinuousRectangleBorder,
      ),
      findsWidgets,
    );
    expect(
      tester.getSize(find.byKey(const ValueKey('home-header-avatar'))),
      const Size(44, 44),
    );
  });
}
