// The story rail keeps its fixed geometry at large text sizes: the "My story"
// label used to overflow its 16dp slot at 1.3x text.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:azaman/providers/story_provider.dart';
import 'package:azaman/widgets/stories/story_rail_strip.dart';

class _EmptyFeed extends StoryFeedNotifier {
  _EmptyFeed() {
    state = const AsyncValue.data([]);
  }
  @override
  Future<void> load() async {}
}

void main() {
  for (final scale in [1.0, 1.3, 2.0]) {
    testWidgets('the rail does not overflow at ${scale}x text', (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [storyFeedProvider.overrideWith((ref) => _EmptyFeed())],
          child: MaterialApp(
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(
                context,
              ).copyWith(textScaler: TextScaler.linear(scale)),
              child: child!,
            ),
            home: Scaffold(
              body: StoryRailStrip(onOpenGroup: (_, __) {}, onCreate: () {}),
            ),
          ),
        ),
      );
      await tester.pump();
      expect(find.text('My story'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }
}
