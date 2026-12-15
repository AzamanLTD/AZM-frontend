// A pushed page on iPhone must be dismissable with the left-edge swipe, the
// way every native iOS navigation stack works. A custom PageTransitionsBuilder
// cannot provide that gesture, so the theme hands iOS to the system builder.
import 'package:flutter/material.dart';
import 'package:flutter/cupertino.dart' show CupertinoPageTransitionsBuilder;
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:azaman/providers/theme_provider.dart';
import 'package:azaman/utils/azaman_page_transitions.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('iOS and macOS use the system push; Android keeps the Azaman one', () {
    final builders = ThemeProvider.getThemeData(
      AzamanTheme.light,
    ).pageTransitionsTheme.builders;
    expect(builders[TargetPlatform.iOS], isA<CupertinoPageTransitionsBuilder>());
    expect(
      builders[TargetPlatform.macOS],
      isA<CupertinoPageTransitionsBuilder>(),
    );
    expect(
      builders[TargetPlatform.android],
      isA<AzamanPageTransitionsBuilder>(),
    );
  });

  testWidgets('on iOS the left-edge swipe pops a pushed page', (tester) async {
    final theme = ThemeProvider.getThemeData(
      AzamanTheme.light,
    ).copyWith(platform: TargetPlatform.iOS);
    final navKey = GlobalKey<NavigatorState>();
    await tester.pumpWidget(
      MaterialApp(
        theme: theme,
        navigatorKey: navKey,
        home: const Scaffold(body: Text('first')),
      ),
    );
    navKey.currentState!.push(
      MaterialPageRoute<void>(
        builder: (_) => const Scaffold(body: Text('second')),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('second'), findsOneWidget);

    await tester.dragFrom(const Offset(2, 300), const Offset(500, 0));
    await tester.pumpAndSettle();

    expect(find.text('second'), findsNothing);
    expect(find.text('first'), findsOneWidget);
  });
}
