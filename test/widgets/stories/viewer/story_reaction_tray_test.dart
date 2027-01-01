import 'package:azaman/services/story_actions.dart';
import 'package:azaman/theme/az_motion.dart';
import 'package:azaman/visual/az_tier.dart';
import 'package:azaman/widgets/chat/chat_emoji.dart';
import 'package:azaman/widgets/stories/viewer/story_interaction_bar.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

class _Tier extends AzTierController {
  _Tier(this.setting);
  final AzTierOverride setting;

  @override
  AzTierState build() => AzTierState(override: setting, loaded: true);
}

void main() {
  for (final mode in [
    AzTierOverride.full,
    AzTierOverride.lite,
    AzTierOverride.still,
  ]) {
    testWidgets(
      'story reactions keep their colour font, payload and size in ${mode.name}',
      (tester) async {
        final sent = <String>[];
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              azTierControllerProvider.overrideWith(() => _Tier(mode)),
            ],
            child: MaterialApp(
              home: Material(
                child: Center(
                  child: SizedBox(
                    width: 288,
                    child: StoryReactionTray(onReact: sent.add),
                  ),
                ),
              ),
            ),
          ),
        );
        final entrance = find.byKey(const ValueKey('story-reactions-entrance'));
        if (mode == AzTierOverride.still) {
          expect(entrance, findsNothing);
        } else {
          double scale() =>
              tester.widget<Transform>(entrance).transform.storage[0];
          final start = scale();
          expect(start, lessThan(1));
          final duration = mode == AzTierOverride.full
              ? AzMotionTokens.defaults.base
              : AzMotionTokens.defaults.fast;
          await tester.pump(duration ~/ 3);
          expect(scale(), greaterThan(start));
          await tester.pump(duration);
          expect(scale(), closeTo(1, .001));
        }
        for (final (emoji, name) in kStoryReactions) {
          final control = find.byKey(ValueKey('story-react-$name'));
          expect(tester.getSize(control), const Size.square(48));
          final glyph = tester.widget<Text>(
            find.descendant(of: control, matching: find.byType(Text)),
          );
          expect(glyph.style?.fontFamily, nativeEmojiStyle.fontFamily);
          expect(glyph.style?.fontFamilyFallback, contains('Noto Color Emoji'));
          expect(glyph.data, emoji);
          await tester.tap(control);
        }
        expect(sent, kStoryReactions.map((e) => e.$1).toList());
        expect(sent.first, '\u2764\uFE0F');
      },
    );
  }
  testWidgets('reduced motion suppresses the reaction entrance', (
    tester,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          azTierControllerProvider.overrideWith(
            () => _Tier(AzTierOverride.full),
          ),
        ],
        child: const MaterialApp(
          home: Material(
            child: MediaQuery(
              data: MediaQueryData(disableAnimations: true),
              child: StoryReactionTray(onReact: null),
            ),
          ),
        ),
      ),
    );
    expect(
      find.byKey(const ValueKey('story-reactions-entrance')),
      findsNothing,
    );
    expect(find.byKey(const ValueKey('story-react-love')), findsOneWidget);
  });
}
