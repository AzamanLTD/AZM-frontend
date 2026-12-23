import 'package:azaman/onboarding_conversation/lyric_flow.dart';
import 'package:azaman/visual/az_tier.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  for (final tier in AzTier.values) {
    testWidgets(
      'Choices follow the question in ${tier.name} and a tap completes both',
      (tester) async {
        final skip = LyricSkip();
        addTearDown(skip.dispose);
        const question = 'What should your friends call you?';
        const opening = 'Welcome to Azaman.';
        int answers = 0;
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: Column(
                children: [
                  LyricLine(
                    text: question,
                    style: const TextStyle(),
                    tier: tier,
                    skip: skip,
                    delayMs:
                        lyricSpanMs(opening, tier) +
                        (tier == AzTier.full ? 360 : 60),
                  ),
                  LyricReveal(
                    tier: tier,
                    skip: skip,
                    lines: const [opening, question],
                    child: TextButton(
                      onPressed: () => answers++,
                      child: const Text('Choose'),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
        final choose = find.text('Choose');
        if (tier != AzTier.still) {
          await tester.pump(
            Duration(
              milliseconds:
                  lyricSpanMs(opening, tier) + lyricSpanMs(question, tier),
            ),
          );
          expect(choose.hitTestable(), findsNothing);
          skip.finishAll();
          await tester.pump();
        }
        expect(find.text(question), findsOneWidget);
        await tester.tap(choose);
        expect(answers, 1);
      },
    );
  }
  testWidgets('Choices become available without tapping through the question', (
    tester,
  ) async {
    final skip = LyricSkip();
    addTearDown(skip.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: LyricReveal(
          tier: AzTier.full,
          skip: skip,
          lines: const ['First line', 'Second line'],
          child: TextButton(onPressed: () {}, child: const Text('Next')),
        ),
      ),
    );
    expect(find.text('Next').hitTestable(), findsNothing);
    await tester.pumpAndSettle();
    expect(find.text('Next').hitTestable(), findsOneWidget);
  });
}
