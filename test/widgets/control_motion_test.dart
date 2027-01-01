import 'package:azaman/visual/az_tier.dart';
import 'package:azaman/widgets/amount_keypad.dart';
import 'package:azaman/widgets/azaman_button.dart';
import 'package:azaman/widgets/money_stage/money_stage.dart';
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
  for (final (mode, reduced, expected) in [
    (AzTierOverride.full, false, .96),
    (AzTierOverride.lite, false, .98),
    (AzTierOverride.still, false, 1.0),
    (AzTierOverride.full, true, 1.0),
  ]) {
    testWidgets('press feedback for ${mode.name}, system reduction $reduced', (
      tester,
    ) async {
      final presses = <String>[];
      await tester.pumpWidget(
        ProviderScope(
          overrides: [azTierControllerProvider.overrideWith(() => _Tier(mode))],
          child: MaterialApp(
            home: Scaffold(
              body: MediaQuery(
                data: MediaQueryData(disableAnimations: reduced),
                child: AzStageSkin(
                  mood: AzMoneyMood.send,
                  brightness: Brightness.light,
                  palette: AzSkyPalette.of(AzMoneyMood.send, Brightness.light),
                  child: Column(
                    children: [
                      AmountKeypad(onKey: presses.add),
                      AzamanButton(
                        label: 'Continue',
                        onPressed: () => presses.add('Continue'),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      for (final label in ['2', 'Continue']) {
        final target = find.text(label);
        final hit = await tester.startGesture(tester.getCenter(target));
        await tester.pump(const Duration(milliseconds: 200));
        final effect = tester.widget<AnimatedScale>(
          find.ancestor(of: target, matching: find.byType(AnimatedScale)).first,
        );
        expect(effect.scale, expected);
        expect(effect.duration == Duration.zero, expected == 1);
        await hit.up();
        await tester.pumpAndSettle();
      }
      expect(presses, ['2', 'Continue']);
    });
  }
}
